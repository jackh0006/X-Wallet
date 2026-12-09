import 'dart:async';
import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart' show BytesUtils;
import 'package:http/http.dart' as http;
import 'package:ton_dart/ton_dart.dart' hide TonAccount;

import '../net/privacy_client.dart';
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

  Future<dynamic> _rpcResult(String method, Map<String, dynamic> params) async {
    _guard();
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
  }

  Future<Map<String, dynamic>> _rpcMap(
    String method,
    Map<String, dynamic> params,
  ) async {
    final result = await _rpcResult(method, params);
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
    });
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
    final request = http.Request('GET', uri)..followRedirects = false;
    final streamed = await _client
        .send(request)
        .timeout(const Duration(seconds: 20));
    if (streamed.contentLength != null && streamed.contentLength! > 100000) {
      throw const TonServiceException('Jetton metadata is too large.');
    }
    final response = await http.Response.fromStream(streamed);
    if (response.statusCode != 200) {
      throw TonServiceException(
        'Jetton metadata request failed (HTTP ${response.statusCode}).',
      );
    }
    if (response.body.length > 100000) {
      throw const TonServiceException('Jetton metadata is too large.');
    }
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
