import 'dart:async';
import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart'
    show BigRational, BytesUtils, QuickCrypto;
import 'package:http/http.dart' as http;

import '../net/native_node_log.dart';
import '../net/privacy_client.dart';
import 'tron_swap.dart';
import 'tron_token.dart';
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

class TronTokenTransferPlan {
  const TronTokenTransferPlan({
    required this.txId,
    required this.rawData,
    required this.rawDataHex,
    required this.rawDataJson,
    required this.signature,
    required this.ownerAddress,
    required this.toAddress,
    required this.contract,
    required this.amount,
    required this.feeLimitSun,
  });

  final String txId;
  final List<int> rawData;
  final String rawDataHex;

  /// The node's raw_data object, verified against [rawData] before signing.
  final Map<String, dynamic> rawDataJson;

  /// 65-byte `r || s || v` signature over SHA-256(rawData).
  final List<int> signature;
  final String ownerAddress;
  final String toAddress;
  final String contract;
  final BigInt amount;
  final int feeLimitSun;

  String get signatureHex => BytesUtils.toHexString(signature);

  Map<String, dynamic> broadcastJson() => {
    'visible': false,
    'txID': txId,
    'raw_data': rawDataJson,
    'raw_data_hex': rawDataHex,
    'signature': [signatureHex],
  };
}

class TronContractCallPlan {
  const TronContractCallPlan({
    required this.txId,
    required this.rawData,
    required this.rawDataHex,
    required this.rawDataJson,
    required this.signature,
    required this.ownerAddress,
    required this.contract,
    required this.functionName,
    required this.functionSelector,
    required this.parameter,
    required this.callValueSun,
    required this.feeLimitSun,
  });

  final String txId;
  final List<int> rawData;
  final String rawDataHex;
  final Map<String, dynamic> rawDataJson;
  final List<int> signature;
  final String ownerAddress;
  final String contract;
  final String functionName;
  final String functionSelector;
  final String parameter;
  final BigInt callValueSun;
  final int feeLimitSun;

  String get signatureHex => BytesUtils.toHexString(signature);

