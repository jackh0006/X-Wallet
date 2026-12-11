import 'dart:async';
import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart'
    show BigRational, BytesUtils;
import 'package:http/http.dart' as http;
import 'package:ton_dart/ton_dart.dart' hide TonAccount;

import '../net/native_node_log.dart';
import '../net/privacy_client.dart';
import 'ton_swap.dart';
import 'ton_token.dart';
import 'ton_wallet.dart';

class TonServiceException implements Exception {
  const TonServiceException(this.message);
  final String message;
  @override
  String toString() => message;
}

class TonAccountInfo {
  const TonAccountInfo({
    required this.address,
    required this.balanceNano,
    required this.seqno,
    required this.accountState,
    required this.isWallet,
    required this.lastLt,
    this.walletType,
    this.walletId,
    this.lastHash,
  });

  final String address;
  final BigInt balanceNano;
  final int seqno;
  final String accountState;
  final bool isWallet;
  final String? walletType;
  final int? walletId;
  final BigInt lastLt;
  final String? lastHash;

  bool get active => accountState == 'active';
}

class TonHistoryRow {
  const TonHistoryRow({
    required this.hash,
    required this.lt,
    required this.timestamp,
    required this.direction,
    required this.amountNano,
    required this.contractCall,
    this.counterparty,
    this.inMessageHash,
    required this.feeNano,
  });

  final String hash;
  final BigInt lt;
  final DateTime timestamp;
  final String direction;
  final BigInt amountNano;
  final bool contractCall;
  final String? counterparty;
  final String? inMessageHash;
  final BigInt feeNano;
}

class TonNodeProbe {
  const TonNodeProbe({
    required this.latencyMs,
    required this.endpoint,
    required this.blockSeqno,
  });

  final int latencyMs;
  final String endpoint;
  final int blockSeqno;
}

class TonBroadcastResult {
  const TonBroadcastResult({
    required this.accepted,
    required this.externalHashHex,
  });

  final bool accepted;
  final String externalHashHex;
}

class TonConfirmation {
  const TonConfirmation({
    required this.lt,
    required this.hash,
    required this.timestamp,
    required this.amountNano,
  });

  final BigInt lt;
  final String hash;
  final DateTime timestamp;
  final BigInt amountNano;
}

class TonJettonWallet {
  const TonJettonWallet({
    required this.owner,
    required this.master,
    required this.address,
    required this.rawAddress,
  });

  final String owner;
  final String master;
  final String address;
  final String rawAddress;
}

class TonJettonWalletInfo {
  const TonJettonWalletInfo({
    required this.wallet,
    required this.balance,
    required this.active,
  });

  final TonJettonWallet wallet;
  final BigInt balance;
  final bool active;
}

class TonService {
  TonService({
    required this.network,
    String? rpcUrl,
    http.Client? client,
    bool Function()? killSwitch,
  }) : _endpoint = _normalize(rpcUrl ?? network.rpcUrl),
       _client = client ?? createRpcClient(),
       _killSwitch = killSwitch ?? (() => false);

