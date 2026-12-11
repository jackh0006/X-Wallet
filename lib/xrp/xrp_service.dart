import 'dart:async';
import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart'
    show BigRational, BytesUtils;
import 'package:http/http.dart' as http;
import 'package:xrpl_dart/xrpl_dart.dart';

import '../net/native_node_log.dart';
import '../net/privacy_client.dart';
import 'xrp_issued_asset.dart';
import 'xrp_wallet.dart';

/// Minimal JSON-RPC bridge for xrpl_dart that uses the wallet's privacy
/// transport. The XRP node therefore follows the same Direct/Tor/proxy route
/// and cold-mode guard as every other wallet request.
class XrpHttpService with XRPServiceProvider {
  XrpHttpService(
    this.url,
    this.client, {
    this.killSwitch,
    this.chainKey = 'xrp-mainnet',
  });

  @override
  final String url;
  final http.Client client;
  final bool Function()? killSwitch;
  final String chainKey;
  final Duration defaultTimeout = const Duration(seconds: 25);

  @override
  Future<XRPServiceResponse> doRequest(
    XRPRequestDetails params, {
    Duration? timeout,
  }) async {
    if (killSwitch?.call() == true) {
      throw StateError(
        'The network kill switch is on: no XRP request is allowed.',
      );
    }
    return trackNativeRequest(
      chain: chainKey,
      method: params.method,
      action: () async {
        final response = await client
            .post(
              params.encodeUrl(url),
              headers: params.headers,
              body: params.encodeBody(),
            )
            .timeout(timeout ?? defaultTimeout);
        return params.toResponse(
          response.bodyBytes,
          statusCode: response.statusCode,
        );
      },
    );
  }
}

class XrpNodeProbe {
  const XrpNodeProbe({
    required this.latencyMs,
    required this.endpoint,
    required this.serverState,
  });

  final int latencyMs;
  final String endpoint;
  final String serverState;
}

class XrpAccountInfo {
  const XrpAccountInfo({
    required this.address,
    required this.balanceDrops,
    required this.sequence,
    required this.ownerCount,
    required this.exists,
    this.ledgerIndex,
  });

  final String address;
  final BigInt balanceDrops;
  final int sequence;
  final int ownerCount;
  final bool exists;
  final int? ledgerIndex;

  static XrpAccountInfo empty(String address) => XrpAccountInfo(
    address: address,
    balanceDrops: BigInt.zero,
    sequence: 0,
    ownerCount: 0,
    exists: false,
  );
}

class XrpFees {
  const XrpFees({
    required this.openFeeDrops,
    required this.baseReserveDrops,
    required this.ownerReserveDrops,
  });

  final BigInt openFeeDrops;
  final BigInt baseReserveDrops;
  final BigInt ownerReserveDrops;
}

class XrpHistoryRow {
  const XrpHistoryRow({
    required this.hash,
    required this.type,
    required this.ledgerIndex,
    required this.success,
    required this.validated,
    required this.direction,
    required this.amountDrops,
    this.destination,
  });

  final String hash;
  final String type;
  final int? ledgerIndex;
  final bool success;
  final bool validated;
  final String direction; // in, out, self, other
  final BigInt? amountDrops;
  final String? destination;
}

class XrpPreparedTransaction<T extends SubmittableTransaction> {
  const XrpPreparedTransaction({
    required this.transaction,
    required this.feeDrops,
    required this.sequence,
    required this.lastLedgerSequence,
  });

  final T transaction;
  final BigInt feeDrops;
  final int sequence;
  final int lastLedgerSequence;
}

class XrpPreparedPayment extends XrpPreparedTransaction<Payment> {
  const XrpPreparedPayment({
    required super.transaction,
    required super.feeDrops,
    required super.sequence,
    required super.lastLedgerSequence,
  });
}

class XrpOpenOffer {
  const XrpOpenOffer({
    required this.sequence,
    required this.takerGets,
    required this.takerPays,
    required this.flags,
    required this.quality,
    this.expiration,
  });

  final int sequence;
  final BaseAmount takerGets;
  final BaseAmount takerPays;
  final int flags;
  final String quality;
  final int? expiration;

  factory XrpOpenOffer.fromAccountOffer(AccountOffer offer) => XrpOpenOffer(
    sequence: offer.seq,
    takerGets: offer.takerGets,
    takerPays: offer.takerPays,
    flags: offer.flags,
    quality: offer.quality,
    expiration: offer.expiration,
  );
}

