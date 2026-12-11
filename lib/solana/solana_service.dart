import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../net/native_node_log.dart';
import '../net/privacy_client.dart';
import 'solana_token.dart';
import 'solana_wallet.dart';

class SolanaServiceException implements Exception {
  const SolanaServiceException(this.message);
  final String message;
  @override
  String toString() => message;
}

class SolanaHistoryRow {
  const SolanaHistoryRow({
    required this.signature,
    required this.slot,
    required this.blockTime,
    required this.failed,
    required this.memo,
  });

  final String signature;
  final int slot;
  final DateTime? blockTime;
  final bool failed;
  final String? memo;
}

class SolanaNodeProbe {
  const SolanaNodeProbe({required this.latencyMs, required this.endpoint});
  final int latencyMs;
  final String endpoint;
}

class SolanaService {
  SolanaService({
    required this.network,
    String? rpcUrl,
    http.Client? client,
    bool Function()? killSwitch,
  }) : _endpoint = rpcUrl ?? network.rpcUrl,
       _client = client ?? createRpcClient(),
       _killSwitch = killSwitch ?? (() => false);

  final SolanaNetworkSpec network;
  final String _endpoint;
  final http.Client _client;
  final bool Function() _killSwitch;
  int _requestId = 0;

  void dispose() => _client.close();

