import 'dart:async';
import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart' show BytesUtils;
import 'package:http/http.dart' as http;

import '../net/privacy_client.dart';
import 'tron_wallet.dart';

class TronServiceException implements Exception {
  const TronServiceException(this.message);
  final String message;
  @override
  String toString() => message;
}

class TronAccountInfo {
  const TronAccountInfo({
    required this.address,
    required this.balanceSun,
    required this.exists,
    required this.sequence,
  });

  final String address;
  final BigInt balanceSun;
  final bool exists;

  /// Tron has no account nonce. Replay protection is TAPOS (a recent block
  /// reference plus an expiration), not a sequence number. This field exists
  /// only so callers can use the same shape as the other native accounts.
  final int sequence;

  static TronAccountInfo empty(String address) => TronAccountInfo(
    address: address,
    balanceSun: BigInt.zero,
    exists: false,
    sequence: 0,
  );
}

class TronBlockRef {
  const TronBlockRef({
    required this.blockNumber,
    required this.blockId,
    required this.timestamp,
    required this.refBlockBytesHex,
    required this.refBlockHashHex,
  });

  final int blockNumber;
  final String blockId;
  final int timestamp;
  final String refBlockBytesHex;
  final String refBlockHashHex;
}

class TronHistoryRow {
  const TronHistoryRow({
    required this.txId,
    required this.type,
    required this.success,
    required this.direction,
    required this.amountSun,
    this.blockNumber,
    this.timestamp,
    this.counterparty,
  });

  final String txId;
  final String type;

  /// `SUCCESS` from the contract result. A transaction can be included in a
  /// block and still have failed, so this is not inferred from inclusion.
  final bool success;

  /// `in`, `out`, `self` or `other`.
  final String direction;
  final BigInt amountSun;
  final int? blockNumber;
  final DateTime? timestamp;
  final String? counterparty;
}

class TronNodeProbe {
  const TronNodeProbe({
    required this.latencyMs,
    required this.endpoint,
    required this.blockNumber,
  });

  final int latencyMs;
  final String endpoint;
  final int blockNumber;
}

class TronBroadcastResult {
  const TronBroadcastResult({required this.txId, required this.accepted});

  final String txId;

  /// The node accepted the payload into its broadcast path. This is not an
  /// execution receipt; [TronService.waitConfirmed] checks solidification.
  final bool accepted;
}

class TronConfirmation {
  const TronConfirmation({
    required this.txId,
    required this.blockNumber,
    required this.success,
    required this.feeSun,
    required this.result,
  });

  final String txId;
  final int blockNumber;
  final bool success;
  final BigInt feeSun;
  final String result;
}

class TronService {
  TronService({
    required this.network,
    String? rpcUrl,
    http.Client? client,
    bool Function()? killSwitch,
  }) : _endpoint = _normalize(rpcUrl ?? network.rpcUrl),
       _client = client ?? createRpcClient(),
       _killSwitch = killSwitch ?? (() => false);

  final TronNetworkSpec network;
  final String _endpoint;
  final http.Client _client;
  final bool Function() _killSwitch;

  String get endpoint => _endpoint;

  void dispose() => _client.close();

  static String _normalize(String url) {
    final trimmed = url.trim();
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  void _guard() {
    if (_killSwitch()) {
      throw const TronServiceException(
        'The network kill switch is on: no Tron request is allowed.',
      );
    }
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    _guard();
    final response = await _client
        .post(
          Uri.parse('$_endpoint$path'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 25));
    return _decode(response);
  }

  Future<Map<String, dynamic>> _get(Uri uri) async {
    _guard();
    final response = await _client
        .get(uri)
        .timeout(const Duration(seconds: 25));
    return _decode(response);
  }

  Map<String, dynamic> _decode(http.Response response) {
    if (response.statusCode != 200) {
      throw TronServiceException(
        'Tron request failed (HTTP ${response.statusCode}).',
      );
    }
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const TronServiceException('Tron node returned invalid JSON.');
    }
    if (decoded is! Map) {
      throw const TronServiceException('Tron node returned invalid JSON.');
    }
    final map = decoded.cast<String, dynamic>();
    final error = map['Error'];
    if (error != null) {
      throw TronServiceException('Tron node error: $error');
    }
    return map;
  }