  final TonNetworkSpec network;
  final String _endpoint;
  final http.Client _client;
  final bool Function() _killSwitch;
  int _requestId = 0;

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
      throw const TonServiceException(
        'The network kill switch is on: no TON request is allowed.',
      );
    }
  }

  Future<dynamic> _rpcResult(
    String method,
    Map<String, dynamic> params, {
    String? logMethod,
  }) async {
    _guard();
    return trackNativeRequest(
      chain: network.key,
      method: logMethod ?? method,
      action: () async {
        final response = await _client
            .post(
              Uri.parse(_endpoint),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'jsonrpc': '2.0',
                'id': '${++_requestId}',
                'method': method,
                'params': params,
              }),
            )
            .timeout(const Duration(seconds: 25));
        if (response.statusCode != 200) {
          throw TonServiceException(
            'TON request failed (HTTP ${response.statusCode}).',
          );
        }
        Object? decoded;
        try {
          decoded = jsonDecode(response.body);
        } on FormatException {
          throw const TonServiceException('TON node returned invalid JSON.');
        }
        if (decoded is! Map) {
          throw const TonServiceException('TON node returned invalid JSON.');
        }
        final map = decoded.cast<String, dynamic>();
        if (map['ok'] != true) {
          final error = '${map['error'] ?? map['result'] ?? 'unknown error'}';
          throw TonServiceException('TON node error: $error');
        }
        return map['result'];
      },
    );
  }

  Future<Map<String, dynamic>> _rpcMap(
    String method,
    Map<String, dynamic> params, {
    String? logMethod,
  }) async {
    final result = await _rpcResult(method, params, logMethod: logMethod);
    if (result is! Map) {
      throw const TonServiceException('TON node returned an invalid result.');
    }
    return result.cast<String, dynamic>();
  }

  /// `getWalletInformation`. Also works for non-wallet contracts, where
  /// `wallet` is false but `account_state` can still be active.
  Future<TonAccountInfo> accountInfo(String address) async {
    final map = await _rpcMap('getWalletInformation', {'address': address});
    final last = map['last_transaction_id'];
    final accountState = '${map['account_state'] ?? 'nonexist'}';
    return TonAccountInfo(
      address: address,
      balanceNano: BigInt.tryParse('${map['balance'] ?? '0'}') ?? BigInt.zero,
      seqno: (map['seqno'] as num?)?.toInt() ?? 0,
      accountState: accountState,
      isWallet: map['wallet'] == true,
      walletType: map['wallet_type']?.toString(),
      walletId: (map['wallet_id'] as num?)?.toInt(),
      lastLt: last is Map
          ? BigInt.tryParse('${last['lt'] ?? '0'}') ?? BigInt.zero
          : BigInt.zero,
      lastHash: last is Map ? last['hash']?.toString() : null,
    );
  }

  Future<String> getPublicKey(String address) async {
    final response = await _runGetMethod(address, 'get_public_key', const []);
    final reader = TupleReader(response.items);
    final value = reader.readBigNumber();
    final hex = value.toRadixString(16).padLeft(64, '0');
    if (hex.length != 64) {
      throw const TonServiceException('TON wallet public key is not 32 bytes.');
    }
    return hex.toLowerCase();
  }

  /// `getTransactions` history. TON includes a transaction in a block before
  /// finality; this method reports inclusion, not a compute-phase receipt.
  Future<List<TonHistoryRow>> history(String address, {int limit = 20}) async {
    final result = await _rpcResult('getTransactions', {
      'address': address,
      'limit': limit,
    });
    if (result is! List) {
      throw const TonServiceException('TON history response is invalid.');
    }
    final rows = <TonHistoryRow>[];
    for (final item in result) {
      if (item is! Map) continue;
      final txId = item['transaction_id'];
      final ltText = txId is Map ? '${txId['lt'] ?? ''}' : '';
      final hash = txId is Map ? '${txId['hash'] ?? ''}' : '';
      final utime = item['utime'];
      if (hash.isEmpty || ltText.isEmpty || utime is! num) continue;
      final inMsg = item['in_msg'];
      final outMsgs = item['out_msgs'];
      var direction = 'other';
      var amount = BigInt.zero;
      var contractCall = false;
      String? counterparty;
      String? inMessageHash;
      if (inMsg is Map && '${inMsg['@type'] ?? ''}' == 'ext.message') {
        direction = 'out';
        inMessageHash = inMsg['hash']?.toString();
        if (outMsgs is List && outMsgs.isNotEmpty && outMsgs.first is Map) {
          final out = outMsgs.first as Map;
          amount = BigInt.tryParse('${out['value'] ?? '0'}') ?? BigInt.zero;
          counterparty = out['destination']?.toString();
          final body = out['message'];
          contractCall = body is String && body.trim().isNotEmpty;
        }
      } else if (inMsg is Map) {
        direction = 'in';
        amount = BigInt.tryParse('${inMsg['value'] ?? '0'}') ?? BigInt.zero;
        counterparty = inMsg['source']?.toString();
      }
      rows.add(
        TonHistoryRow(
          hash: hash,
          lt: BigInt.tryParse(ltText) ?? BigInt.zero,
          timestamp: DateTime.fromMillisecondsSinceEpoch(
            (utime.toInt()) * 1000,
          ),
          direction: direction,
          amountNano: amount,
          contractCall: contractCall,
          counterparty: counterparty,
          inMessageHash: inMessageHash,
          feeNano: BigInt.tryParse('${item['fee'] ?? '0'}') ?? BigInt.zero,
        ),
      );
    }
    return rows;
  }

  Future<TonBroadcastResult> broadcastTransfer(TonTransferPlan plan) async {
    await _rpcResult('sendBoc', {'boc': plan.bocBase64});
    return TonBroadcastResult(
      accepted: true,
      externalHashHex: plan.externalHashHex,
    );
  }

  /// Polls until a wallet transaction after [sinceLt] appears. TON does not
  /// expose a simple success bit in this v2 endpoint, so this confirms
  /// inclusion only.
  Future<TonConfirmation?> waitConfirmed(
    String address, {
    required BigInt sinceLt,
    required int sentAt,
    String? expectedExternalHashHex,
    Duration timeout = const Duration(seconds: 90),
  }) async {
    final expected = expectedExternalHashHex?.toLowerCase();
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final info = await accountInfo(address);
      if (info.lastLt > sinceLt) {
        final rows = await history(address, limit: 5);
        for (final row in rows) {
          if (row.lt <= sinceLt ||
              row.direction != 'out' ||
              row.timestamp.millisecondsSinceEpoch ~/ 1000 < sentAt - 10) {
            continue;
          }
          if (expected != null) {
            final incoming = row.inMessageHash;
            if (incoming == null) continue;
            try {
              final hex = BytesUtils.toHexString(base64Decode(incoming))
                  .toLowerCase();
              if (hex != expected) continue;
            } catch (_) {
              continue;
            }
          }
          return TonConfirmation(
            lt: row.lt,
            hash: row.hash,
            timestamp: row.timestamp,
            amountNano: row.amountNano,
          );
        }
      }
      await Future<void>.delayed(const Duration(seconds: 3));
    }
    return null;
  }

  Future<TonNodeProbe> testNode() async {
    final stopwatch = Stopwatch()..start();
    final result = await _rpcMap('getMasterchainInfo', const {});
    final last = result['last'];
    final seqno = last is Map ? (last['seqno'] as num?)?.toInt() : null;
    if (seqno == null || seqno <= 0) {
      throw const TonServiceException(
        'TON node did not return a masterchain block.',
      );
    }
    return TonNodeProbe(
      latencyMs: stopwatch.elapsedMilliseconds,
      endpoint: _endpoint,
      blockSeqno: seqno,
    );
  }

  bool _dedustVerified = false;
  int _dedustFeeNumerator = 1;
  int _dedustFeeDenominator = 1000;

  /// Verifies DeDust's factory, native/USDT vaults and the volatile TON/USDT
  /// pool with TonCenter get-methods. The hardcoded addresses are accepted
  /// only when the live factory returns them and the contracts answer the
  /// expected get-methods.
  Future<void> verifyDedust() async {
    if (network.isTestnet) {
      throw const TonServiceException(
        'DeDust swaps are enabled on TON mainnet only.',
      );
    }
    if (_dedustVerified) return;
    try {
      final nativeVault = await _dedustVaultAddress(TonSwapAsset.native);
      if (nativeVault != TonDedustContracts.nativeVault) {
        throw TonServiceException(
          'Factory native vault is $nativeVault, expected '
          '${TonDedustContracts.nativeVault}.',
        );
      }
      final usdtVault = await _dedustVaultAddress(_dedustUsdtAsset);
      if (usdtVault != TonDedustContracts.usdtVault) {
        throw TonServiceException(
          'Factory USDT vault is $usdtVault, expected '
          '${TonDedustContracts.usdtVault}.',
        );
      }
      final pool = await _dedustPoolAddress(
        TonSwapAsset.native,
        _dedustUsdtAsset,
      );
      if (pool != TonDedustContracts.tonUsdtPool) {
        throw TonServiceException(
          'Factory TON/USDT pool is $pool, expected '
          '${TonDedustContracts.tonUsdtPool}.',
        );
      }
      final assets = await _dedustPoolAssets(pool);
      if (assets.length != 2 ||
          !_dedustSameAsset(assets[0], TonSwapAsset.native) ||
          !_dedustSameAsset(assets[1], _dedustUsdtAsset)) {
        throw const TonServiceException(
          'TON/USDT pool assets do not match the requested pair.',
        );
      }
      final reserves = await _dedustReserves(pool);
      if (reserves[0] <= BigInt.zero || reserves[1] <= BigInt.zero) {
        throw const TonServiceException(
          'TON/USDT pool reserves are not positive.',
        );
      }
      final fee = await _dedustTradeFee(pool);
      if (fee.$1 < 0 || fee.$2 <= 0) {
        throw const TonServiceException('DeDust trade fee is invalid.');
      }
      final nativeAsset = await _dedustVaultAsset(nativeVault);
      if (!_dedustSameAsset(nativeAsset, TonSwapAsset.native)) {
        throw const TonServiceException('Native vault asset is not TON.');
      }
      final usdtAsset = await _dedustVaultAsset(usdtVault);
      if (!_dedustSameAsset(usdtAsset, _dedustUsdtAsset)) {
        throw const TonServiceException('USDT vault asset is not USDT.');
      }
      await _dedustEstimate(pool, TonSwapAsset.native, BigInt.from(1000000));
      _dedustFeeNumerator = fee.$1;
      _dedustFeeDenominator = fee.$2;
      _dedustVerified = true;
    } catch (error) {
      throw TonServiceException('DeDust contract verification failed: $error');
    }
  }

  /// Quotes an exact-input DeDust volatile-pool swap. The quote is the pool's
  /// `estimate_swap_out`; no local rate is invented. TON/USDT uses the
  /// verified cached pool state, other verified pairs query the factory/pool.
  Future<TonDedustQuote> quoteDedust({
    required String owner,
    required TonSwapAsset input,
    required TonSwapAsset output,
    required BigInt amountIn,
    required int slippageBps,
    int deadlineSeconds = 1200,
  }) async {
    if (network.isTestnet) {
      throw const TonServiceException(
        'DeDust swaps are enabled on TON mainnet only.',
      );
    }
    if (amountIn <= BigInt.zero) {
      throw const TonServiceException('Swap amount must be above zero.');
    }
    if (slippageBps < 0 || slippageBps > 10000) {
      throw const TonServiceException('Slippage must be between 0% and 100%.');
    }
    if (deadlineSeconds < 60 || deadlineSeconds > 1200) {
      throw const TonServiceException(
        'Swap deadline must be between 1 and 20 minutes.',
      );
    }
    if (_dedustSameAsset(input, output)) {
      throw const TonServiceException('Choose two different TON assets.');
    }
    TonWallet.parseAddress(owner, network);
    await verifyDedust();
    final isTonUsdtPair =
        (input.isNative && _dedustSameAsset(output, _dedustUsdtAsset)) ||
        (output.isNative && _dedustSameAsset(input, _dedustUsdtAsset));
    late final String pool;
    late final List<TonSwapAsset> assets;
    late final List<BigInt> reserves;
    late final (int, int) fee;
    if (isTonUsdtPair) {
      pool = TonDedustContracts.tonUsdtPool;
      assets = [TonSwapAsset.native, _dedustUsdtAsset];
      fee = (_dedustFeeNumerator, _dedustFeeDenominator);
    } else {
      pool = await _dedustPoolAddress(input, output);
      assets = await _dedustPoolAssets(pool);
      if (assets.length != 2 ||
          !assets.any((asset) => _dedustSameAsset(asset, input)) ||
          !assets.any((asset) => _dedustSameAsset(asset, output))) {
        throw const TonServiceException(
          'DeDust pool assets do not match the requested pair.',
        );
      }
      fee = await _dedustTradeFee(pool);
      if (fee.$1 < 0 || fee.$2 <= 0) {
        throw const TonServiceException('DeDust trade fee is invalid.');
      }
    }
    reserves = await _dedustReserves(pool);
    if (reserves[0] <= BigInt.zero || reserves[1] <= BigInt.zero) {
      throw const TonServiceException('DeDust pool reserves are empty.');
    }
    final estimate = await _dedustEstimate(pool, input, amountIn);
    if (!_dedustSameAsset(estimate.$1, output) || estimate.$2 <= BigInt.zero) {
      throw const TonServiceException(
        'DeDust estimate returned the wrong asset or a zero amount.',
      );
    }
    final amountOut = estimate.$2;
    final amountOutMin =
        amountOut * BigInt.from(10000 - slippageBps) ~/ BigInt.from(10000);
    if (amountOutMin <= BigInt.zero) {
      throw const TonServiceException(
        'Minimum received rounds down to zero; increase the amount or reduce '
        'slippage.',
      );
    }
    BigInt? reserveIn;
    BigInt? reserveOut;
    for (var i = 0; i < assets.length; i++) {
      if (_dedustSameAsset(assets[i], input)) reserveIn = reserves[i];
      if (_dedustSameAsset(assets[i], output)) reserveOut = reserves[i];
    }
    if (reserveIn == null || reserveOut == null) {
      throw const TonServiceException('DeDust pool reserve mapping failed.');
    }
    BigRational? priceImpact;
    if (reserveIn > BigInt.zero && reserveOut > BigInt.zero) {
      final feeRational = BigRational(
        BigInt.from(fee.$1),
        denominator: BigInt.from(fee.$2),
      );
      final expected =
          BigRational(amountIn) *
          (BigRational.one - feeRational) *
          BigRational(reserveOut) /
          BigRational(reserveIn);
      var impact = BigRational.one - (BigRational(amountOut) / expected);
      if (impact.isNegative) impact = BigRational.zero;
      priceImpact = impact;
    }
    final deadline =
        DateTime.now().millisecondsSinceEpoch ~/ 1000 + deadlineSeconds;
    late final String inputVault;
    if (isTonUsdtPair) {
      inputVault = input.isNative
          ? TonDedustContracts.nativeVault
          : TonDedustContracts.usdtVault;
    } else {
      inputVault = await _dedustVaultAddress(input);
      final vaultAsset = await _dedustVaultAsset(inputVault);
      if (!_dedustSameAsset(vaultAsset, input)) {
        throw const TonServiceException(
          'DeDust input vault does not hold the input asset.',
        );
      }
      final vaultInfo = await accountInfo(inputVault);
      if (!vaultInfo.active) {
        throw const TonServiceException('DeDust input vault is not active.');
      }
    }
    String? userJettonWallet;
    if (!input.isNative) {
      userJettonWallet = (await jettonWalletAddress(
        owner,
        input.contract!,
      )).address;
    }
    return TonDedustQuote(
      input: input,
      output: output,
      amountIn: amountIn,
      amountOut: amountOut,
      amountOutMin: amountOutMin,
      slippageBps: slippageBps,
      deadline: deadline,
      pool: pool,
      inputVault: inputVault,
      userJettonWallet: userJettonWallet,
      reserveIn: reserveIn,
      reserveOut: reserveOut,
      feeNumerator: fee.$1,
      feeDenominator: fee.$2,
      priceImpact: priceImpact,
    );
  }

  /// Builds and signs the single wallet v4R2 message for a DeDust swap.
  /// Native TON goes to the native vault; jetton input is a TEP-74 transfer
  /// to the jetton vault with the DeDust swap payload as its forward payload.
  Future<TonTransferPlan> prepareDedustSwap({
    required TonAccount from,
    required TonDedustQuote quote,
    bool Function()? canSign,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (quote.deadline <= now + 30 || quote.deadline > now + 1200) {
      throw const TonServiceException(
        'The swap quote deadline expired or is out of bounds. Get a new quote.',
      );
    }
    if (quote.amountIn <= BigInt.zero ||
        quote.amountOutMin <= BigInt.zero ||
        quote.amountOutMin > quote.amountOut) {
      throw const TonServiceException('Swap quote amounts are invalid.');
    }
    final expectedPool = await _dedustPoolAddress(quote.input, quote.output);
    if (expectedPool != quote.pool) {
      throw const TonServiceException(
        'Swap quote pool does not match the verified factory pool.',
      );
    }
    final expectedVault = await _dedustVaultAddress(quote.input);
    if (expectedVault != quote.inputVault) {
      throw const TonServiceException(
        'Swap quote input vault does not match the verified factory vault.',
      );
    }
    final info = await accountInfo(from.address);
    if (!info.active) {
      throw const TonServiceException(
        'The TON wallet is not active yet; receive TON first.',
      );
    }
    await _verifyWalletKey(from, info);
    final reserve = BigInt.from(10000000);
    final validUntil = now + TonWallet.defaultValidSeconds;
    if (quote.input.isNative) {
      final value = quote.amountIn + TonDedustContracts.nativeSwapGas;
      if (info.balanceNano < value + reserve) {
        throw const TonServiceException(
          'TON balance cannot cover the swap amount and vault gas.',
        );
      }
      final body = TonDedust.nativeSwapBody(
        amount: quote.amountIn,
        pool: quote.pool,
        limit: quote.amountOutMin,
        deadline: quote.deadline,
        recipient: from.address,
      );
      return TonWallet.buildInternalMessage(
        from: from,
        destination: quote.inputVault,
        amountNano: value,
        body: body,
        seqno: info.seqno,
        active: info.active,
        validUntil: validUntil,
        bounce: true,
        canSign: canSign,
      );
    }
    if (info.balanceNano < TonDedustContracts.jettonMessageValue + reserve) {
      throw const TonServiceException(
        'TON balance cannot cover the jetton swap attached gas.',
      );
    }
    final walletInfo = await jettonWalletInfo(
      from.address,
      quote.input.contract!,
    );
    if (!walletInfo.active) {
      throw const TonServiceException(
        'The sender jetton wallet is not deployed yet.',
      );
    }
    if (walletInfo.balance < quote.amountIn) {
      throw const TonServiceException(
        'The jetton balance is insufficient for this swap.',
      );
    }
    final payload = TonDedust.jettonSwapPayload(
      pool: quote.pool,
      limit: quote.amountOutMin,
      deadline: quote.deadline,
      recipient: from.address,
    );
    final plan = TonWallet.buildJettonTransfer(
      from: from,
      jettonMaster: quote.input.contract!,
      senderJettonWallet: walletInfo.wallet.rawAddress,
      destinationOwner: quote.inputVault,
      amount: quote.amountIn,
      attachedTon: TonDedustContracts.jettonMessageValue,
      forwardTonAmount: TonDedustContracts.jettonForwardGas,
      seqno: info.seqno,
      active: info.active,
      validUntil: validUntil,
      forwardPayload: payload,
      canSign: canSign,
    );
    return plan.message;
  }

  TonSwapAsset get _dedustUsdtAsset => TonSwapAsset.fromToken(
    defaultTonTokens.firstWhere(
      (token) => token.master == TonDedustContracts.usdtMaster,
    ),
  );

  Future<String> _dedustVaultAddress(TonSwapAsset asset) async {
    final result = await _runGetMethod(
      TonDedustContracts.factory,
      'get_vault_address',
      [
        ['tvm.Slice', _dedustAssetCell(asset).toBase64()],
      ],
    );
    return _dedustCanonicalAddress(TupleReader(result.items).readAddress());
  }

  Future<String> _dedustPoolAddress(
    TonSwapAsset input,
    TonSwapAsset output,
  ) async {
    final result = await _runGetMethod(
      TonDedustContracts.factory,
      'get_pool_address',
      [
        ['num', '0x0'],
        ['tvm.Slice', _dedustAssetCell(input).toBase64()],
        ['tvm.Slice', _dedustAssetCell(output).toBase64()],
      ],
    );
    return _dedustCanonicalAddress(TupleReader(result.items).readAddress());
  }

  /// Normalizes a get-method address result to the canonical bounceable
  /// basechain form so comparisons do not depend on friendly flags.
  String _dedustCanonicalAddress(TonAddress address) {
    final normalized = TonWallet.parseAddress(
      '${address.workchain.id}:${BytesUtils.toHexString(address.hash)}',
      network,
    );
    return normalized
        .toFriendly(bounceable: true, testOnly: network.isTestnet)
        .toString();
  }

  Future<List<TonSwapAsset>> _dedustPoolAssets(String pool) async {
    final result = await _runGetMethod(pool, 'get_assets', const []);
    final reader = TupleReader(result.items);
    return [
      _dedustAssetFromCell(reader.readCell()),
      _dedustAssetFromCell(reader.readCell()),
    ];
  }

  Future<List<BigInt>> _dedustReserves(String pool) async {
    final result = await _runGetMethod(pool, 'get_reserves', const []);
    final reader = TupleReader(result.items);
    return [reader.readBigNumber(), reader.readBigNumber()];
  }

  Future<(int, int)> _dedustTradeFee(String pool) async {
    final result = await _runGetMethod(pool, 'get_trade_fee', const []);
    final reader = TupleReader(result.items);
    return (reader.readNumber(), reader.readNumber());
  }

  Future<(TonSwapAsset, BigInt, BigInt)> _dedustEstimate(
    String pool,
    TonSwapAsset input,
    BigInt amountIn,
  ) async {
    final result = await _runGetMethod(pool, 'estimate_swap_out', [
      ['tvm.Slice', _dedustAssetCell(input).toBase64()],
      ['num', '0x${amountIn.toRadixString(16)}'],
    ]);
    final reader = TupleReader(result.items);
    return (
      _dedustAssetFromCell(reader.readCell()),
      reader.readBigNumber(),
      reader.readBigNumber(),
    );
  }

  Future<TonSwapAsset> _dedustVaultAsset(String vault) async {
    final result = await _runGetMethod(vault, 'get_asset', const []);
    return _dedustAssetFromCell(TupleReader(result.items).readCell());
  }

  Cell _dedustAssetCell(TonSwapAsset asset) {
    if (asset.isNative) {
      return beginCell().storeUint(0, 4).endCell();
    }
    final address = TonWallet.parseAddress(asset.contract!, network);
    return beginCell()
        .storeUint(1, 4)
        .storeInt(address.workchain.id, 8)
        .storeBuffer(address.hash)
        .endCell();
  }

  TonSwapAsset _dedustAssetFromCell(Cell cell) {
    final slice = cell.beginParse();
    final type = slice.loadUint(4);
    if (type == 0) return TonSwapAsset.native;
    if (type == 1) {
      final workchain = slice.loadInt(8);
      final hash = slice.loadBuffer(32);
      return TonSwapAsset(
        symbol: 'JETTON',
        name: 'Jetton',
        contract: '$workchain:${BytesUtils.toHexString(hash)}',
        decimals: 0,
      );
    }
    throw const TonServiceException('DeDust asset type is not supported.');
  }

  bool _dedustSameAsset(TonSwapAsset a, TonSwapAsset b) {
    if (a.isNative || b.isNative) return a.isNative && b.isNative;
    final left = TonWallet.parseAddress(a.contract!, network);
    final right = TonWallet.parseAddress(b.contract!, network);
    return left.workchain.id == right.workchain.id &&
        BytesUtils.toHexString(left.hash) == BytesUtils.toHexString(right.hash);
  }

  Future<TonTransferPlan> prepareTransfer({
    required TonAccount from,
    required String to,
    required BigInt amountNano,
    bool Function()? canSign,
  }) async {
    final destination = TonWallet.parseAddress(to, from.network);
    final destinationInfo = await accountInfo(to);
    if (destinationInfo.accountState == 'frozen') {
      throw const TonServiceException(
        'The recipient account is frozen; sending is disabled.',
      );
    }
    final bool bounce;
    if (destinationInfo.active) {
      bounce = destination.isFriendly ? destination.isBounceable : true;
    } else {
      // A non-bounceable transfer funds a nonexist/uninit account; a
      // bounceable transfer to an undeployed account would return instead.
      bounce = false;
    }
    final info = await accountInfo(from.address);
    await _verifyWalletKey(from, info);
    final reserve = BigInt.from(10000000); // 0.01 TON for fees
    if (info.balanceNano < amountNano + reserve) {
      throw const TonWalletException(
        'Amount plus the network-fee reserve exceeds the TON balance.',
      );
    }
    final validUntil =
        DateTime.now().millisecondsSinceEpoch ~/ 1000 +
        TonWallet.defaultValidSeconds;
    return TonWallet.buildTransfer(
      from: from,
      to: to,
      amountNano: amountNano,
      seqno: info.seqno,
      active: info.active,
      validUntil: validUntil,
      bounce: bounce,
      canSign: canSign,
    );
  }

  Future<TonJettonTransferPlan> prepareJettonTransfer({
    required TonAccount from,
    required TonToken token,
    required String to,
    required BigInt amount,
    BigInt? attachedTon,
    BigInt? forwardTonAmount,
    bool Function()? canSign,
  }) async {
    final attached = attachedTon ?? BigInt.from(100000000);
    final forward = forwardTonAmount ?? BigInt.from(10000000);
    TonWallet.parseAddress(to, from.network);
    TonWallet.parseAddress(token.master, from.network);
    final info = await accountInfo(from.address);
    if (!info.active) {
      throw const TonServiceException(
        'The TON wallet is not active yet; receive TON first.',
      );
    }
    await _verifyWalletKey(from, info);
    final reserve = BigInt.from(10000000);
    if (info.balanceNano < attached + reserve) {
      throw const TonServiceException(
        'The TON balance cannot cover the attached jetton gas amount.',
      );
    }
    final senderWallet = await jettonWalletInfo(from.rawAddress, token.master);
    if (!senderWallet.active) {
      throw const TonServiceException(
        'The sender jetton wallet is not deployed yet.',
      );
    }
    if (senderWallet.balance < amount) {
      throw const TonServiceException(
        'The loaded jetton balance is insufficient.',
      );
    }
    TonWallet.parseAddress(to, from.network);
    final destinationWallet = await jettonWalletInfo(to, token.master);
    if (!destinationWallet.active) {
      throw const TonServiceException(
        'The recipient jetton wallet is not deployed. Sending is disabled '
        'for this recipient; no state-init deployment is attempted.',
      );
    }
    final validUntil =
        DateTime.now().millisecondsSinceEpoch ~/ 1000 +
        TonWallet.defaultValidSeconds;
    return TonWallet.buildJettonTransfer(
      from: from,
      jettonMaster: token.master,
      senderJettonWallet: senderWallet.wallet.rawAddress,
      destinationOwner: to,
      amount: amount,
      attachedTon: attached,
      forwardTonAmount: forward,
      seqno: info.seqno,
      active: info.active,
      validUntil: validUntil,
      canSign: canSign,
    );
  }

  Future<void> _verifyWalletKey(TonAccount from, TonAccountInfo info) async {
    if (!info.active) return;
    if (info.walletType != null && info.walletType != 'wallet v4 r2') {
      throw TonServiceException(
        'On-chain wallet type is ${info.walletType}; this signer only '
        'supports wallet v4R2.',
      );
    }
    if (info.walletId != null && info.walletId != 698983191) {
      throw TonServiceException(
        'On-chain wallet_id is ${info.walletId}; this signer only supports '
        'the standard v4R2 subwallet id.',
      );
    }
    final onchain = await getPublicKey(from.address);
    final expected = BytesUtils.toHexString(from.publicKey).toLowerCase();
    if (onchain != expected) {
      throw const TonServiceException(
        'The on-chain wallet public key does not match this account. Nothing '
        'was signed.',
      );
    }
  }

  Future<TonJettonWallet> jettonWalletAddress(
    String owner,
    String master,
  ) async {
    final ownerAddress = TonWallet.parseAddress(owner, network);
    final masterAddress = TonWallet.parseAddress(master, network);
    final ownerSlice = beginCell()
        .storeAddress(ownerAddress)
        .endCell()
        .toBase64();
    final response = await _runGetMethod(
      masterAddress.toString(),
      'get_wallet_address',
      [
        ['tvm.Slice', ownerSlice],
      ],
    );
    final address = TupleReader(response.items).readAddress();
    return TonJettonWallet(
      owner: owner,
      master: master,
      address: address
          .toFriendly(bounceable: false, testOnly: network.isTestnet)
          .toString(),
      rawAddress: address.toRawAddress(),
    );
  }

  Future<TonJettonWalletInfo> jettonWalletInfo(
    String owner,
    String master,
  ) async {
    final wallet = await jettonWalletAddress(owner, master);
    final info = await accountInfo(wallet.rawAddress);
    if (!info.active) {
      return TonJettonWalletInfo(
        wallet: wallet,
        balance: BigInt.zero,
        active: false,
      );
    }
    final response = await _runGetMethod(
      wallet.rawAddress,
      'get_wallet_data',
      const [],
    );
    final reader = TupleReader(response.items);
    final balance = reader.readBigNumber();
    final walletOwner = reader.readAddress();
    final walletMaster = reader.readAddress();
    final expectedOwner = TonWallet.parseAddress(owner, network);
    final expectedMaster = TonWallet.parseAddress(master, network);
    if (walletOwner.toRawAddress() != expectedOwner.toRawAddress() ||
        walletMaster.toRawAddress() != expectedMaster.toRawAddress()) {
      throw const TonServiceException(
        'Jetton wallet owner/minter does not match the requested pair.',
      );
    }
    return TonJettonWalletInfo(wallet: wallet, balance: balance, active: true);
  }

  Future<List<TonTokenBalance>> jettonBalances(
    String owner,
    List<TonToken> tokens,
  ) async {
    final rows = <TonTokenBalance>[];
    for (final token in tokens) {
      final info = await jettonWalletInfo(owner, token.master);
      rows.add(
        TonTokenBalance(
          token: token,
          jettonWallet: info.wallet.address,
          amount: info.balance,
          active: info.active,
        ),
      );
    }
    return rows;
  }

  /// Reads the jetton master's `get_jetton_data`, merges on-chain semi-chain
  /// metadata with its off-chain URI when needed, and rejects missing
  /// name/symbol/decimals instead of guessing.
  Future<TonToken> jettonMetadata(String master) async {
    final masterText = master.trim();
    final masterAddress = TonWallet.parseAddress(masterText, network);
    final response = await _runGetMethod(
      masterAddress.toString(),
      'get_jetton_data',
      const [],
    );
    final minter = MinterWalletState.fromTupple(TupleReader(response.items));
    final metadata = minter.metadata;
    String? name;
    String? symbol;
    int? decimals;
    String? uri;
    if (metadata is JettonOnChainMetadata) {
      name = metadata.name?.trim();
      symbol = metadata.symbol?.trim();
      decimals = metadata.decimals;
      uri = metadata.uri;
    } else if (metadata is JettonOffChainMetadata) {
      uri = metadata.uri;
    } else {
      throw const TonServiceException(
        'Jetton metadata format is not supported; no metadata guessed.',
      );
    }
    if (name == null || symbol == null || decimals == null) {
      if (uri == null || uri.isEmpty) {
        throw const TonServiceException(
          'Jetton metadata is missing name/symbol/decimals and has no URI.',
        );
      }
      final json = await _fetchMetadataJson(uri);
      name ??= json['name']?.toString().trim();
      symbol ??= json['symbol']?.toString().trim();
      decimals ??= int.tryParse('${json['decimals'] ?? ''}');
    }
    if (name == null ||
        name.isEmpty ||
        symbol == null ||
        symbol.isEmpty ||
        decimals == null) {
      throw const TonServiceException(
        'Jetton metadata does not provide a verified name, symbol and '
        'decimals.',
      );
    }
    if (name.length > 80 || symbol.length > 32) {
      throw const TonServiceException('Jetton metadata is unreasonably long.');
    }
    if (_hasControlCharacter(name) || _hasControlCharacter(symbol)) {
      throw const TonServiceException(
        'Jetton metadata contains control characters.',
      );
    }
    if (decimals < 0 || decimals > 255) {
      throw const TonServiceException('Jetton decimals are not a uint8.');
    }
    return TonToken(
      master: masterText,
      name: name,
      symbol: symbol,
      decimals: decimals,
    );
  }

  Future<TonCenterRunMethodResponse> _runGetMethod(
    String address,
    String method,
    List<dynamic> stack,
  ) async {
    final map = await _rpcMap('runGetMethod', {
      'address': address,
      'method': method,
      'stack': stack,
    }, logMethod: method);
    try {
      final response = TonCenterRunMethodResponse.fromJson(map);
      if (response.exitCode != 0) {
        throw TonServiceException(
          'TON $method failed (exit_code ${response.exitCode}).',
        );
      }
      return response;
    } on TonServiceException {
      rethrow;
    } catch (error) {
      throw TonServiceException('TON $method response is invalid: $error');
    }
  }

  Future<Map<String, dynamic>> _fetchMetadataJson(String rawUri) async {
    final uri = Uri.tryParse(rawUri.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.host == 'localhost' ||
        uri.host.endsWith('.local') ||
        _looksLikeIpAddress(uri.host)) {
      throw const TonServiceException(
        'Jetton metadata URI is not a safe HTTPS URL.',
      );
    }
    _guard();
    final response = await trackNativeRequest(
      chain: network.key,
      method: 'jetton metadata',
      action: () async {
        final request = http.Request('GET', uri)..followRedirects = false;
        final streamed = await _client
            .send(request)
            .timeout(const Duration(seconds: 20));
        if (streamed.contentLength != null &&
            streamed.contentLength! > 100000) {
          throw const TonServiceException('Jetton metadata is too large.');
        }
        final response = await http.Response.fromStream(streamed);
        if (response.statusCode != 200) {
          throw TonServiceException(
            'Jetton metadata request failed '
            '(HTTP ${response.statusCode}).',
          );
        }
        if (response.body.length > 100000) {
          throw const TonServiceException('Jetton metadata is too large.');
        }
        return response;
      },
    );
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const TonServiceException('Jetton metadata is not valid JSON.');
    }
    if (decoded is! Map) {
      throw const TonServiceException('Jetton metadata is not a JSON object.');
    }
    return decoded.cast<String, dynamic>();
  }

  static bool _looksLikeIpAddress(String host) {
    if (host.contains(':')) return true;
    final parts = host.split('.');
    if (parts.length != 4) return false;
    return parts.every((part) {
      final value = int.tryParse(part);
      return value != null && value >= 0 && value <= 255;
    });
  }

  static bool _hasControlCharacter(String value) =>
      value.runes.any((rune) => rune < 0x20 || rune == 0x7f);
}
