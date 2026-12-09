import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:xrpl_dart/xrpl_dart.dart';

/// Whether a direct XRP Ledger DEX trade sells XRP for an issued asset or
/// sells an issued asset for XRP. Pathfinding and AMMs are deliberately not
/// used: quotes come only from the requested direct order book.
enum XrpTradeDirection { xrpToIssued, issuedToXrp }

class XrpAssetException implements Exception {
  const XrpAssetException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Immutable decimal helpers shared by trust lines, offers and quotes.
///
/// XRPL serializes issued-currency values as decimal strings with limited
/// precision. The wallet never uses binary floating point for these values.
class XrpAmounts {
  XrpAmounts._();

  static final RegExp _plainDecimal = RegExp(
    r'^(0|[1-9][0-9]*)(\.[0-9]{1,18})?$',
  );
  static final RegExp _drops = RegExp(r'^[1-9][0-9]*$');
  static final BigInt maxDrops = BigInt.parse('100000000000000000');

  static BigRational parsePositive(String input, {String field = 'Amount'}) {
    final value = parseNonNegative(input, field: field);
    if (value <= BigRational.zero) {
      throw XrpAssetException('$field must be above zero.');
    }
    return value;
  }

  static BigRational parseNonNegative(String input, {String field = 'Amount'}) {
    final text = input.trim();
    if (!_plainDecimal.hasMatch(text)) {
      throw XrpAssetException(
        '$field must be a plain decimal number (no exponent or sign).',
      );
    }
    final value = BigRational.parseDecimal(text);
    if (value.isNegative) {
      throw XrpAssetException('$field cannot be negative.');
    }
    if (value.precision > 16) {
      throw XrpAssetException(
        '$field has too many digits. XRPL issued amounts support at most '
        '15 significant digits.',
      );
    }
    return value;
  }

  /// Validates and canonicalizes a user-entered issued-currency value.
  /// Values are rejected rather than silently rounded.
  static String normalizeIssued(String input, {String field = 'Amount'}) {
    final value = parseNonNegative(input, field: field);
    final normalized = formatIssued(value);
    if (BigRational.parseDecimal(normalized) != value) {
      throw XrpAssetException(
        '$field has too many significant digits. Use at most 15.',
      );
    }
    return normalized;
  }

  static BigInt parseDrops(String input, {String field = 'XRP amount'}) {
    final text = input.trim();
    if (!_drops.hasMatch(text)) {
      throw XrpAssetException(
        '$field must be a whole number of drops (1 XRP = 1,000,000 drops).',
      );
    }
    final value = BigInt.parse(text);
    if (value > maxDrops) {
      throw XrpAssetException('$field exceeds the maximum XRP supply.');
    }
    return value;
  }

  /// Formats a rational as decimal, truncating (rounding toward zero) at
  /// [significantDigits]. This is used for minimum-receive values so a quote
  /// can never promise more than the order book supports.
  static String formatIssued(BigRational value, {int significantDigits = 15}) {
    if (value.isZero) return '0';
    if (significantDigits < 1) {
      throw const XrpAssetException('Significant digits must be positive.');
    }
    final negative = value.isNegative;
    final abs = value.abs();
    final scale = abs.scale;
    var integer = (abs * BigRational(_pow10(scale))).toBigInt();
    var places = scale;
    final ten = BigInt.from(10);
    while (places > 0 && integer.remainder(ten) == BigInt.zero) {
      integer ~/= ten;
      places--;
    }
    final digitCount = integer.toString().length;
    if (digitCount > significantDigits) {
      final drop = digitCount - significantDigits;
      integer ~/= _pow10(drop);
      places -= drop;
    }
    if (places < 0) {
      integer *= _pow10(-places);
      places = 0;
    }
    var text = integer.toString();
    if (places > 0) {
      if (text.length <= places) {
        text = '0.${'0' * (places - text.length)}$text';
      } else {
        final split = text.length - places;
        text = '${text.substring(0, split)}.${text.substring(split)}';
      }
      text = text.replaceFirst(RegExp(r'0+$'), '');
      text = text.replaceFirst(RegExp(r'\.$'), '');
    }
    final formatted = negative ? '-$text' : text;
    if (BigRational.parseDecimal(formatted).precision > 16) {
      throw const XrpAssetException(
        'The amount is too small for the XRPL transaction codec. Use a '
        'larger amount or a coarser precision.',
      );
    }
    return formatted;
  }