  Map<String, dynamic> broadcastJson() => {
    'visible': false,
    'txID': txId,
    'raw_data': rawDataJson,
    'raw_data_hex': rawDataHex,
    'signature': [signatureHex],
  };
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
    Map<String, dynamic> body, {
    String? method,
  }) async {
    _guard();
    return trackNativeRequest(
      chain: network.key,
      method: method ?? path.split('/').last,
      action: () async {
        final response = await _client
            .post(
              Uri.parse('$_endpoint$path'),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 25));
        return _decode(response);
      },
    );
  }

  Future<Map<String, dynamic>> _get(Uri uri, {required String method}) async {
    _guard();
    return trackNativeRequest(
      chain: network.key,
      method: method,
      action: () async {
        final response = await _client
            .get(uri)
            .timeout(const Duration(seconds: 25));
        return _decode(response);
      },
    );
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
  Future<TronBroadcastResult> broadcastTransaction(TronTransferPlan plan) =>
      _broadcast(plan.broadcastJson(), plan.txId);

  /// Broadcasts a signed TRC20 transfer and verifies the node's txid.
  /// Call [waitConfirmed] with the returned txid for the solidified receipt
  /// and contract result.
  Future<TronBroadcastResult> broadcastTokenTransfer(
    TronTokenTransferPlan plan,
  ) => _broadcast(plan.broadcastJson(), plan.txId);

  Future<TronBroadcastResult> _broadcast(
    Map<String, dynamic> body,
    String expectedTxId,
  ) async {
    final map = await _post('/wallet/broadcasttransaction', body);
    if (map['result'] != true) {
      final code = '${map['code'] ?? 'BROADCAST_ERROR'}';
      final message = _decodeMessage(map['message']);
      throw TronServiceException(
        'The Tron node rejected the transaction ($code)'
        '${message.isEmpty ? '.' : ': $message'}',
      );
    }
    final txId = '${map['txid'] ?? expectedTxId}';
    if (txId.isEmpty) {
      throw const TronServiceException(
        'The Tron node accepted the broadcast without a txid.',
      );
    }
    if (txId.toLowerCase() != expectedTxId.toLowerCase()) {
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
    final map = await _get(uri, method: 'history');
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

  static const String _zeroOwnerHex =
      '410000000000000000000000000000000000000000';
  static const String _triggerSmartContractTypeUrl =
      'type.googleapis.com/protocol.TriggerSmartContract';

  /// Default caller-side energy cap for a TRC20 transfer: 100 TRX. This is a
  /// cap, not a fee; unused energy is not charged.
  static const int defaultTokenFeeLimitSun = 100000000;

  /// `wallet/triggerconstantcontract` `balanceOf(address)`.
  Future<BigInt> tokenBalance(String owner, String contract) async {
    final ownerHex = TronWallet.addressToHex41(owner);
    final contractHex = TronWallet.addressToHex41(contract);
    final map = await _triggerConstant(
      ownerAddressHex: ownerHex,
      contractAddressHex: contractHex,
      functionSelector: 'balanceOf(address)',
      parameter: TronTokenAbi.balanceOfParameter(owner),
    );
    final result = _constantResult(map).first;
    try {
      return TronTokenAbi.decodeUint(result);
    } on TronTokenException catch (error) {
      throw TronServiceException('TRC20 balanceOf result is invalid: $error');
    }
  }

  Future<List<TronTokenBalance>> tokenBalances(
    String owner,
    List<TronToken> tokens,
  ) async {
    final rows = <TronTokenBalance>[];
    for (final token in tokens) {
      rows.add(
        TronTokenBalance(
          token: token,
          amount: await tokenBalance(owner, token.contract),
        ),
      );
    }
    return rows;
  }

  /// Reads `name()`, `symbol()` and `decimals()` directly from the contract.
  /// Any failed call rejects the contract; no symbol or decimals are guessed.
  Future<TronToken> tokenMetadata(String contract) async {
    final contractText = contract.trim();
    final contractHex = TronWallet.addressToHex41(contractText);
    try {
      final name = (await _tokenString(contractHex, 'name()')).trim();
      final symbol = (await _tokenString(contractHex, 'symbol()')).trim();
      final decimals = await _tokenDecimals(contractHex);
      if (name.isEmpty || symbol.isEmpty) {
        throw const TronServiceException(
          'TRC20 metadata returned an empty name or symbol.',
        );
      }
      if (name.length > 80 || symbol.length > 32) {
        throw const TronServiceException(
          'TRC20 metadata is unreasonably long.',
        );
      }
      if (_hasControlCharacter(name) || _hasControlCharacter(symbol)) {
        throw const TronServiceException(
          'TRC20 metadata contains control characters.',
        );
      }
      return TronToken(
        contract: contractText,
        name: name,
        symbol: symbol,
        decimals: decimals,
      );
    } on TronServiceException {
      rethrow;
    } on TronTokenException catch (error) {
      throw TronServiceException('Invalid TRC20 metadata: $error');
    } catch (error) {
      throw TronServiceException('Could not read TRC20 metadata: $error');
    }
  }

  /// Conservative caller-side energy cap for a SunSwap V2 swap. It is a cap,
  /// not a fee; unused energy is not charged.
  static const int defaultSwapFeeLimitSun = 300000000;

  bool _sunSwapVerified = false;
  final Map<String, TronPairInfo?> _pairCache = {};

  /// Reads `allowance(owner, spender)` from a TRC20 contract.
  Future<BigInt> trc20Allowance({
    required String owner,
    required String token,
    required String spender,
  }) async {
    final ownerHex = TronWallet.addressToHex41(owner);
    final tokenHex = TronWallet.addressToHex41(token);
    final map = await _triggerConstant(
      ownerAddressHex: ownerHex,
      contractAddressHex: tokenHex,
      functionSelector: TronTokenAbi.allowanceFunction,
      parameter: TronTokenAbi.allowanceParameter(owner, spender),
    );
    final result = _constantResult(map).first;
    try {
      return TronTokenAbi.decodeUint(result);
    } on TronTokenException catch (error) {
      throw TronServiceException('TRC20 allowance result is invalid: $error');
    }
  }

  /// Calls the verified SunSwap router `getAmountsOut(amountIn, path)`.
  Future<List<BigInt>> tokenAmountsOut({
    required BigInt amountIn,
    required List<String> path,
  }) async {
    if (amountIn <= BigInt.zero) {
      throw const TronServiceException('Swap amount must be above zero.');
    }
    if (path.length < 2 || path.length > 4) {
      throw const TronServiceException(
        'SunSwap path must contain 2 to 4 verified addresses.',
      );
    }
    final map = await _triggerConstant(
      ownerAddressHex: _zeroOwnerHex,
      contractAddressHex: TronWallet.addressToHex41(TronSwapContracts.router),
      functionSelector: TronTokenAbi.getAmountsOutFunction,
      parameter: TronTokenAbi.getAmountsOutParameter(amountIn, path),
    );
    final result = _constantResult(map).first;
    List<BigInt> amounts;
    try {
      amounts = TronTokenAbi.decodeUintArray(result);
    } on TronTokenException catch (error) {
      throw TronServiceException(
        'SunSwap getAmountsOut result is invalid: $error',
      );
    }
    if (amounts.length != path.length ||
        amounts.first != amountIn ||
        amounts.any((amount) => amount <= BigInt.zero)) {
      throw const TronServiceException(
        'SunSwap getAmountsOut returned an inconsistent amount array.',
      );
    }
    return amounts;
  }

  /// Reads the verified factory pair and its reserves. Returns null when the
  /// factory has no pair for the two tokens.
  Future<TronPairInfo?> pairInfo(String tokenA, String tokenB) async {
    final key = ([tokenA, tokenB]..sort()).join(':');
    if (_pairCache.containsKey(key)) return _pairCache[key];
    final factoryHex = TronWallet.addressToHex41(TronSwapContracts.factory);
    final pairMap = await _triggerConstant(
      ownerAddressHex: _zeroOwnerHex,
      contractAddressHex: factoryHex,
      functionSelector: TronTokenAbi.getPairFunction,
      parameter: TronTokenAbi.getPairParameter(tokenA, tokenB),
    );
    final pairWord = _normalizedWord(_constantResult(pairMap).first);
    if (pairWord == '0' * 64) {
      _pairCache[key] = null;
      return null;
    }
    final pair = TronTokenAbi.decodeAddressWord(pairWord);
    final pairHex = TronWallet.addressToHex41(pair);
    final reservesMap = await _triggerConstant(
      ownerAddressHex: _zeroOwnerHex,
      contractAddressHex: pairHex,
      functionSelector: TronTokenAbi.getReservesFunction,
      parameter: '',
    );
    final reservesHex = _stripHex(_constantResult(reservesMap).first);
    if (reservesHex.length < 192) {
      throw const TronServiceException(
        'SunSwap pair reserves result is malformed.',
      );
    }
    final reserve0 = TronTokenAbi.decodeUint(reservesHex.substring(0, 64));
    final reserve1 = TronTokenAbi.decodeUint(reservesHex.substring(64, 128));
    final token0 = await _constantAddress(pairHex, TronTokenAbi.token0Function);
    final token1 = await _constantAddress(pairHex, TronTokenAbi.token1Function);
    final info = TronPairInfo(
      pair: pair,
      token0: token0,
      token1: token1,
      reserve0: reserve0,
      reserve1: reserve1,
    );
    _pairCache[key] = info;
    return info;
  }

  /// Proves the hardcoded SunSwap V2 defaults against the live chain:
  /// router.factory() must be [TronSwapContracts.factory],
  /// router.WETH() must be [TronSwapContracts.wtrx], the WTRX/USDT pair must
  /// exist with positive reserves, and getAmountsOut must return a live quote.
  Future<void> verifySunSwap() async {
    if (network.isTestnet) {
      throw const TronServiceException(
        'SunSwap swaps are enabled on Tron mainnet only.',
      );
    }
    if (_sunSwapVerified) return;
    try {
      final routerHex = TronWallet.addressToHex41(TronSwapContracts.router);
      final factory = await _constantAddress(routerHex, 'factory()');
      if (factory != TronSwapContracts.factory) {
        throw TronServiceException(
          'Router factory is $factory, expected ${TronSwapContracts.factory}.',
        );
      }
      final weth = await _constantAddress(routerHex, 'WETH()');
      if (weth != TronSwapContracts.wtrx) {
        throw TronServiceException(
          'Router WETH is $weth, expected ${TronSwapContracts.wtrx}.',
        );
      }
      final pair = await pairInfo(
        TronSwapContracts.wtrx,
        TronSwapContracts.usdt,
      );
      if (pair == null ||
          pair.reserve0 <= BigInt.zero ||
          pair.reserve1 <= BigInt.zero) {
        throw const TronServiceException(
          'WTRX/USDT pair has no positive reserves.',
        );
      }
      final probe = await tokenAmountsOut(
        amountIn: BigInt.from(1000000),
        path: [TronSwapContracts.wtrx, TronSwapContracts.usdt],
      );
      if (probe.length != 2 || probe.last <= BigInt.zero) {
        throw const TronServiceException(
          'WTRX/USDT getAmountsOut probe returned no output.',
        );
      }
      _sunSwapVerified = true;
    } catch (error) {
      throw TronServiceException(
        'SunSwap contract verification failed: $error',
      );
    }
  }

  /// Quotes an exact-input SunSwap V2 swap. Candidate paths are verified with
  /// `getAmountsOut`; the best verified output wins, and no local price is
  /// ever invented.
  Future<TronSwapQuote> quoteSunSwap({
    required TronSwapAsset input,
    required TronSwapAsset output,
    required BigInt amountIn,
    required int slippageBps,
    int deadlineSeconds = 1200,
  }) async {
    if (network.isTestnet) {
      throw const TronServiceException(
        'SunSwap swaps are enabled on Tron mainnet only.',
      );
    }
    if (amountIn <= BigInt.zero) {
      throw const TronServiceException('Swap amount must be above zero.');
    }
    if (slippageBps < 0 || slippageBps > 10000) {
      throw const TronServiceException('Slippage must be between 0% and 100%.');
    }
    if (deadlineSeconds < 60 || deadlineSeconds > 1200) {
      throw const TronServiceException(
        'Swap deadline must be between 1 and 20 minutes.',
      );
    }
    await verifySunSwap();
    final candidates = tronSwapPathCandidates(input: input, output: output);
    final successes = <(List<String>, List<BigInt>)>[];
    Object? lastError;
    for (final path in candidates) {
      try {
        final amounts = await tokenAmountsOut(amountIn: amountIn, path: path);
        if (amounts.length == path.length && amounts.last > BigInt.zero) {
          successes.add((path, amounts));
        }
      } catch (error) {
        lastError = error;
      }
    }
    if (successes.isEmpty) {
      throw TronServiceException(
        'No verified SunSwap path returned a quote.'
        '${lastError == null ? '' : ' Last error: $lastError'}',
      );
    }
    successes.sort((a, b) {
      final byOutput = b.$2.last.compareTo(a.$2.last);
      return byOutput != 0 ? byOutput : a.$1.length.compareTo(b.$1.length);
    });
    final chosen = successes.first;
    final amountOut = chosen.$2.last;
    final amountOutMin =
        amountOut * BigInt.from(10000 - slippageBps) ~/ BigInt.from(10000);
    if (amountOutMin <= BigInt.zero) {
      throw const TronServiceException(
        'Minimum received rounds down to zero; increase the amount or reduce '
        'slippage.',
      );
    }
    final deadline =
        DateTime.now().millisecondsSinceEpoch ~/ 1000 + deadlineSeconds;
    final function = TronSwapFunction.forAssets(input, output);
    BigInt? reserveIn;
    BigInt? reserveOut;
    BigRational? priceImpact;
    if (chosen.$1.length == 2) {
      try {
        final pair = await pairInfo(chosen.$1[0], chosen.$1[1]);
        if (pair != null) {
          final inReserve = pair.reserveFor(chosen.$1[0]);
          final outReserve = pair.reserveFor(chosen.$1[1]);
          if (inReserve != null &&
              outReserve != null &&
              inReserve > BigInt.zero &&
              outReserve > BigInt.zero) {
            reserveIn = inReserve;
            reserveOut = outReserve;
            final expectedWithFee = BigRational(
              amountIn * BigInt.from(997) * outReserve,
              denominator: inReserve * BigInt.from(1000),
            );
            var impact =
                BigRational.one - (BigRational(amountOut) / expectedWithFee);
            if (impact.isNegative) impact = BigRational.zero;
            priceImpact = impact;
          }
        }
      } catch (_) {
        // Reserves are optional; the verified amounts above are still usable.
      }
    }
    return TronSwapQuote(
      input: input,
      output: output,
      path: chosen.$1,
      amountIn: amountIn,
      amountOut: amountOut,
      amountOutMin: amountOutMin,
      slippageBps: slippageBps,
      deadline: deadline,
      callValueSun: input.isTrx ? amountIn : BigInt.zero,
      functionName: function.name,
      selector: function.selector,
      reserveIn: reserveIn,
      reserveOut: reserveOut,
      priceImpact: priceImpact,
    );
  }

  /// Builds a generic TriggerSmartContract call through the node, verifies the
  /// exact owner/contract/calldata/call_value/fee_limit/txID, and signs the
  /// SHA-256 digest locally. Used by both TRC20 transfers and SunSwap.
  Future<TronContractCallPlan> buildContractCall({
    required TronAccount from,
    required String contract,
    required String functionName,
    required String functionSelector,
    required String parameter,
    required BigInt callValueSun,
    required int feeLimitSun,
    bool Function()? canSign,
  }) async {
    final contractText = contract.trim();
    if (!TronWallet.isValidAddress(contractText)) {
      throw const TronWalletException('Invalid contract address.');
    }
    if (!RegExp(r'^[0-9a-fA-F]{8}$').hasMatch(functionSelector)) {
      throw const TronWalletException('Invalid contract function selector.');
    }
    final parameterText = parameter.trim().toLowerCase();
    if (parameterText.isNotEmpty &&
        (parameterText.length.isOdd ||
            !RegExp(r'^[0-9a-fA-F]+$').hasMatch(parameterText))) {
      throw const TronWalletException('Invalid contract call parameter.');
    }
    if (callValueSun < BigInt.zero || callValueSun > TronWallet.maxInt64) {
      throw const TronWalletException('TRX call value is invalid.');
    }
    if (feeLimitSun <= 0 || BigInt.from(feeLimitSun) > TronWallet.maxInt64) {
      throw const TronWalletException('Contract fee limit is invalid.');
    }
    final ownerHex = from.addressHex;
    final contractHex = TronWallet.addressToHex41(contractText);
    final expectedData = '${functionSelector.toLowerCase()}$parameterText';
    final map = await _post('/wallet/triggersmartcontract', {
      'owner_address': ownerHex,
      'contract_address': contractHex,
      'function_selector': functionName,
      'parameter': parameterText,
      'fee_limit': feeLimitSun,
      'call_value': callValueSun.toInt(),
      'visible': false,
    });
    final result = map['result'];
    if (result is Map &&
        (result['result'] == false || result['code'] != null)) {
      final code = '${result['code'] ?? map['code'] ?? 'CONTRACT_CALL_FAILED'}';
      final message = _decodeMessage(result['message'] ?? map['message']);
      throw TronServiceException(
        'The Tron node refused to build the contract call ($code)'
        '${message.isEmpty ? '.' : ': $message'}',
      );
    }
    final tx = map['transaction'];
    if (tx is! Map) {
      throw const TronServiceException(
        'The Tron node returned no contract transaction.',
      );
    }
    final rawDataHex = '${tx['raw_data_hex'] ?? ''}'.trim();
    final rawDataJson = tx['raw_data'];
    final txId = '${tx['txID'] ?? ''}'.trim();
    if (rawDataJson is! Map ||
        rawDataHex.isEmpty ||
        rawDataHex.length.isOdd ||
        !RegExp(r'^[0-9a-fA-F]+$').hasMatch(rawDataHex)) {
      throw const TronServiceException(
        'The Tron node returned an invalid contract transaction.',
      );
    }
    final rawData = BytesUtils.fromHexString(rawDataHex);
    final digest = QuickCrypto.sha256Hash(rawData);
    final expectedTxId = BytesUtils.toHexString(digest);
    if (txId.toLowerCase() != expectedTxId) {
      throw const TronServiceException(
        'Contract txID does not match SHA-256(raw_data_hex). Nothing was '
        'signed.',
      );
    }
    _verifyContractRawData(
      rawData: rawData,
      rawDataJson: Map<String, dynamic>.from(rawDataJson),
      expectedOwnerHex: ownerHex,
      expectedContractHex: contractHex,
      expectedDataHex: expectedData,
      expectedCallValue: callValueSun.toInt(),
      expectedFeeLimit: feeLimitSun,
    );
    if (canSign != null && !canSign()) {
      throw const TronServiceException(
        'The wallet session changed before signing. Nothing was signed.',
      );
    }
    final signature = from.signDigest(digest);
    TronWallet.verifySignature(
      from: from,
      digest: digest,
      signature: signature,
    );
    return TronContractCallPlan(
      txId: txId,
      rawData: rawData,
      rawDataHex: rawDataHex,
      rawDataJson: Map<String, dynamic>.from(rawDataJson),
      signature: signature,
      ownerAddress: from.address,
      contract: contractText,
      functionName: functionName,
      functionSelector: functionSelector.toLowerCase(),
      parameter: parameterText,
      callValueSun: callValueSun,
      feeLimitSun: feeLimitSun,
    );
  }

  /// Builds an exact-amount `approve(router, amount)` and refuses when the
  /// current allowance already covers the swap. No unlimited approval is ever
  /// built.
  Future<TronContractCallPlan> buildApprove({
    required TronAccount from,
    required TronToken token,
    required BigInt amount,
    int feeLimitSun = defaultTokenFeeLimitSun,
    bool Function()? canSign,
  }) async {
    if (amount <= BigInt.zero || amount > TronTokenAbi.maxUint256) {
      throw const TronWalletException('Approval amount is invalid.');
    }
    final allowance = await trc20Allowance(
      owner: from.address,
      token: token.contract,
      spender: TronSwapContracts.router,
    );
    if (allowance >= amount) {
      throw const TronServiceException(
        'The current allowance already covers this swap; no approval is '
        'needed.',
      );
    }
    return buildContractCall(
      from: from,
      contract: token.contract,
      functionName: TronTokenAbi.approveFunction,
      functionSelector: TronTokenAbi.approveSelector,
      parameter: TronTokenAbi.approveParameter(
        TronSwapContracts.router,
        amount,
      ),
      callValueSun: BigInt.zero,
      feeLimitSun: feeLimitSun,
      canSign: canSign,
    );
  }

  /// Builds the verified SunSwap V2 router call. The recipient is always the
  /// wallet owner; no caller-supplied `to` is accepted.
  Future<TronContractCallPlan> buildSunSwap({
    required TronAccount from,
    required TronSwapQuote quote,
    int feeLimitSun = defaultSwapFeeLimitSun,
    bool Function()? canSign,
  }) async {
    if (quote.path.length < 2 || quote.path.length > 4) {
      throw const TronServiceException('SunSwap path is invalid.');
    }
    if (quote.amountIn <= BigInt.zero ||
        quote.amountOutMin <= BigInt.zero ||
        quote.amountOutMin > quote.amountOut) {
      throw const TronServiceException(
        'SunSwap quote amounts or minimum received are invalid.',
      );
    }
    if (!quote.input.isTrx && quote.callValueSun != BigInt.zero) {
      throw const TronServiceException(
        'A token-input swap must not attach TRX call value.',
      );
    }
    final inputContract = quote.input.contract;
    if (quote.input.isTrx) {
      if (quote.path.first != TronSwapContracts.wtrx ||
          quote.callValueSun != quote.amountIn) {
        throw const TronServiceException(
          'TRX-input swap path or call value is inconsistent.',
        );
      }
    } else if (quote.path.first != inputContract) {
      throw const TronServiceException(
        'Swap path does not start with the input token.',
      );
    }
    final outputContract = quote.output.contract;
    if (quote.output.isTrx) {
      if (quote.path.last != TronSwapContracts.wtrx ||
          quote.callValueSun != BigInt.zero) {
        throw const TronServiceException(
          'TRX-output swap path or call value is inconsistent.',
        );
      }
    } else if (quote.path.last != outputContract) {
      throw const TronServiceException(
        'Swap path does not end with the output token.',
      );
    }
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (quote.deadline <= now + 30 || quote.deadline > now + 1200) {
      throw const TronServiceException(
        'The swap quote deadline has expired or is out of bounds. Get a new '
        'quote.',
      );
    }
    final function = TronSwapFunction.forAssets(quote.input, quote.output);
    if (quote.functionName != function.name ||
        quote.selector != function.selector) {
      throw const TronServiceException(
        'The swap function does not match the verified direction.',
      );
    }
    final to = from.address;
    final parameter = quote.input.isTrx
        ? TronTokenAbi.swapExactETHForTokensParameter(
            amountOutMin: quote.amountOutMin,
            path: quote.path,
            to: to,
            deadline: quote.deadline,
          )
        : quote.output.isTrx
        ? TronTokenAbi.swapExactTokensForETHParameter(
            amountIn: quote.amountIn,
            amountOutMin: quote.amountOutMin,
            path: quote.path,
            to: to,
            deadline: quote.deadline,
          )
        : TronTokenAbi.swapExactTokensForTokensParameter(
            amountIn: quote.amountIn,
            amountOutMin: quote.amountOutMin,
            path: quote.path,
            to: to,
            deadline: quote.deadline,
          );
    return buildContractCall(
      from: from,
      contract: TronSwapContracts.router,
      functionName: function.name,
      functionSelector: function.selector,
      parameter: parameter,
      callValueSun: quote.callValueSun,
      feeLimitSun: feeLimitSun,
      canSign: canSign,
    );
  }

  Future<TronBroadcastResult> broadcastContractCall(
    TronContractCallPlan plan,
  ) => _broadcast(plan.broadcastJson(), plan.txId);

  Future<String> _constantAddress(
    String contractHex,
    String functionSelector, [
    String parameter = '',
  ]) async {
    final map = await _triggerConstant(
      ownerAddressHex: _zeroOwnerHex,
      contractAddressHex: contractHex,
      functionSelector: functionSelector,
      parameter: parameter,
    );
    return TronTokenAbi.decodeAddressWord(_constantResult(map).first);
  }

  static String _normalizedWord(String input) {
    var text = input.trim().toLowerCase();
    if (text.startsWith('0x')) text = text.substring(2);
    if (text.length > 64 || !RegExp(r'^[0-9a-f]*$').hasMatch(text)) {
      throw const TronServiceException('Contract address word is malformed.');
    }
    return text.padLeft(64, '0');
  }

  static String _stripHex(String input) {
    var text = input.trim().toLowerCase();
    if (text.startsWith('0x')) text = text.substring(2);
    if (text.isEmpty || !RegExp(r'^[0-9a-f]+$').hasMatch(text)) {
      throw const TronServiceException('Contract result is not hex.');
    }
    return text;
  }

  /// Builds a `transfer(address,uint256)` through `wallet/triggersmartcontract`,
  /// verifies the node's raw_data/txID against the exact transfer requested,
  /// then signs SHA-256(raw_data) locally.
  Future<TronTokenTransferPlan> buildTokenTransfer({
    required TronAccount from,
    required TronToken token,
    required String to,
    required BigInt amount,
    int feeLimitSun = defaultTokenFeeLimitSun,
    bool Function()? canSign,
  }) async {
    if (!TronWallet.isValidAddress(to)) {
      throw const TronWalletException('Recipient is not a Tron address.');
    }
    if (amount <= BigInt.zero) {
      throw const TronWalletException('Amount must be greater than zero.');
    }
    if (amount > TronTokenAbi.maxUint256) {
      throw const TronWalletException('Token amount is too large.');
    }
    if (feeLimitSun <= 0 || BigInt.from(feeLimitSun) > TronWallet.maxInt64) {
      throw const TronWalletException('TRC20 fee limit is invalid.');
    }
    final call = await buildContractCall(
      from: from,
      contract: token.contract,
      functionName: TronTokenAbi.transferFunction,
      functionSelector: TronTokenAbi.transferSelector,
      parameter: TronTokenAbi.transferParameter(to, amount),
      callValueSun: BigInt.zero,
      feeLimitSun: feeLimitSun,
      canSign: canSign,
    );
    return TronTokenTransferPlan(
      txId: call.txId,
      rawData: call.rawData,
      rawDataHex: call.rawDataHex,
      rawDataJson: call.rawDataJson,
      signature: call.signature,
      ownerAddress: from.address,
      toAddress: to,
      contract: token.contract,
      amount: amount,
      feeLimitSun: feeLimitSun,
    );
  }

  Future<Map<String, dynamic>> _triggerConstant({
    required String ownerAddressHex,
    required String contractAddressHex,
    required String functionSelector,
    required String parameter,
  }) => _post('/wallet/triggerconstantcontract', {
    'owner_address': ownerAddressHex,
    'contract_address': contractAddressHex,
    'function_selector': functionSelector,
    'parameter': parameter,
    'visible': false,
  });

  Future<String> _tokenString(String contractHex, String label) async {
    final map = await _triggerConstant(
      ownerAddressHex: _zeroOwnerHex,
      contractAddressHex: contractHex,
      functionSelector: label,
      parameter: '',
    );
    final result = _constantResult(map).first;
    try {
      return TronTokenAbi.decodeString(result);
    } on TronTokenException catch (error) {
      throw TronServiceException('TRC20 $label result is invalid: $error');
    }
  }

  Future<int> _tokenDecimals(String contractHex) async {
    final map = await _triggerConstant(
      ownerAddressHex: _zeroOwnerHex,
      contractAddressHex: contractHex,
      functionSelector: 'decimals()',
      parameter: '',
    );
    final result = _constantResult(map).first;
    try {
      return TronTokenAbi.decodeUint8(result);
    } on TronTokenException catch (error) {
      throw TronServiceException('TRC20 decimals() result is invalid: $error');
    }
  }

  List<String> _constantResult(Map<String, dynamic> map) {
    final result = map['result'];
    if (result is Map) {
      final code = '${result['code'] ?? map['code'] ?? ''}';
      final message = _decodeMessage(result['message'] ?? map['message']);
      if (result['result'] == false || code.isNotEmpty) {
        final label = code.isEmpty ? 'CONTRACT_CALL_FAILED' : code;
        throw TronServiceException(
          'Contract call failed ($label)${message.isEmpty ? '.' : ': $message'}',
        );
      }
    }
    final list = map['constant_result'];
    if (list is! List || list.isEmpty) {
      throw const TronServiceException(
        'Contract call returned no value (reverted or not a contract).',
      );
    }
    final out = <String>[];
    for (final item in list) {
      final text = '${item ?? ''}'.trim();
      if (text.isEmpty) {
        throw const TronServiceException(
          'Contract call returned an empty value.',
        );
      }
      out.add(text);
    }
    return out;
  }

  void _verifyContractRawData({
    required List<int> rawData,
    required Map<String, dynamic> rawDataJson,
    required String expectedOwnerHex,
    required String expectedContractHex,
    required String expectedDataHex,
    required int expectedCallValue,
    required int expectedFeeLimit,
  }) {
    final rawFields = _parseProto(rawData);
    final contracts = rawFields.where((field) => field.number == 11).toList();
    if (contracts.length != 1) {
      throw const TronServiceException(
        'TRC20 raw_data must contain exactly one contract.',
      );
    }
    final contractBytesField = contracts.single.bytes;
    if (contractBytesField == null) {
      throw const TronServiceException(
        'TRC20 raw_data contract field is malformed.',
      );
    }
    final contractFields = _parseProto(contractBytesField);
    if (_requiredVarint(contractFields, 1) != 31) {
      throw const TronServiceException(
        'TRC20 raw_data contract is not TriggerSmartContract.',
      );
    }
    final anyFields = _parseProto(_requiredBytes(contractFields, 2));
    final typeUrl = _requiredString(anyFields, 1);
    if (typeUrl != _triggerSmartContractTypeUrl) {
      throw const TronServiceException('TRC20 contract type_url is wrong.');
    }
    final valueFields = _parseProto(_requiredBytes(anyFields, 2));
    final owner = _requiredBytes(valueFields, 1);
    final contract = _requiredBytes(valueFields, 2);
    final callValue = _optionalVarint(valueFields, 3) ?? 0;
    final data = _requiredBytes(valueFields, 4);
    final callTokenValue = _optionalVarint(valueFields, 5) ?? 0;
    final tokenId = _optionalVarint(valueFields, 6) ?? 0;
    final ownerBytes = BytesUtils.fromHexString(expectedOwnerHex);
    final contractBytes = BytesUtils.fromHexString(expectedContractHex);
    final dataBytes = BytesUtils.fromHexString(expectedDataHex);
    if (!_bytesEqual(owner, ownerBytes) ||
        !_bytesEqual(contract, contractBytes) ||
        !_bytesEqual(data, dataBytes)) {
      throw const TronServiceException(
        'TRC20 raw_data does not match the requested owner/contract/amount. '
        'Nothing was signed.',
      );
    }
    if (callValue != expectedCallValue || callTokenValue != 0 || tokenId != 0) {
      throw const TronServiceException(
        'Contract raw_data call_value or token value does not match the '
        'request. Nothing was signed.',
      );
    }
    final feeLimit = _optionalVarint(rawFields, 18) ?? 0;
    if (feeLimit != expectedFeeLimit) {
      throw const TronServiceException(
        'TRC20 raw_data fee_limit does not match the request.',
      );
    }
    final refBytes = _requiredBytes(rawFields, 1);
    final refHash = _requiredBytes(rawFields, 4);
    final expiration = _requiredVarint(rawFields, 8);
    final timestamp = _requiredVarint(rawFields, 14);
    if (refBytes.length != 2 ||
        refHash.length != 8 ||
        expiration <= 0 ||
        timestamp <= 0) {
      throw const TronServiceException(
        'TRC20 raw_data has invalid TAPOS fields.',
      );
    }
    final jsonContracts = rawDataJson['contract'];
    if (jsonContracts is! List || jsonContracts.length != 1) {
      throw const TronServiceException(
        'TRC20 raw_data JSON contract list is wrong.',
      );
    }
    final jsonContract = jsonContracts.first;
    if (jsonContract is! Map) {
      throw const TronServiceException(
        'TRC20 raw_data JSON contract is wrong.',
      );
    }
    final jsonType = '${jsonContract['type'] ?? ''}';
    final parameter = jsonContract['parameter'];
    if (jsonType != 'TriggerSmartContract' || parameter is! Map) {
      throw const TronServiceException(
        'TRC20 raw_data JSON contract type is wrong.',
      );
    }
    if ('${parameter['type_url'] ?? ''}' != _triggerSmartContractTypeUrl) {
      throw const TronServiceException(
        'TRC20 raw_data JSON type_url is wrong.',
      );
    }
    final value = parameter['value'];
    if (value is! Map) {
      throw const TronServiceException('TRC20 raw_data JSON value is missing.');
    }
    final jsonCallRaw = value['call_value'];
    var jsonCallValue = 0;
    if (jsonCallRaw != null) {
      if (jsonCallRaw is num) {
        jsonCallValue = jsonCallRaw.toInt();
      } else {
        final parsed = int.tryParse('$jsonCallRaw');
        if (parsed == null) {
          throw const TronServiceException(
            'Contract raw_data JSON call_value is malformed.',
          );
        }
        jsonCallValue = parsed;
      }
    }
    if (jsonCallValue != expectedCallValue) {
      throw const TronServiceException(
        'Contract raw_data JSON call_value does not match the request.',
      );
    }
    if ('${value['owner_address'] ?? ''}'.toLowerCase() !=
            expectedOwnerHex.toLowerCase() ||
        '${value['contract_address'] ?? ''}'.toLowerCase() !=
            expectedContractHex.toLowerCase() ||
        '${value['data'] ?? ''}'.toLowerCase() !=
            expectedDataHex.toLowerCase()) {
      throw const TronServiceException(
        'TRC20 raw_data JSON does not match the requested transfer. '
        'Nothing was signed.',
      );
    }
    final jsonExpiration = rawDataJson['expiration'];
    final jsonTimestamp = rawDataJson['timestamp'];
    final jsonFeeLimit = rawDataJson['fee_limit'];
    if ('${rawDataJson['ref_block_bytes'] ?? ''}'.toLowerCase() !=
            BytesUtils.toHexString(refBytes).toLowerCase() ||
        '${rawDataJson['ref_block_hash'] ?? ''}'.toLowerCase() !=
            BytesUtils.toHexString(refHash).toLowerCase() ||
        jsonExpiration is! num ||
        jsonExpiration.toInt() != expiration ||
        jsonTimestamp is! num ||
        jsonTimestamp.toInt() != timestamp ||
        jsonFeeLimit is! num ||
        jsonFeeLimit.toInt() != feeLimit) {
      throw const TronServiceException(
        'TRC20 raw_data JSON does not match its raw_data_hex.',
      );
    }
  }

  static bool _bytesEqual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _hasControlCharacter(String value) =>
      value.runes.any((rune) => rune < 0x20 || rune == 0x7f);

  static List<_ProtoField> _parseProto(List<int> data) =>
      _ProtoReader(data).readFields();

  static List<_ProtoField> _fields(List<_ProtoField> fields, int number) =>
      fields.where((field) => field.number == number).toList();

  static _ProtoField _requiredField(List<_ProtoField> fields, int number) {
    final matches = _fields(fields, number);
    if (matches.length != 1) {
      throw const TronServiceException(
        'TRC20 raw_data has a missing or repeated field.',
      );
    }
    return matches.single;
  }

  static int _requiredVarint(List<_ProtoField> fields, int number) {
    final field = _requiredField(fields, number);
    if (field.varint == null) {
      throw const TronServiceException(
        'TRC20 raw_data has a non-varint field.',
      );
    }
    return field.varint!;
  }

  static int? _optionalVarint(List<_ProtoField> fields, int number) {
    final matches = _fields(fields, number);
    if (matches.isEmpty) return null;
    if (matches.length != 1 || matches.single.varint == null) {
      throw const TronServiceException(
        'TRC20 raw_data has a malformed varint field.',
      );
    }
    return matches.single.varint;
  }

  static List<int> _requiredBytes(List<_ProtoField> fields, int number) {
    final field = _requiredField(fields, number);
    if (field.bytes == null) {
      throw const TronServiceException('TRC20 raw_data has a non-bytes field.');
    }
    return field.bytes!;
  }

  static String _requiredString(List<_ProtoField> fields, int number) {
    final bytes = _requiredBytes(fields, number);
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw const TronServiceException('TRC20 raw_data type_url is not UTF-8.');
    }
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

class _ProtoField {
  const _ProtoField(this.number, this.wireType, this.varint, this.bytes);
  final int number;
  final int wireType;
  final int? varint;
  final List<int>? bytes;
}

/// Minimal protobuf reader used only to re-check the node's TRC20 raw_data
/// before signing. It skips fixed-width unknown fields and rejects malformed
/// data.
class _ProtoReader {
  _ProtoReader(this.data);
  final List<int> data;
  int _offset = 0;

  List<_ProtoField> readFields() {
    final fields = <_ProtoField>[];
    while (_offset < data.length) {
      final tag = _readVarint();
      final number = tag >> 3;
      final wireType = tag & 7;
      if (number <= 0) {
        throw const TronServiceException(
          'TRC20 raw_data contains an invalid protobuf field.',
        );
      }
      switch (wireType) {
        case 0:
          fields.add(_ProtoField(number, wireType, _readVarint(), null));
          break;
        case 1:
          _skip(8);
          break;
        case 2:
          final length = _readVarint();
          if (length < 0 || _offset + length > data.length) {
            throw const TronServiceException(
              'TRC20 raw_data contains a truncated protobuf field.',
            );
          }
          fields.add(
            _ProtoField(
              number,
              wireType,
              null,
              data.sublist(_offset, _offset + length),
            ),
          );
          _offset += length;
          break;
        case 5:
          _skip(4);
          break;
        default:
          throw const TronServiceException(
            'TRC20 raw_data contains an unsupported protobuf wire type.',
          );
      }
    }
    return fields;
  }

  int _readVarint() {
    var result = 0;
    var shift = 0;
    while (true) {
      if (_offset >= data.length) {
        throw const TronServiceException(
          'TRC20 raw_data contains a truncated varint.',
        );
      }
      final byte = data[_offset++];
      result |= (byte & 0x7f) << shift;
      if (byte & 0x80 == 0) return result;
      shift += 7;
      if (shift > 63) {
        throw const TronServiceException(
          'TRC20 raw_data contains an oversized varint.',
        );
      }
    }
  }

  void _skip(int count) {
    if (_offset + count > data.length) {
      throw const TronServiceException(
        'TRC20 raw_data contains a truncated field.',
      );
    }
    _offset += count;
  }
}