  Future<dynamic> _call(String method, List<dynamic> params) async {
    if (_killSwitch()) {
      throw const SolanaServiceException(
        'The network kill switch is on: no Solana request is allowed.',
      );
    }
    return trackNativeRequest(
      chain: network.key,
      method: method,
      action: () async {
        final response = await _client
            .post(
              Uri.parse(_endpoint),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'jsonrpc': '2.0',
                'id': ++_requestId,
                'method': method,
                'params': params,
              }),
            )
            .timeout(const Duration(seconds: 25));
        if (response.statusCode != 200) {
          throw SolanaServiceException(
            'Solana RPC failed (HTTP ${response.statusCode}).',
          );
        }
        final decoded = jsonDecode(response.body);
        if (decoded is! Map) {
          throw const SolanaServiceException(
            'Solana RPC returned invalid JSON.',
          );
        }
        final error = decoded['error'];
        if (error is Map) {
          throw SolanaServiceException(
            'Solana RPC error: '
            '${error['message'] ?? error['code'] ?? 'unknown'}',
          );
        }
        return decoded['result'];
      },
    );
  }

  static const tokenProgramId = 'TokenkegQfeZyiNwAJbNbGKPFXCWuBvf9Ss623VQ5DA';

  Future<List<SolanaTokenBalance>> tokenBalances(
    String owner,
    List<SolanaToken> tokens,
  ) async {
    final out = <SolanaTokenBalance>[];
    for (final token in tokens) {
      final result = await _call('getTokenAccountsByOwner', [
        owner,
        {'mint': token.mint},
        {'encoding': 'jsonParsed'},
      ]);
      final values = result is Map ? result['value'] : null;
      if (values is! List || values.isEmpty) {
        out.add(
          SolanaTokenBalance(
            token: token,
            amount: BigInt.zero,
            tokenAccount: '',
          ),
        );
        continue;
      }
      final first = values.first is Map ? values.first as Map : const {};
      final info =
          ((first['account'] as Map?)?['data'] as Map?)?['parsed'] as Map?;
      final parsed = info?['info'] as Map?;
      final amountText = (parsed?['tokenAmount'] as Map?)?['amount'];
      out.add(
        SolanaTokenBalance(
          token: token,
          amount: BigInt.tryParse('$amountText') ?? BigInt.zero,
          tokenAccount: '${first['pubkey'] ?? ''}',
        ),
      );
    }
    return out;
  }

  Future<String?> tokenAccountFor(String owner, String mint) async {
    final result = await _call('getTokenAccountsByOwner', [
      owner,
      {'mint': mint},
      {'encoding': 'jsonParsed'},
    ]);
    final values = result is Map ? result['value'] : null;
    if (values is! List || values.isEmpty) return null;
    return '${(values.first as Map)['pubkey'] ?? ''}';
  }

  Future<bool> accountExists(String address) async {
    final result = await _call('getAccountInfo', [
      address,
      {'encoding': 'base64'},
    ]);
    if (result is! Map) {
      throw const SolanaServiceException(
        'Solana account info response is invalid.',
      );
    }
    return result['value'] != null;
  }

  Future<BigInt> minimumBalanceForRentExemption(int bytes) async {
    final result = await _call('getMinimumBalanceForRentExemption', [bytes]);
    if (result is! num) {
      throw const SolanaServiceException(
        'Solana rent-exemption response is invalid.',
      );
    }
    return BigInt.from(result.toInt());
  }

  Future<int> mintDecimals(String mint) async {
    final result = await _call('getAccountInfo', [
      mint,
      {'encoding': 'jsonParsed'},
    ]);
    final value = result is Map ? result['value'] : null;
    final data = value is Map ? value['data'] : null;
    final parsed = data is Map ? data['parsed'] : null;
    final info = parsed is Map ? parsed['info'] : null;
    final decimals = info is Map ? (info['decimals'] as num?)?.toInt() : null;
    if (decimals == null) {
      throw const SolanaServiceException('Mint account has no decimals.');
    }
    return decimals;
  }

  Future<BigInt> balance(String address) async {
    final result = await _call('getBalance', [address]);
    if (result is! Map) {
      throw const SolanaServiceException('Solana balance response is invalid.');
    }
    final value = result['value'];
    if (value is! num) {
      throw const SolanaServiceException('Solana balance is missing.');
    }
    return BigInt.from(value.toInt());
  }

  Future<String> latestBlockhash() async {
    final result = await _call('getLatestBlockhash', [
      {'commitment': 'finalized'},
    ]);
    final value = result is Map ? result['value'] : null;
    final blockhash = value is Map ? '${value['blockhash'] ?? ''}' : '';
    if (blockhash.isEmpty) {
      throw const SolanaServiceException('Solana blockhash is missing.');
    }
    return blockhash;
  }

  Future<String> sendTransfer(SolanaTransferPlan plan) async {
    return sendRawTransaction(plan.base64Transaction);
  }

  /// Broadcasts a base64-encoded signed Solana transaction. The caller must
  /// have already signed and locally verified the exact transaction bytes.
  Future<String> sendRawTransaction(String base64Transaction) async {
    if (base64Transaction.trim().isEmpty) {
      throw const SolanaServiceException(
        'Refusing to broadcast an empty Solana transaction.',
      );
    }
    final result = await _call('sendTransaction', [
      base64Transaction,
      {'encoding': 'base64', 'preflightCommitment': 'confirmed'},
    ]);
    final signature = '${result ?? ''}';
    if (signature.isEmpty) {
      throw const SolanaServiceException(
        'Solana node did not return a signature.',
      );
    }
    return signature;
  }

  Future<bool> waitConfirmed(
    String signature, {
    Duration timeout = const Duration(seconds: 90),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final result = await _call('getSignatureStatuses', [
        [signature],
        {'searchTransactionHistory': true},
      ]);
      final values = result is Map ? result['value'] : null;
      final first = values is List && values.isNotEmpty ? values.first : null;
      if (first is Map) {
        if (first['err'] != null) {
          throw SolanaServiceException(
            'Solana transaction failed: ${first['err']}',
          );
        }
        final status = '${first['confirmationStatus'] ?? ''}';
        if (status == 'confirmed' || status == 'finalized') return true;
      }
      await Future<void>.delayed(const Duration(seconds: 3));
    }
    return false;
  }

  Future<List<SolanaHistoryRow>> history(
    String address, {
    int limit = 20,
  }) async {
    final result = await _call('getSignaturesForAddress', [
      address,
      {'limit': limit},
    ]);
    if (result is! List) {
      throw const SolanaServiceException('Solana history response is invalid.');
    }
    return [
      for (final item in result)
        if (item is Map)
          SolanaHistoryRow(
            signature: '${item['signature'] ?? ''}',
            slot: (item['slot'] as num?)?.toInt() ?? 0,
            blockTime: item['blockTime'] is num
                ? DateTime.fromMillisecondsSinceEpoch(
                    (item['blockTime'] as num).toInt() * 1000,
                  )
                : null,
            failed: item['err'] != null,
            memo: item['memo']?.toString(),
          ),
    ];
  }

  Future<SolanaNodeProbe> testNode() async {
    final stopwatch = Stopwatch()..start();
    final result = await _call('getHealth', []);
    if ('$result' != 'ok') {
      throw const SolanaServiceException('Solana node did not report healthy.');
    }
    return SolanaNodeProbe(
      latencyMs: stopwatch.elapsedMilliseconds,
      endpoint: _endpoint,
    );
  }
}