  static String formatRate(BigRational value, {int significantDigits = 8}) =>
      formatIssued(value, significantDigits: significantDigits);

  static String formatPercent(BigRational fraction) {
    final percent = fraction * BigRational(BigInt.from(100));
    return '${formatIssued(percent, significantDigits: 6)}%';
  }

  static String? tryFormatIssued(
    BigRational value, {
    int significantDigits = 15,
  }) {
    try {
      return formatIssued(value, significantDigits: significantDigits);
    } catch (_) {
      return null;
    }
  }

  /// Display-only formatter. It never throws on a value that the transaction
  /// codec cannot serialize; the review/prepare path still fails closed.
  static String displayIssued(
    BigRational value, {
    int significantDigits = 15,
  }) =>
      tryFormatIssued(value, significantDigits: significantDigits) ??
      value.toDecimal(digits: 8);

  static String displayRate(BigRational value) =>
      tryFormatIssued(value, significantDigits: 8) ??
      value.toDecimal(digits: 8);

  static String displayPercent(BigRational fraction) {
    try {
      return formatPercent(fraction);
    } catch (_) {
      return '—';
    }
  }

  static String formatDrops(BigInt drops) {
    final negative = drops.isNegative;
    final value = negative ? -drops : drops;
    final whole = value ~/ BigInt.from(1000000);
    final fraction = value.remainder(BigInt.from(1000000));
    final text = fraction == BigInt.zero
        ? '$whole'
        : '$whole.${fraction.toString().padLeft(6, '0').replaceFirst(RegExp(r'0+$'), '')}';
    return negative ? '-$text' : text;
  }

  static String formatBaseAmount(BaseAmount amount) {
    if (amount.type == AmountType.native) {
      return '${formatDrops(amount.value as BigInt)} XRP';
    }
    final issued = amount as IssuedCurrencyAmount;
    return '${issued.value} ${issued.currency}';
  }

  static BigInt _pow10(int exponent) => BigInt.from(10).pow(exponent);
}

/// One explicitly configured issued asset. There is intentionally no default
/// issuer in the wallet: every issuer below comes from user input or from a
/// trust line already present on the selected account.
class XrpIssuedAsset {
  const XrpIssuedAsset({
    required this.issuer,
    required this.currency,
    required this.limit,
    this.label,
  });

  final String issuer;
  final String currency;

  /// The desired trust-line limit, stored as a canonical decimal string.
  final String limit;
  final String? label;

  String get key => '$currency|$issuer';

  String get displayName {
    final text = label?.trim() ?? '';
    return text.isEmpty ? currency : text;
  }

  IssuedCurrency get currencySpec =>
      IssuedCurrency(currency: currency, issuer: issuer);

  IssuedCurrencyAmount amount(String value) =>
      IssuedCurrencyAmount(currency: currency, issuer: issuer, value: value);

  Map<String, dynamic> toJson() => {
    'issuer': issuer,
    'currency': currency,
    'limit': limit,
    if (label != null && label!.trim().isNotEmpty) 'label': label!.trim(),
  };

  factory XrpIssuedAsset.fromJson(Map<String, dynamic> json) =>
      XrpIssuedAsset.parse(
        issuer: '${json['issuer'] ?? ''}',
        currency: '${json['currency'] ?? ''}',
        limit: '${json['limit'] ?? ''}',
        label: json['label']?.toString(),
      );

  static XrpIssuedAsset? tryFromJson(Map<String, dynamic> json) {
    try {
      return XrpIssuedAsset.fromJson(json);
    } catch (_) {
      return null;
    }
  }

  static XrpIssuedAsset parse({
    required String issuer,
    required String currency,
    required String limit,
    String? label,
  }) {
    final cleanLabel = label?.trim();
    return XrpIssuedAsset(
      issuer: normalizeIssuer(issuer),
      currency: normalizeCurrency(currency),
      limit: XrpAmounts.normalizeIssued(limit, field: 'Trust limit'),
      label: cleanLabel == null || cleanLabel.isEmpty ? null : cleanLabel,
    );
  }