  /// `wallet/getaccount`. TronGrid returns an empty object for an address that
  /// has never been activated.
  Future<TronAccountInfo> accountInfo(String address) async {
    final hex = TronWallet.addressToHex41(address);
    final map = await _post('/wallet/getaccount', {
      'address': hex,
      'visible': false,
    });
    final rawBalance = map['balance'];
    final balance = rawBalance is num
        ? BigInt.from(rawBalance.toInt())
        : BigInt.zero;
    return TronAccountInfo(
      address: address,
      balanceSun: balance,
      exists: map.isNotEmpty,
      sequence: 0,
    );
  }

  /// `wallet/getnowblock`. Returns the TAPOS reference values and the block
  /// timestamp. The ref hash is bytes [8, 16) of the block id, i.e. hex
  /// characters 16..32.
  Future<TronBlockRef> nowBlock() async {
    final map = await _post('/wallet/getnowblock', const {});
    final blockId = '${map['blockID'] ?? ''}';
    final header = map['block_header'];
    final raw = header is Map ? header['raw_data'] : null;
    final number = raw is Map ? raw['number'] : null;
    final timestamp = raw is Map ? raw['timestamp'] : null;
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(blockId) ||
        number is! num ||
        timestamp is! num ||
        number.toInt() <= 0 ||
        timestamp.toInt() <= 0) {
      throw const TronServiceException(
        'Tron node returned an incomplete block.',
      );
    }
    final blockNumber = number.toInt();
    final numberHex = blockNumber.toRadixString(16).padLeft(16, '0');
    return TronBlockRef(
      blockNumber: blockNumber,
      blockId: blockId.toLowerCase(),
      timestamp: timestamp.toInt(),
      refBlockBytesHex: numberHex.substring(numberHex.length - 4),
      refBlockHashHex: blockId.substring(16, 32).toLowerCase(),
    );
  }

  /// `wallet/broadcasttransaction`. A `result: true` answer only means the
  /// node accepted the payload; [waitConfirmed] checks inclusion and result.
  Future<TronBroadcastResult> broadcastTransaction(
    TronTransferPlan plan,
  ) async {
    final map = await _post(
      '/wallet/broadcasttransaction',
      plan.broadcastJson(),
    );
    if (map['result'] != true) {
      final code = '${map['code'] ?? 'BROADCAST_ERROR'}';
      final message = _decodeMessage(map['message']);
      throw TronServiceException(
        'The Tron node rejected the transaction ($code)'
        '${message.isEmpty ? '.' : ': $message'}',
      );
    }
    final txId = '${map['txid'] ?? plan.txId}';
    if (txId.isEmpty) {
      throw const TronServiceException(
        'The Tron node accepted the broadcast without a txid.',
      );
    }
    if (txId.toLowerCase() != plan.txId.toLowerCase()) {
      throw const TronServiceException(
        'The Tron node returned a different txid than the signed transaction. '
        'Nothing was confirmed.',
      );
    }
    return TronBroadcastResult(txId: txId, accepted: true);
  }

  /// Polls the solidified node for the transaction receipt. Returns null when
  /// it is not solidified within [timeout]. A confirmed transaction is not
  /// automatically a successful transaction; [TronConfirmation.success] is
  /// false when the receipt reports a failure.
  Future<TronConfirmation?> waitConfirmed(
    String txId, {
    Duration timeout = const Duration(seconds: 90),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final map = await _post('/walletsolidity/gettransactioninfobyid', {
        'value': txId,
      });
      final blockNumber = map['blockNumber'];
      if (blockNumber is num && blockNumber.toInt() > 0) {
        final result = '${map['result'] ?? ''}';
        final receipt = map['receipt'];
        final receiptResult = receipt is Map
            ? '${receipt['result'] ?? ''}'
            : '';
        final success =
            (result.isEmpty || result == 'SUCCESS') &&
            (receiptResult.isEmpty || receiptResult == 'SUCCESS');
        final fee = map['fee'] is num
            ? BigInt.from((map['fee'] as num).toInt())
            : BigInt.zero;
        return TronConfirmation(
          txId: txId,
          blockNumber: blockNumber.toInt(),
          success: success,
          feeSun: fee,
          result: result.isNotEmpty ? result : receiptResult,
        );
      }
      await Future<void>.delayed(const Duration(seconds: 3));
    }
    return null;
  }

  /// TronGrid v1 account history:
  /// `GET /v1/accounts/{address}/transactions`.
  Future<List<TronHistoryRow>> history(String address, {int limit = 20}) async {
    final hex = TronWallet.addressToHex41(address);
    final uri = Uri.parse(
      '$_endpoint/v1/accounts/$hex/transactions',
    ).replace(queryParameters: {'limit': '$limit', 'only_confirmed': 'true'});
    final map = await _get(uri);
    final data = map['data'];
    if (data is! List) {
      throw const TronServiceException('Tron history response is invalid.');
    }
    final rows = <TronHistoryRow>[];
    for (final item in data) {
      if (item is! Map) continue;
      final txId = '${item['txID'] ?? ''}';
      if (txId.isEmpty) continue;
      final raw = item['raw_data'];
      final contracts = raw is Map ? raw['contract'] : null;
      final contract = contracts is List && contracts.isNotEmpty
          ? contracts.first
          : null;
      final type = contract is Map
          ? '${contract['type'] ?? 'Contract'}'
          : 'Contract';
      final parameter = contract is Map ? contract['parameter'] : null;
      final value = parameter is Map ? parameter['value'] : null;
      final owner = value is Map ? '${value['owner_address'] ?? ''}' : '';
      final to = value is Map ? '${value['to_address'] ?? ''}' : '';
      final rawAmount = value is Map ? value['amount'] : null;
      final amount = rawAmount is num
          ? BigInt.from(rawAmount.toInt())
          : BigInt.zero;
      final ownerMatches = owner.toLowerCase() == hex.toLowerCase();
      final toMatches = to.toLowerCase() == hex.toLowerCase();
      final direction = ownerMatches && toMatches
          ? 'self'
          : ownerMatches
          ? 'out'
          : toMatches
          ? 'in'
          : 'other';
      final ret = item['ret'];
      final contractRet = ret is List && ret.isNotEmpty && ret.first is Map
          ? '${(ret.first as Map)['contractRet'] ?? ''}'
          : '';
      final blockTimestamp = item['block_timestamp'];
      final blockNumber = item['blockNumber'];
      final peerHex = direction == 'out'
          ? to
          : direction == 'in'
          ? owner
          : '';
      rows.add(
        TronHistoryRow(
          txId: txId,
          type: type,
          success: contractRet == 'SUCCESS',
          direction: direction,
          amountSun: amount,
          blockNumber: blockNumber is num ? blockNumber.toInt() : null,
          timestamp: blockTimestamp is num
              ? DateTime.fromMillisecondsSinceEpoch(blockTimestamp.toInt())
              : null,
          counterparty: peerHex.isEmpty
              ? null
              : TronWallet.addressFromHex41(peerHex) ?? peerHex,
        ),
      );
    }
    return rows;
  }

  /// One `getnowblock` call. Used by Settings -> Nodes; it does not query any
  /// account.
  Future<TronNodeProbe> testNode() async {
    final stopwatch = Stopwatch()..start();
    final block = await nowBlock();
    return TronNodeProbe(
      latencyMs: stopwatch.elapsedMilliseconds,
      endpoint: _endpoint,
      blockNumber: block.blockNumber,
    );
  }

  static String _decodeMessage(Object? raw) {
    final text = '${raw ?? ''}';
    if (text.isEmpty) return '';
    if (text.length.isEven && RegExp(r'^[0-9a-fA-F]+$').hasMatch(text)) {
      try {
        return utf8.decode(BytesUtils.fromHexString(text));
      } catch (_) {
        return text;
      }
    }
    return text;
  }
}