class XrpService {
  XrpService({
    required this.network,
    String? rpcUrl,
    http.Client? client,
    bool Function()? killSwitch,
  }) : _killSwitch = killSwitch {
    _client = client ?? createRpcClient();
    _endpoint = rpcUrl ?? network.rpcUrl;
    _provider = XRPProvider(
      XrpHttpService(
        _endpoint,
        _client,
        killSwitch: killSwitch,
        chainKey: network.key,
      ),
    );
  }

  final XrpNetworkSpec network;
  final bool Function()? _killSwitch;
  late final String _endpoint;
  late final http.Client _client;
  late final XRPProvider _provider;

  XRPProvider get provider => _provider;

  /// One JSON-RPC `server_info` call. It proves the node is reachable and is
  /// used by Settings -> Nodes; it does not query any account.
  Future<XrpNodeProbe> testNode() async {
    if (_killSwitch?.call() == true) {
      throw StateError(
        'The network kill switch is on: no XRP request is allowed.',
      );
    }
    final stopwatch = Stopwatch()..start();
    return trackNativeRequest(
      chain: network.key,
      method: 'server_info',
      action: () async {
        final response = await _client
            .post(
              Uri.parse(_endpoint),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'method': 'server_info',
                'params': [<String, dynamic>{}],
              }),
            )
            .timeout(const Duration(seconds: 20));
        if (response.statusCode != 200) {
          throw StateError(
            'XRP node test failed (HTTP ${response.statusCode}).',
          );
        }
        final decoded = jsonDecode(response.body);
        if (decoded is! Map || decoded['result'] is! Map) {
          throw StateError('XRP node answered without a result.');
        }
        final info = (decoded['result'] as Map)['info'];
        final state = info is Map
            ? '${info['server_state'] ?? 'unknown'}'
            : 'unknown';
        return XrpNodeProbe(
          latencyMs: stopwatch.elapsedMilliseconds,
          endpoint: _endpoint,
          serverState: state,
        );
      },
    );
  }

  /// Raw JSON-RPC for methods whose xrpl_dart request models include null
  /// fields that rippled rejects (`book_offers` taker, `account_lines` peer,
  /// `account_offers` marker). The request still uses the wallet's privacy
  /// client and the same kill-switch guard as every other XRP call.
  Future<Map<String, dynamic>> _rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (_killSwitch?.call() == true) {
      throw StateError(
        'The network kill switch is on: no XRP request is allowed.',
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
                'method': method,
                'params': [?params],
              }),
            )
            .timeout(const Duration(seconds: 25));
        if (response.statusCode != 200) {
          throw StateError(
            'XRPL $method failed (HTTP ${response.statusCode}).',
          );
        }
        final decoded = jsonDecode(response.body);
        if (decoded is! Map || decoded['result'] is! Map) {
          throw StateError('XRPL $method answered without a result.');
        }
        final result = Map<String, dynamic>.from(decoded['result'] as Map);
        if (result['status'] == 'error') {
          throw StateError(
            'XRPL $method refused the request: '
                    '${result['error'] ?? 'unknown'} '
                    '${result['error_message'] ?? ''}'
                .trim(),
          );
        }
        return result;
      },
    );
  }

  Future<XrpAccountInfo> accountInfo(String address) async {
    try {
      final result = await _provider.request(
        XRPRequestAccountInfo(account: address),
      );
      return XrpAccountInfo(
        address: address,
        balanceDrops: BigInt.parse(result.accountData.balance),
        sequence: result.accountData.sequence,
        ownerCount: result.accountData.ownerCount,
        exists: true,
        ledgerIndex: result.ledgerIndex,
      );
    } on Exception catch (error) {
      final text = error.toString();
      if (text.contains('actNotFound')) {
        return XrpAccountInfo.empty(address);
      }
      rethrow;
    }
  }

  Future<XrpFees> fees() async {
    final fee = await _provider.request(XRPRequestFee());
    final state = await _provider.request(XRPRequestServerState());
    final ledger = state.state.validatedLedger;
    return XrpFees(
      openFeeDrops: fee.getFeeType(type: XrplFeeType.open),
      baseReserveDrops: BigInt.from(ledger?.reserveBase ?? 1000000),
      ownerReserveDrops: BigInt.from(ledger?.reserveInc ?? 200000),
    );
  }

  Future<List<XrpHistoryRow>> history(String address, {int limit = 20}) async {
    final result = await _provider.request(
      XRPRequestAccountTx(account: address, limit: limit),
    );
    final rows = <XrpHistoryRow>[];
    for (final row in result.transactions) {
      final hash = row.hash ?? '';
      if (hash.isEmpty) continue;
      final tx = row.txJson?.transaction;
      final json = tx?.toJson() ?? const <String, dynamic>{};
      final account = '${json['Account'] ?? ''}';
      final destination = json['Destination']?.toString();
      final type = '${json['TransactionType'] ?? 'Transaction'}';
      final rawAmount = json['Amount'];
      BigInt? amount;
      if (rawAmount is String && RegExp(r'^[0-9]+$').hasMatch(rawAmount)) {
        amount = BigInt.parse(rawAmount);
      }
      final direction = destination == null
          ? 'other'
          : destination.toLowerCase() == address.toLowerCase()
          ? 'in'
          : account.toLowerCase() == address.toLowerCase()
          ? 'out'
          : 'other';
      rows.add(
        XrpHistoryRow(
          hash: hash,
          type: type,
          ledgerIndex: row.ledgerIndex,
          success: row.meta?.transactionResult == 'tesSUCCESS',
          validated: row.validated == true,
          direction: direction,
          amountDrops: amount,
          destination: destination,
        ),
      );
    }
    return rows;
  }

  /// Reads trust lines for [address], following the API marker with a safety
  /// cap of 4,000 lines.
  Future<List<XrpTrustLine>> trustLines(String address) async {
    final lines = <XrpTrustLine>[];
    String? marker;
    try {
      for (var page = 0; page < 10; page++) {
        final result = await _rpc('account_lines', {
          'account': address,
          'limit': 400,
          'ledger_index': 'validated',
          'marker': ?marker,
        });
        final parsed = AccountLinesResult.fromJson(result);
        lines.addAll(parsed.lines.map(XrpTrustLine.fromLine));
        final next = parsed.marker;
        if (next is! String || next.isEmpty) break;
        marker = next;
      }
    } on Exception catch (error) {
      if (error.toString().contains('actNotFound')) return const [];
      rethrow;
    }
    return lines;
  }

  /// Lists the account's outstanding offers, following the API marker with a
  /// safety cap of 4,000 offers.
  Future<List<XrpOpenOffer>> openOffers(String address) async {
    final offers = <XrpOpenOffer>[];
    String? marker;
    try {
      for (var page = 0; page < 10; page++) {
        final result = await _rpc('account_offers', {
          'account': address,
          'limit': 400,
          'strict': true,
          'ledger_index': 'validated',
          'marker': ?marker,
        });
        final parsed = AccountOffersResult.fromJson(result);
        offers.addAll(
          (parsed.offers ?? const []).map(XrpOpenOffer.fromAccountOffer),
        );
        final next = parsed.marker;
        if (next is! String || next.isEmpty) break;
        marker = next;
      }
    } on Exception catch (error) {
      if (error.toString().contains('actNotFound')) return const [];
      rethrow;
    }
    return offers;
  }

  /// Retrieves the direct order book and computes an exact-size quote.
  ///
  /// `book_offers` takes the destination as `taker_gets` and the source as
  /// `taker_pays`; each returned offer then exposes the destination in its
  /// `TakerGets` and the source in its `TakerPays`. Only direct offers are
  /// used. No pathfinding or AMM liquidity is mixed in.
  Future<XrpBookQuote> quoteSwap({
    required XrpIssuedAsset asset,
    required XrpTradeDirection direction,
    required BigRational sourceAmount,
    required BigRational slippageTolerance,
    int limit = 100,
  }) async {
    if (direction == XrpTradeDirection.xrpToIssued &&
        sourceAmount.denominator != BigInt.one) {
      throw const XrpAssetException('XRP amounts are whole drops.');
    }
    final BaseCurrency destination = direction == XrpTradeDirection.xrpToIssued
        ? asset.currencySpec
        : XRPCurrency();
    final BaseCurrency source = direction == XrpTradeDirection.xrpToIssued
        ? XRPCurrency()
        : asset.currencySpec;
    final result = await _rpc('book_offers', {
      'taker_gets': destination.toJson(),
      'taker_pays': source.toJson(),
      'limit': limit.clamp(1, 400),
      'ledger_index': 'validated',
    });
    if (result['validated'] == false) {
      throw StateError('The XRP Ledger returned an unvalidated order book.');
    }
    final offers = <XrpBookOffer>[];
    for (final item in (result['offers'] as List? ?? const [])) {
      if (item is! Map) continue;
      final json = Map<String, dynamic>.from(item);
      final ledger = LedgerEntryOffer.fromJson(json);
      final getsIsIssued = _isIssuedAsset(ledger.takerGets, asset);
      final paysIsIssued = _isIssuedAsset(ledger.takerPays, asset);
      final orientationOk = direction == XrpTradeDirection.xrpToIssued
          ? getsIsIssued && _isXrp(ledger.takerPays)
          : _isXrp(ledger.takerGets) && paysIsIssued;
      if (!orientationOk) {
        throw StateError(
          'The XRPL node returned an offer for a different asset book.',
        );
      }
      offers.add(
        XrpBookOffer(
          account: ledger.account,
          sequence: ledger.sequence,
          takerGets: ledger.takerGets,
          takerPays: ledger.takerPays,
          takerGetsFunded: json['taker_gets_funded'] == null
              ? null
              : BaseAmount.fromJson(json['taker_gets_funded']),
          takerPaysFunded: json['taker_pays_funded'] == null
              ? null
              : BaseAmount.fromJson(json['taker_pays_funded']),
          quality: json['quality']?.toString(),
        ),
      );
    }
    final quote = XrpDex.quote(
      direction: direction,
      asset: asset,
      sourceAmount: sourceAmount,
      offers: offers,
      slippageTolerance: slippageTolerance,
    );
    final ledgerIndex =
        result['ledger_index'] ?? result['ledger_current_index'];
    return quote.copyWithLedgerIndex(ledgerIndex is int ? ledgerIndex : null);
  }

  bool _isXrp(BaseAmount amount) => amount.type == AmountType.native;

  bool _isIssuedAsset(BaseAmount amount, XrpIssuedAsset asset) {
    if (amount.type != AmountType.issue) return false;
    final issued = amount as IssuedCurrencyAmount;
    return issued.currency == asset.currency && issued.issuer == asset.issuer;
  }

  Future<XrpPreparedPayment> preparePayment({
    required XrpAccount account,
    required String destinationInput,
    required BigInt amountDrops,
    String? destinationTagInput,
  }) async {
    if (amountDrops <= BigInt.zero) {
      throw const XrpWalletException('Amount must be above zero.');
    }
    final (destination, xTag) = XrpWallet.parseDestination(
      destinationInput,
      network,
    );
    int? tag = xTag;
    final tagText = destinationTagInput?.trim() ?? '';
    if (tagText.isNotEmpty) {
      final parsed = int.tryParse(tagText);
      if (parsed == null || parsed < 0 || parsed > 0xFFFFFFFF) {
        throw const XrpWalletException('Destination tag must be 0–4294967295.');
      }
      if (tag != null && tag != parsed) {
        throw const XrpWalletException(
          'The X-address tag and the typed destination tag disagree.',
        );
      }
      tag = parsed;
    }
    final tx = Payment(
      amount: XRPAmount(amountDrops),
      destination: destination,
      destinationTag: tag,
      account: account.address,
      signer: XRPLSignature.signer(account.publicKeyHex),
    );
    await XRPHelper.autoFill(_provider, tx, feeType: XrplFeeType.open);
    final prepared = _prepared(tx);
    return XrpPreparedPayment(
      transaction: prepared.transaction,
      feeDrops: prepared.feeDrops,
      sequence: prepared.sequence,
      lastLedgerSequence: prepared.lastLedgerSequence,
    );
  }

  /// Builds a TrustSet that creates, updates or removes one trust line.
  /// A limit of `0` removes the line; the caller must ensure the balance is
  /// zero first, otherwise the line may remain with a zero limit.
  Future<XrpPreparedTransaction<TrustSet>> prepareTrustSet({
    required XrpAccount account,
    required XrpIssuedAsset asset,
    required String limit,
  }) async {
    final normalized = XrpAmounts.normalizeIssued(limit, field: 'Trust limit');
    final normalizedValue = BigRational.parseDecimal(normalized);
    final lines = await trustLines(account.address);
    for (final line in lines) {
      if (!line.matches(asset)) continue;
      if (normalizedValue == BigRational.zero &&
          line.balanceRational != BigRational.zero) {
        throw XrpAssetException(
          'The ${asset.currency} trust line still has a balance of '
          '${line.balance}. Redeem or transfer it before removing the line.',
        );
      }
      if (normalizedValue > BigRational.zero &&
          normalizedValue < line.balanceRational) {
        throw XrpAssetException(
          'The trust limit cannot be below the current balance of '
          '${line.balance} ${asset.currency}.',
        );
      }
    }
    final tx = TrustSet(
      account: account.address,
      limitAmount: asset.amount(normalized),
      signer: XRPLSignature.signer(account.publicKeyHex),
    );
    await XRPHelper.autoFill(_provider, tx, feeType: XrplFeeType.open);
    _validateSerializable(tx, account);
    return _prepared(tx);
  }

  /// Builds an OfferCreate for an exact source amount.
  ///
  /// `tfSell` is always set: the sender sells exactly [sourceAmount] and asks
  /// for at least [minimumDestination]. Any better price is kept by the
  /// sender. If the direct book cannot fill the full amount, the remainder
  /// rests with the remaining minimum total instead of being discarded.
  Future<XrpPreparedTransaction<OfferCreate>> prepareOfferCreate({
    required XrpAccount account,
    required XrpIssuedAsset asset,
    required XrpTradeDirection direction,
    required String sourceAmount,
    required String minimumDestination,
    bool mayRest = false,
  }) async {
    late final BaseAmount takerGets;
    late final BaseAmount takerPays;
    late final BigRational sourceValue;
    late final BigRational minimumValue;
    BigInt xrpSpent = BigInt.zero;
    if (direction == XrpTradeDirection.xrpToIssued) {
      final drops = XrpAmounts.parseDrops(sourceAmount);
      final minimum = XrpAmounts.parsePositive(
        minimumDestination,
        field: 'Minimum receive',
      );
      takerGets = XRPAmount(drops);
      takerPays = asset.amount(XrpAmounts.formatIssued(minimum));
      sourceValue = BigRational(drops);
      minimumValue = minimum;
      xrpSpent = drops;
    } else {
      final source = XrpAmounts.normalizeIssued(
        sourceAmount,
        field: 'Amount to sell',
      );
      final minimumDrops = XrpAmounts.parseDrops(
        minimumDestination,
        field: 'Minimum receive',
      );
      takerGets = asset.amount(source);
      takerPays = XRPAmount(minimumDrops);
      sourceValue = BigRational.parseDecimal(source);
      minimumValue = BigRational(minimumDrops);
    }

    final lines = await trustLines(account.address);
    XrpTrustLine? line;
    for (final item in lines) {
      if (item.matches(asset)) {
        line = item;
        break;
      }
    }
    if (line == null) {
      throw XrpAssetException(
        'This account has no trust line for ${asset.displayName} '
        '(${asset.currency}).',
      );
    }
    if (line.isFrozen) {
      throw const XrpAssetException('This trust line is frozen.');
    }
    if (line.isUnauthorized) {
      throw const XrpAssetException(
        'The issuer has not authorized this trust line.',
      );
    }
    if (direction == XrpTradeDirection.issuedToXrp) {
      if (line.balanceRational < sourceValue) {
        throw XrpAssetException(
          'The trust-line balance cannot cover the amount to sell.',
        );
      }
    } else if (line.remainingLimit < minimumValue) {
      throw XrpAssetException(
        'The trust-line limit is below the minimum receive.',
      );
    }

    final info = await accountInfo(account.address);
    if (!info.exists) {
      throw const XrpAssetException('The XRP account is not funded.');
    }
    final tx = OfferCreate(
      account: account.address,
      takerGets: takerGets,
      takerPays: takerPays,
      flags: [OfferCreateFlag.tfSell.id],
      signer: XRPLSignature.signer(account.publicKeyHex),
    );
    await XRPHelper.autoFill(_provider, tx, feeType: XrplFeeType.open);
    final fee = tx.fee ?? BigInt.zero;
    if (fee <= BigInt.zero) {
      throw StateError('The XRP Ledger returned a zero transaction fee.');
    }
    final fees = await this.fees();
    final reserve =
        fees.baseReserveDrops +
        fees.ownerReserveDrops * BigInt.from(info.ownerCount) +
        (mayRest ? fees.ownerReserveDrops : BigInt.zero);
    final xrpAfter = info.balanceDrops - fee - xrpSpent;
    if (xrpAfter < reserve) {
      throw XrpAssetException(
        'The XRP balance cannot cover the transaction fee and the account '
        'reserve'
        '${mayRest ? ' plus one offer owner reserve for a resting remainder' : ''} '
        '(${XrpAmounts.formatDrops(reserve)} XRP required).',
      );
    }
    _validateSerializable(tx, account);
    return _prepared(tx);
  }

  /// Builds an OfferCancel after proving the sequence belongs to this account.
  Future<XrpPreparedTransaction<OfferCancel>> prepareOfferCancel({
    required XrpAccount account,
    required int offerSequence,
  }) async {
    if (offerSequence <= 0) {
      throw const XrpAssetException('Offer sequence must be positive.');
    }
    final offers = await openOffers(account.address);
    if (!offers.any((offer) => offer.sequence == offerSequence)) {
      throw XrpAssetException(
        'Offer $offerSequence is not open for this account.',
      );
    }
    final tx = OfferCancel(
      account: account.address,
      offerSequence: offerSequence,
      signer: XRPLSignature.signer(account.publicKeyHex),
    );
    await XRPHelper.autoFill(_provider, tx, feeType: XrplFeeType.open);
    final sequence = tx.sequence;
    if (sequence != null && offerSequence >= sequence) {
      throw XrpAssetException(
        'Offer $offerSequence is not older than the account sequence '
        '$sequence and cannot be canceled by a new transaction.',
      );
    }
    _validateSerializable(tx, account);
    return _prepared(tx);
  }

  XrpPreparedTransaction<T> _prepared<T extends SubmittableTransaction>(T tx) {
    final fee = tx.fee;
    if (fee == null || fee <= BigInt.zero) {
      throw StateError('The transaction has no valid fee.');
    }
    final sequence = tx.sequence;
    if (sequence == null) {
      throw StateError('The transaction has no account sequence.');
    }
    final lastLedger = tx.lastLedgerSequence;
    if (lastLedger == null) {
      throw StateError('The transaction has no LastLedgerSequence.');
    }
    return XrpPreparedTransaction<T>(
      transaction: tx,
      feeDrops: fee,
      sequence: sequence,
      lastLedgerSequence: lastLedger,
    );
  }

  void _validateSerializable(SubmittableTransaction tx, XrpAccount account) {
    // Serializing the signing blob here proves that XRPL's binary codec
    // accepts every field before the user reviews and signs anything.
    tx.toSigningBlobBytes(account.signingAddress);
  }

  Future<(String, SubmitResult)> signAndSubmit({
    required XrpPreparedTransaction<SubmittableTransaction> prepared,
    required XrpAccount account,
  }) async {
    final tx = prepared.transaction;
    if (tx.account != account.address) {
      throw StateError('The transaction belongs to another account.');
    }
    if (tx.fee == null ||
        tx.fee! <= BigInt.zero ||
        tx.sequence == null ||
        tx.lastLedgerSequence == null) {
      throw StateError('The transaction is missing fee or sequence.');
    }
    final blob = tx.toSigningBlobBytes(account.signingAddress);
    final signature = account.privateKey.sign(blob);
    final signatureHex = signature.signature;
    if (signatureHex == null ||
        !account.privateKey.getPublic().verifySignature(
          BytesUtils.toHexString(blob),
          signatureHex,
        )) {
      throw StateError(
        'Local signature verification failed; refusing to submit.',
      );
    }
    tx.setSignature(signature);
    final hash = tx.getHash();
    final txBlob = tx.toTransactionBlob();
    final result = await _provider.request(XRPRequestSubmit(txBlob: txBlob));
    return (hash, result);
  }

  Future<TxResult?> waitValidated(String hash) async {
    for (var attempt = 0; attempt < 20; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 3));
      try {
        final result = await _provider.request(XRPRequestTx(transaction: hash));
        if (result.validated == true) return result;
      } catch (_) {
        // A not-yet-validated transaction is not a failure.
      }
    }
    return null;
  }

  void dispose() {
    _client.close();
  }
}