  static String normalizeIssuer(String input) {
    final text = input.trim();
    if (text.isEmpty) {
      throw const XrpAssetException('Enter the issuer classic address.');
    }
    try {
      final address = XRPClassicAddress(text);
      return address.address;
    } catch (_) {
      throw const XrpAssetException(
        'The issuer must be a classic XRP Ledger address (r...).',
      );
    }
  }

  static String normalizeCurrency(String input) {
    final text = input.trim();
    if (RegExp(r'^[A-Z]{3}$').hasMatch(text)) {
      if (text == 'XRP') {
        throw const XrpAssetException(
          'XRP is the native asset and cannot be an issued currency.',
        );
      }
      return text;
    }
    if (RegExp(r'^[0-9a-fA-F]{40}$').hasMatch(text)) {
      final normalized = text.toUpperCase();
      if (normalized == '0' * 40) {
        throw const XrpAssetException(
          'The all-zero currency code is the native XRP encoding.',
        );
      }
      if (normalized.startsWith('00')) {
        throw const XrpAssetException(
          'A 40-hex currency code must not start with 00; that form is '
          'reserved for standard 3-character codes.',
        );
      }
      return normalized;
    }
    throw const XrpAssetException(
      'Currency must be a 3-letter uppercase ISO code (e.g. USD) or a '
      '40-character hexadecimal code.',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is XrpIssuedAsset &&
      other.issuer == issuer &&
      other.currency == currency;

  @override
  int get hashCode => Object.hash(issuer, currency);
}

/// A trust line read from `account_lines`. [issuer] is the peer account.
class XrpTrustLine {
  const XrpTrustLine({
    required this.issuer,
    required this.currency,
    required this.balance,
    required this.limit,
    this.limitPeer = '0',
    this.noRipple,
    this.noRipplePeer,
    this.authorized,
    this.peerAuthorized,
    this.freeze,
    this.freezePeer,
  });

  final String issuer;
  final String currency;
  final String balance;
  final String limit;
  final String limitPeer;
  final bool? noRipple;
  final bool? noRipplePeer;
  final bool? authorized;
  final bool? peerAuthorized;
  final bool? freeze;
  final bool? freezePeer;

  factory XrpTrustLine.fromLine(AccountLinesTrustline line) => XrpTrustLine(
    issuer: line.account,
    currency: line.currency,
    balance: line.balance,
    limit: line.limit,
    limitPeer: line.limitPeer,
    noRipple: line.noRipple,
    noRipplePeer: line.noRipplePeer,
    authorized: line.authorized,
    peerAuthorized: line.peerAuthorized,
    freeze: line.freeze,
    freezePeer: line.freezePeer,
  );

  BigRational get balanceRational => BigRational.parseDecimal(balance);
  BigRational get limitRational => BigRational.parseDecimal(limit);
  BigRational get remainingLimit => limitRational - balanceRational;

  bool get isFrozen => freeze == true || freezePeer == true;
  bool get isUnauthorized => authorized == false;

  bool matches(XrpIssuedAsset asset) =>
      issuer == asset.issuer && currency == asset.currency;

  bool get isActive =>
      limitRational > BigRational.zero || balanceRational != BigRational.zero;
}

/// One order-book offer returned by `book_offers`.
///
/// In a `book_offers` response, [takerGets] is what the taker would receive
/// (the destination asset) and [takerPays] is what the taker would pay (the
/// source asset). This is the maker's perspective, as documented by the
/// XRP Ledger `book_offers` method.
class XrpBookOffer {
  const XrpBookOffer({
    required this.account,
    required this.sequence,
    required this.takerGets,
    required this.takerPays,
    this.takerGetsFunded,
    this.takerPaysFunded,
    this.quality,
  });

  final String account;
  final int sequence;
  final BaseAmount takerGets;
  final BaseAmount takerPays;
  final BaseAmount? takerGetsFunded;
  final BaseAmount? takerPaysFunded;
  final String? quality;

  BaseAmount get fundedGets =>
      takerGetsFunded != null && takerPaysFunded != null
      ? takerGetsFunded!
      : takerGets;

  BaseAmount get fundedPays =>
      takerGetsFunded != null && takerPaysFunded != null
      ? takerPaysFunded!
      : takerPays;
}

class XrpBookQuote {
  const XrpBookQuote({
    required this.direction,
    required this.asset,
    required this.sourceAmount,
    required this.sourceFilled,
    required this.sourceAvailable,
    required this.destinationQuoted,
    required this.minimumDestination,
    required this.bestRate,
    required this.effectiveRate,
    required this.marginalRate,
    required this.priceImpact,
    required this.slippageTolerance,
    required this.offersUsed,
    this.ledgerIndex,
  });

  final XrpTradeDirection direction;
  final XrpIssuedAsset asset;
  final BigRational sourceAmount;
  final BigRational sourceFilled;
  final BigRational sourceAvailable;
  final BigRational destinationQuoted;
  final BigRational minimumDestination;
  final BigRational bestRate;
  final BigRational effectiveRate;
  final BigRational marginalRate;
  final BigRational priceImpact;
  final BigRational slippageTolerance;
  final int offersUsed;
  final int? ledgerIndex;

  bool get fullyFillable => sourceAvailable >= sourceAmount;
  bool get mayRest => !fullyFillable;

  /// The minimum receive expressed per whole source unit (XRP for a sell,
  /// issued units for a buy). [minimumDestination] and [sourceAmount] are in
  /// ledger units, so XRP drops are scaled here for display and comparison.
  BigRational get minimumRate {
    final xrpUnit = BigRational(BigInt.from(1000000));
    return direction == XrpTradeDirection.xrpToIssued
        ? minimumDestination / (sourceAmount / xrpUnit)
        : (minimumDestination / xrpUnit) / sourceAmount;
  }

  XrpBookQuote copyWithLedgerIndex(int? value) => XrpBookQuote(
    direction: direction,
    asset: asset,
    sourceAmount: sourceAmount,
    sourceFilled: sourceFilled,
    sourceAvailable: sourceAvailable,
    destinationQuoted: destinationQuoted,
    minimumDestination: minimumDestination,
    bestRate: bestRate,
    effectiveRate: effectiveRate,
    marginalRate: marginalRate,
    priceImpact: priceImpact,
    slippageTolerance: slippageTolerance,
    offersUsed: offersUsed,
    ledgerIndex: value,
  );
}

class XrpDex {
  XrpDex._();

  /// Walks the direct order book for an exact source size.
  ///
  /// A `book_offers` response is oriented from the maker's side:
  /// `TakerGets` is the destination available and `TakerPays` is the source
  /// cost. The quote therefore consumes `TakerPays` and credits `TakerGets`.
  static XrpBookQuote quote({
    required XrpTradeDirection direction,
    required XrpIssuedAsset asset,
    required BigRational sourceAmount,
    required List<XrpBookOffer> offers,
    required BigRational slippageTolerance,
  }) {
    if (sourceAmount <= BigRational.zero) {
      throw const XrpAssetException('Amount must be above zero.');
    }
    if (slippageTolerance.isNegative || slippageTolerance >= BigRational.one) {
      throw const XrpAssetException(
        'Slippage tolerance must be at least 0% and below 100%.',
      );
    }
    var remaining = sourceAmount;
    var available = BigRational.zero;
    var filled = BigRational.zero;
    var output = BigRational.zero;
    BigRational? bestRate;
    BigRational? marginalRate;
    var used = 0;
    final zero = BigRational.zero;
    final xrpUnit = BigRational.from(1000000);
    final sourceFactor = direction == XrpTradeDirection.xrpToIssued
        ? xrpUnit
        : BigRational.one;
    final destinationFactor = direction == XrpTradeDirection.issuedToXrp
        ? xrpUnit
        : BigRational.one;
    for (final offer in offers) {
      final gets = offer.fundedGets.rational;
      final pays = offer.fundedPays.rational;
      if (gets <= zero || pays <= zero) continue;
      final rate = (gets / destinationFactor) / (pays / sourceFactor);
      bestRate ??= rate;
      available += pays;
      used++;
      if (remaining <= zero) continue;
      final take = remaining < pays ? remaining : pays;
      if (take <= zero) continue;
      output += take * gets / pays;
      filled += take;
      remaining -= take;
      marginalRate = rate;
    }
    if (bestRate == null || marginalRate == null || used == 0) {
      throw const XrpAssetException(
        'No funded offers are available in this direct order book.',
      );
    }
    final effectiveRate = filled > zero
        ? (output / destinationFactor) / (filled / sourceFactor)
        : zero;
    var impact = (bestRate - effectiveRate) / bestRate;
    if (impact.isNegative) impact = zero;
    final limitRate = remaining > zero ? marginalRate : effectiveRate;
    final minimum =
        (sourceAmount / sourceFactor) *
        limitRate *
        (BigRational.one - slippageTolerance) *
        destinationFactor;
    if (minimum <= zero) {
      throw const XrpAssetException(
        'The quoted minimum receive is zero; increase the amount or loosen '
        'slippage.',
      );
    }
    if (direction == XrpTradeDirection.xrpToIssued) {
      // Fail here, not later in a widget build, if the codec cannot represent
      // the quoted issued amount.
      XrpAmounts.formatIssued(output);
      XrpAmounts.formatIssued(minimum);
    } else if (output.toBigInt() <= BigInt.zero ||
        minimum.toBigInt() <= BigInt.zero) {
      throw const XrpAssetException(
        'The quoted XRP receive rounds down to zero drops.',
      );
    }
    return XrpBookQuote(
      direction: direction,
      asset: asset,
      sourceAmount: sourceAmount,
      sourceFilled: filled,
      sourceAvailable: available,
      destinationQuoted: output,
      minimumDestination: minimum,
      bestRate: bestRate,
      effectiveRate: effectiveRate,
      marginalRate: marginalRate,
      priceImpact: impact,
      slippageTolerance: slippageTolerance,
      offersUsed: used,
    );
  }

  /// Builds the exact transaction amounts for an [XrpDex.quote].
  ///
  /// The trade always sets `tfSell`, so [takerGets] is the exact amount sold.
  /// [takerPays] is the minimum receive after slippage; any better execution
  /// is kept by the sender. If the book cannot fill the whole amount, the
  /// remainder rests with the remaining minimum total instead of being silently dropped.
  static (BaseAmount takerGets, BaseAmount takerPays) transactionAmounts(
    XrpBookQuote quote,
  ) {
    final asset = quote.asset;
    if (quote.direction == XrpTradeDirection.xrpToIssued) {
      final drops = quote.sourceAmount.toBigInt();
      if (drops <= BigInt.zero) {
        throw const XrpAssetException('XRP amount must be above zero.');
      }
      final minimum = XrpAmounts.formatIssued(quote.minimumDestination);
      return (XRPAmount(drops), asset.amount(minimum));
    }
    final source = XrpAmounts.formatIssued(quote.sourceAmount);
    final minimumDrops = quote.minimumDestination.toBigInt();
    if (minimumDrops <= BigInt.zero) {
      throw const XrpAssetException(
        'The minimum XRP receive rounds down to zero drops.',
      );
    }
    return (asset.amount(source), XRPAmount(minimumDrops));
  }
}

class XrpSwapGuardResult {
  const XrpSwapGuardResult({
    required this.failure,
    required this.warnings,
    required this.reserveDrops,
    required this.xrpAfterDrops,
    required this.mayRest,
    required this.restReserveDrops,
  });

  final String? failure;
  final List<String> warnings;
  final BigInt reserveDrops;
  final BigInt xrpAfterDrops;
  final bool mayRest;
  final BigInt restReserveDrops;

  bool get ok => failure == null;
}

class XrpSwapGuard {
  XrpSwapGuard._();

  static XrpSwapGuardResult check({
    required XrpBookQuote quote,
    required XrpTrustLine? trustLine,
    required BigInt xrpBalanceDrops,
    required int ownerCount,
    required BigInt baseReserveDrops,
    required BigInt ownerReserveDrops,
    required BigInt feeDrops,
  }) {
    final warnings = <String>[];
    final reserve =
        baseReserveDrops + ownerReserveDrops * BigInt.from(ownerCount);
    var xrpAfter = xrpBalanceDrops - feeDrops;
    if (quote.direction == XrpTradeDirection.xrpToIssued) {
      xrpAfter -= quote.sourceAmount.toBigInt();
    }
    final mayRest = quote.mayRest;
    final restReserve = mayRest ? ownerReserveDrops : BigInt.zero;
    if (xrpAfter < reserve) {
      return XrpSwapGuardResult(
        failure:
            'The XRP balance cannot cover the network fee and the account '
            'reserve (${XrpAmounts.formatDrops(reserve)} XRP reserve).',
        warnings: warnings,
        reserveDrops: reserve,
        xrpAfterDrops: xrpAfter,
        mayRest: mayRest,
        restReserveDrops: restReserve,
      );
    }
    if (mayRest && xrpAfter - ownerReserveDrops < reserve) {
      return XrpSwapGuardResult(
        failure:
            'The remainder may rest as an offer, which needs one extra owner '
            'reserve (${XrpAmounts.formatDrops(ownerReserveDrops)} XRP). The '
            'balance cannot cover it.',
        warnings: warnings,
        reserveDrops: reserve,
        xrpAfterDrops: xrpAfter,
        mayRest: mayRest,
        restReserveDrops: restReserve,
      );
    }
    if (trustLine == null) {
      return XrpSwapGuardResult(
        failure:
            'This account has no trust line for ${quote.asset.displayName} '
            '(${quote.asset.currency}). Add one before trading.',
        warnings: warnings,
        reserveDrops: reserve,
        xrpAfterDrops: xrpAfter,
        mayRest: mayRest,
        restReserveDrops: restReserve,
      );
    }
    if (trustLine.isFrozen) {
      return XrpSwapGuardResult(
        failure: 'This trust line is frozen and cannot be traded.',
        warnings: warnings,
        reserveDrops: reserve,
        xrpAfterDrops: xrpAfter,
        mayRest: mayRest,
        restReserveDrops: restReserve,
      );
    }
    if (trustLine.isUnauthorized) {
      return XrpSwapGuardResult(
        failure:
            'The issuer has not authorized this trust line. Ask the issuer to '
            'authorize it before trading.',
        warnings: warnings,
        reserveDrops: reserve,
        xrpAfterDrops: xrpAfter,
        mayRest: mayRest,
        restReserveDrops: restReserve,
      );
    }
    if (quote.direction == XrpTradeDirection.issuedToXrp) {
      if (trustLine.balanceRational < quote.sourceAmount) {
        return XrpSwapGuardResult(
          failure:
              'The trust-line balance (${trustLine.balance} '
              '${quote.asset.currency}) cannot cover the amount to sell.',
          warnings: warnings,
          reserveDrops: reserve,
          xrpAfterDrops: xrpAfter,
          mayRest: mayRest,
          restReserveDrops: restReserve,
        );
      }
    } else {
      if (trustLine.remainingLimit < quote.minimumDestination) {
        return XrpSwapGuardResult(
          failure:
              'The trust-line limit leaves only '
              '${XrpAmounts.displayIssued(trustLine.remainingLimit)} '
              '${quote.asset.currency} of room, below the minimum receive.',
          warnings: warnings,
          reserveDrops: reserve,
          xrpAfterDrops: xrpAfter,
          mayRest: mayRest,
          restReserveDrops: restReserve,
        );
      }
      if (trustLine.remainingLimit < quote.destinationQuoted) {
        warnings.add(
          'The trust-line limit may cap the immediate fill below the quoted '
          'amount. Raise the limit if you want the full quoted receive.',
        );
      }
    }
    if (mayRest) {
      warnings.add(
        'The current book fills only '
        '${_sourceText(quote, quote.sourceFilled)} of '
        '${_sourceText(quote, quote.sourceAmount)}. The unfilled '
        'remainder will rest with the remaining minimum total.',
      );
    } else {
      warnings.add(
        'If the book changes before validation, the offer may partially fill '
        'and any remainder may rest with the remaining minimum total.',
      );
    }
    return XrpSwapGuardResult(
      failure: null,
      warnings: warnings,
      reserveDrops: reserve,
      xrpAfterDrops: xrpAfter,
      mayRest: mayRest,
      restReserveDrops: restReserve,
    );
  }

  static String _sourceText(XrpBookQuote quote, BigRational value) =>
      quote.direction == XrpTradeDirection.xrpToIssued
      ? '${XrpAmounts.formatDrops(value.toBigInt())} XRP'
      : '${XrpAmounts.displayIssued(value)} ${quote.asset.currency}';
}
