import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web3dart/web3dart.dart' show bytesToHex, hexToBytes;

import 'chains.dart';
import 'dex_venues.dart';
import 'models.dart';
import 'rpc_service.dart';
import 'wallet_core.dart';

/// A reviewed DEX quote. The minimum received is fixed before the user signs;
/// a later pool move can make the swap revert, never silently pay less.
class SwapQuote {
  const SwapQuote({
    required this.venue,
    required this.tokenIn,
    required this.tokenOut,
    required this.amountIn,
    required this.amountOut,
    required this.amountOutMin,
    required this.path,
    required this.routeLabel,
    required this.priceImpactBps,
    required this.slippageBps,
    required this.fetchedAt,
    this.exactOutput = false,
    BigInt? amountInMax,
  }) : amountInMax = amountInMax ?? amountIn;

  final DexVenue venue;
  final TokenInfo tokenIn;
  final TokenInfo tokenOut;
  final BigInt amountIn;
  final BigInt amountOut;
  final BigInt amountOutMin;

  /// For an exact-output quote this is the maximum input the router may take.
  /// For exact-input it equals [amountIn].
  final BigInt amountInMax;

  /// True when the user entered the receive amount and the input is quoted.
  final bool exactOutput;
  final List<String> path;
  final String routeLabel;
  final int priceImpactBps;
  final int slippageBps;
  final DateTime fetchedAt;

  bool get isNativeIn => tokenIn.native;
  bool get isNativeOut => tokenOut.native;

  /// V2 charges 0.25% per hop. This is already reflected in [amountOut] and
  /// is shown separately so the user can distinguish it from price impact.
  int get poolFeeBps => 25 * (path.length - 1);

  bool get stale =>
      DateTime.now().difference(fetchedAt) > const Duration(seconds: 20);

  bool get highImpact => priceImpactBps >= 500; // 5.00%
  bool get extremeImpact => priceImpactBps >= 1500; // 15.00%
}

/// One venue's live result in the exchange comparison sheet.
class SwapVenueQuote {
  const SwapVenueQuote({required this.venue, this.quote, this.error});

  final DexVenue venue;
  final SwapQuote? quote;
  final String? error;

  bool get available => quote != null;
}

/// Pure V2 ABI encoding/decoding and the on-chain quote path.
///
/// The wallet only builds calls for the reviewed routers in [DexVenues]. It
/// never asks a remote aggregator API for calldata; the node sees an ordinary
/// eth_call and the exact router interaction, nothing about the other accounts
/// on this device.
class SwapQuoter {
  SwapQuoter._();

  /// A reviewed V2 route may not consume more than half the trade's value to
  /// price impact. Thin pools (for example a dust XAUT/WETH pair) otherwise
  /// return a mathematically valid but economically absurd quote.
  static const int maxSafePriceImpactBps = 5000;

  static bool priceImpactIsSafe(int bps) =>
      bps >= 0 && bps <= maxSafePriceImpactBps;

  static const String _getAmountsOut = 'd06ca61f';
  static const String _getAmountsIn = '1f00ca74';
  static const String _allowance = 'dd62ed3e';
  static const String _approve = '095ea7b3';
  static const String _swapTokensForTokens = '38ed1739';
  static const String _swapEthForTokens = '7ff36ab5';
  static const String _swapTokensForEth = '18cbafe5';
  static const String _swapTokensForExactTokens = '8803dbee';
  static const String _swapEthForExactTokens = 'fb3bdb41';
  static const String _swapTokensForExactEth = '4a25d94a';

  static TokenInfo nativeToken(ChainSpec chain) => TokenInfo(
    symbol: chain.nativeSymbol,
    name: chain.nativeName,
    address: '',
    decimals: 18,
    network: chain.key,
    native: true,
  );

  static String _word(BigInt value) {
    if (value.isNegative) throw ArgumentError('ABI uint cannot be negative.');
    return value.toRadixString(16).padLeft(64, '0');
  }

  static String _addressWord(String address) {
    final clean = address.trim().toLowerCase();
    if (!RegExp(r'^0x[0-9a-f]{40}$').hasMatch(clean)) {
      throw ArgumentError('Invalid address: $address');
    }
    return clean.substring(2).padLeft(64, '0');
  }

  static Uint8List _data(String hex) =>
      Uint8List.fromList(hexToBytes(hex.replaceFirst('0x', '')));

  static String getAmountsOutData(BigInt amountIn, List<String> path) {
    if (amountIn <= BigInt.zero) {
      throw ArgumentError('Quote amount must be above zero.');
    }
    if (path.length < 2) {
      throw ArgumentError('A swap path needs at least two tokens.');
    }
    final out = StringBuffer('0x$_getAmountsOut');
    out
      ..write(_word(amountIn))
      ..write(_word(BigInt.from(0x40)))
      ..write(_word(BigInt.from(path.length)));
    for (final address in path) {
      out.write(_addressWord(address));
    }
    return out.toString();
  }

  static String getAmountsInData(BigInt amountOut, List<String> path) {
    if (amountOut <= BigInt.zero) {
      throw ArgumentError('Quote amount must be above zero.');
    }
    if (path.length < 2) {
      throw ArgumentError('A swap path needs at least two tokens.');
    }
    final out = StringBuffer('0x$_getAmountsIn');
    out
      ..write(_word(amountOut))
      ..write(_word(BigInt.from(0x40)))
      ..write(_word(BigInt.from(path.length)));
    for (final address in path) {
      out.write(_addressWord(address));
    }
    return out.toString();
  }

  static String allowanceData(String owner, String spender) =>
      '0x$_allowance${_addressWord(owner)}${_addressWord(spender)}';

  static Uint8List approveData(String spender, BigInt amount) =>
      _data('0x$_approve${_addressWord(spender)}${_word(amount)}');

  static Uint8List swapExactTokensForTokensData({
    required BigInt amountIn,
    required BigInt amountOutMin,
    required List<String> path,
    required String recipient,
    required int deadline,
  }) {
    _requirePath(path);
    final out = StringBuffer('0x$_swapTokensForTokens');
    out
      ..write(_word(amountIn))
      ..write(_word(amountOutMin))
      ..write(_word(BigInt.from(0xa0)))
      ..write(_addressWord(recipient))
      ..write(_word(BigInt.from(deadline)))
      ..write(_word(BigInt.from(path.length)));
    for (final address in path) {
      out.write(_addressWord(address));
    }
    return _data(out.toString());
  }

  static Uint8List swapExactEthForTokensData({
    required BigInt amountOutMin,
    required List<String> path,
    required String recipient,
    required int deadline,
  }) {
    _requirePath(path);
    final out = StringBuffer('0x$_swapEthForTokens');
    out
      ..write(_word(amountOutMin))
      ..write(_word(BigInt.from(0x80)))
      ..write(_addressWord(recipient))
      ..write(_word(BigInt.from(deadline)))
      ..write(_word(BigInt.from(path.length)));
    for (final address in path) {
      out.write(_addressWord(address));
    }
    return _data(out.toString());
  }

  static Uint8List swapExactTokensForEthData({
    required BigInt amountIn,
    required BigInt amountOutMin,
    required List<String> path,
    required String recipient,
    required int deadline,
  }) {
    _requirePath(path);
    final out = StringBuffer('0x$_swapTokensForEth');
    out
      ..write(_word(amountIn))
      ..write(_word(amountOutMin))
      ..write(_word(BigInt.from(0xa0)))
      ..write(_addressWord(recipient))
      ..write(_word(BigInt.from(deadline)))
      ..write(_word(BigInt.from(path.length)));
    for (final address in path) {
      out.write(_addressWord(address));
    }
    return _data(out.toString());
  }

  static Uint8List swapTokensForExactTokensData({
    required BigInt amountOut,
    required BigInt amountInMax,
    required List<String> path,
    required String recipient,
    required int deadline,
  }) {
    _requirePath(path);
    final out = StringBuffer('0x$_swapTokensForExactTokens');
    out
      ..write(_word(amountOut))
      ..write(_word(amountInMax))
      ..write(_word(BigInt.from(0xa0)))
      ..write(_addressWord(recipient))
      ..write(_word(BigInt.from(deadline)))
      ..write(_word(BigInt.from(path.length)));
    for (final address in path) {
      out.write(_addressWord(address));
    }
    return _data(out.toString());
  }

  static Uint8List swapEthForExactTokensData({
    required BigInt amountOut,
    required List<String> path,
    required String recipient,
    required int deadline,
  }) {
    _requirePath(path);
    final out = StringBuffer('0x$_swapEthForExactTokens');
    out
      ..write(_word(amountOut))
      ..write(_word(BigInt.from(0x80)))
      ..write(_addressWord(recipient))
      ..write(_word(BigInt.from(deadline)))
      ..write(_word(BigInt.from(path.length)));
    for (final address in path) {
      out.write(_addressWord(address));
    }
    return _data(out.toString());
  }

  static Uint8List swapTokensForExactEthData({
    required BigInt amountOut,
    required BigInt amountInMax,
    required List<String> path,
    required String recipient,
    required int deadline,
  }) {
    _requirePath(path);
    final out = StringBuffer('0x$_swapTokensForExactEth');
    out
      ..write(_word(amountOut))
      ..write(_word(amountInMax))
      ..write(_word(BigInt.from(0xa0)))
      ..write(_addressWord(recipient))
      ..write(_word(BigInt.from(deadline)))
      ..write(_word(BigInt.from(path.length)));
    for (final address in path) {
      out.write(_addressWord(address));
    }
    return _data(out.toString());
  }

  /// Builds the exact router call for a reviewed quote.
  static Uint8List swapData({
    required SwapQuote quote,
    required String recipient,
    required int deadline,
  }) {
    if (quote.amountIn <= BigInt.zero || quote.amountOutMin <= BigInt.zero) {
      throw StateError('Refusing a swap with a zero amount or minimum.');
    }
    if (quote.exactOutput && quote.amountInMax <= BigInt.zero) {
      throw StateError('Refusing an exact-output swap with a zero maximum.');
    }
    if (quote.exactOutput) {
      if (quote.isNativeIn) {
        if (quote.path.first.toLowerCase() !=
            quote.venue.wrappedNative.toLowerCase()) {
          throw StateError('Native swap path must start at the wrapped token.');
        }
        return swapEthForExactTokensData(
          amountOut: quote.amountOut,
          path: quote.path,
          recipient: recipient,
          deadline: deadline,
        );
      }
      if (quote.isNativeOut) {
        if (quote.path.last.toLowerCase() !=
            quote.venue.wrappedNative.toLowerCase()) {
          throw StateError('Native swap path must end at the wrapped token.');
        }
        return swapTokensForExactEthData(
          amountOut: quote.amountOut,
          amountInMax: quote.amountInMax,
          path: quote.path,
          recipient: recipient,
          deadline: deadline,
        );
      }
      return swapTokensForExactTokensData(
        amountOut: quote.amountOut,
        amountInMax: quote.amountInMax,
        path: quote.path,
        recipient: recipient,
        deadline: deadline,
      );
    }
    if (quote.isNativeIn) {
      if (quote.path.first.toLowerCase() !=
          quote.venue.wrappedNative.toLowerCase()) {
        throw StateError('Native swap path must start at the wrapped token.');
      }
      return swapExactEthForTokensData(
        amountOutMin: quote.amountOutMin,
        path: quote.path,
        recipient: recipient,
        deadline: deadline,
      );
    }
    if (quote.isNativeOut) {
      if (quote.path.last.toLowerCase() !=
          quote.venue.wrappedNative.toLowerCase()) {
        throw StateError('Native swap path must end at the wrapped token.');
      }
      return swapExactTokensForEthData(
        amountIn: quote.amountIn,
        amountOutMin: quote.amountOutMin,
        path: quote.path,
        recipient: recipient,
        deadline: deadline,
      );
    }
    return swapExactTokensForTokensData(
      amountIn: quote.amountIn,
      amountOutMin: quote.amountOutMin,
      path: quote.path,
      recipient: recipient,
      deadline: deadline,
    );
  }

  static void _requirePath(List<String> path) {
    if (path.length < 2) {
      throw ArgumentError('A swap path needs at least two tokens.');
    }
    for (final address in path) {
      _addressWord(address);
    }
  }

  static BigInt decodeUint256(String hex) {
    final clean = _cleanHex(hex);
    if (clean.length < 64) {
      throw StateError('The node returned a short uint256.');
    }
    return BigInt.parse(clean.substring(0, 64), radix: 16);
  }

  static List<BigInt> decodeUint256Array(String hex) {
    final clean = _cleanHex(hex);
    if (clean.length < 64) {
      throw StateError('The node returned a short array result.');
    }
    final offsetBytes = int.parse(clean.substring(0, 64), radix: 16);
    final offset = offsetBytes * 2;
    if (offset < 0 || offset + 64 > clean.length) {
      throw StateError('The node returned a malformed array offset.');
    }
    final length = int.parse(clean.substring(offset, offset + 64), radix: 16);
    if (length < 0 || length > 16) {
      throw StateError('The node returned an unreasonable swap path.');
    }
    final start = offset + 64;
    if (start + length * 64 > clean.length) {
      throw StateError('The node returned a truncated array.');
    }
    return [
      for (var i = 0; i < length; i++)
        BigInt.parse(
          clean.substring(start + i * 64, start + (i + 1) * 64),
          radix: 16,
        ),
    ];
  }

  static String _cleanHex(String hex) {
    final clean = hex.trim().toLowerCase();
    if (!clean.startsWith('0x') ||
        clean.length <= 2 ||
        clean.length.isOdd ||
        !RegExp(r'^0x[0-9a-f]+$').hasMatch(clean)) {
      throw StateError('The node returned invalid hex data.');
    }
    return clean.substring(2);
  }

  static Future<BigInt> getAmountsOut({
    required RpcService rpc,
    required DexVenue venue,
    required BigInt amountIn,
    required List<String> path,
  }) async {
    final result = await rpc.callRaw(
      to: venue.router,
      data: getAmountsOutData(amountIn, path),
    );
    final amounts = decodeUint256Array(result);
    if (amounts.length != path.length) {
      throw StateError('The router returned an unexpected path length.');
    }
    return amounts.last;
  }

  static Future<BigInt> getAmountsIn({
    required RpcService rpc,
    required DexVenue venue,
    required BigInt amountOut,
    required List<String> path,
  }) async {
    final result = await rpc.callRaw(
      to: venue.router,
      data: getAmountsInData(amountOut, path),
    );
    final amounts = decodeUint256Array(result);
    if (amounts.length != path.length) {
      throw StateError('The router returned an unexpected path length.');
    }
    return amounts.first;
  }

  static Future<BigInt> allowance({
    required RpcService rpc,
    required String token,
    required String owner,
    required String spender,
  }) async {
    final result = await rpc.callRaw(
      to: token,
      data: allowanceData(owner, spender),
    );
    return decodeUint256(result);
  }

  /// The minimum output enforced by the router call. Rounded down, never up.
  static BigInt minimumOut(BigInt amountOut, int slippageBps) {
    if (amountOut <= BigInt.zero) return BigInt.zero;
    if (slippageBps < 0 || slippageBps > 10000) {
      throw ArgumentError('Slippage must be between 0% and 100%.');
    }
    return amountOut * BigInt.from(10000 - slippageBps) ~/ BigInt.from(10000);
  }

  /// The maximum input for an exact-output swap. Rounded up, never down, so a
  /// small pool movement cannot make the signed cap too low.
  static BigInt maximumIn(BigInt quotedIn, int slippageBps) {
    if (quotedIn <= BigInt.zero) return BigInt.zero;
    if (slippageBps < 0 || slippageBps > 10000) {
      throw ArgumentError('Slippage must be between 0% and 100%.');
    }
    final numerator = quotedIn * BigInt.from(10000 + slippageBps);
    return (numerator + BigInt.from(9999)) ~/ BigInt.from(10000);
  }

  static Future<SwapQuote> quote({
    required RpcService rpc,
    required TokenInfo tokenIn,
    required TokenInfo tokenOut,
    required BigInt amountIn,
    required int slippageBps,
    DexVenue? onlyVenue,
  }) {
    return _quote(
      rpc: rpc,
      tokenIn: tokenIn,
      tokenOut: tokenOut,
      amountIn: amountIn,
      amountOut: null,
      slippageBps: slippageBps,
      onlyVenue: onlyVenue,
      exactOutput: false,
    );
  }

  static Future<SwapQuote> quoteExactOut({
    required RpcService rpc,
    required TokenInfo tokenIn,
    required TokenInfo tokenOut,
    required BigInt amountOut,
    required int slippageBps,
    DexVenue? onlyVenue,
  }) {
    return _quote(
      rpc: rpc,
      tokenIn: tokenIn,
      tokenOut: tokenOut,
      amountIn: null,
      amountOut: amountOut,
      slippageBps: slippageBps,
      onlyVenue: onlyVenue,
      exactOutput: true,
    );
  }

  static Future<SwapVenueQuote> quoteVenue({
    required RpcService rpc,
    required TokenInfo tokenIn,
    required TokenInfo tokenOut,
    required BigInt? amountIn,
    required BigInt? amountOut,
    required int slippageBps,
    required bool exactOutput,
    required DexVenue venue,
  }) async {
    try {
      final quote = await _quote(
        rpc: rpc,
        tokenIn: tokenIn,
        tokenOut: tokenOut,
        amountIn: amountIn,
        amountOut: amountOut,
        slippageBps: slippageBps,
        onlyVenue: venue,
        exactOutput: exactOutput,
      );
      return SwapVenueQuote(venue: venue, quote: quote);
    } catch (error) {
      return SwapVenueQuote(
        venue: venue,
        error: error
            .toString()
            .replaceFirst('Exception: ', '')
            .replaceFirst('StateError: ', ''),
      );
    }
  }

  static Future<SwapQuote> _quote({
    required RpcService rpc,
    required TokenInfo tokenIn,
    required TokenInfo tokenOut,
    required BigInt? amountIn,
    required BigInt? amountOut,
    required int slippageBps,
    required bool exactOutput,
    DexVenue? onlyVenue,
  }) async {
    if (exactOutput) {
      if (amountOut == null || amountOut <= BigInt.zero) {
        throw ArgumentError('Receive amount must be above zero.');
      }
    } else if (amountIn == null || amountIn <= BigInt.zero) {
      throw ArgumentError('Pay amount must be above zero.');
    }
    if (slippageBps < 0 || slippageBps > 5000) {
      throw ArgumentError('Slippage must be between 0% and 50%.');
    }
    if (!tokenIn.native && !WalletCore.isValidAddress(tokenIn.address)) {
      throw ArgumentError('Invalid input token.');
    }
    if (!tokenOut.native && !WalletCore.isValidAddress(tokenOut.address)) {
      throw ArgumentError('Invalid output token.');
    }
    if (tokenIn.native && tokenOut.native) {
      throw StateError('Choose two different assets.');
    }
    if (!tokenIn.native &&
        !tokenOut.native &&
        tokenIn.address.toLowerCase() == tokenOut.address.toLowerCase()) {
      throw StateError('Choose two different assets.');
    }
    final venues = onlyVenue == null
        ? DexVenues.forChainIdAll(rpc.chainId)
        : [onlyVenue];
    if (venues.isEmpty) {
      throw StateError(
        'Swap is not configured for this chain yet. Use BNB Smart Chain or '
        'Ethereum mainnet.',
      );
    }

    BigInt? bestValue;
    List<String>? bestPath;
    DexVenue? bestVenue;
    for (final venue in venues) {
      final venueIn = tokenIn.native ? venue.wrappedNative : tokenIn.address;
      final venueOut = tokenOut.native ? venue.wrappedNative : tokenOut.address;
      if (venueIn.toLowerCase() == venueOut.toLowerCase()) continue;

      final candidates = <List<String>>[];
      void addPath(List<String> path) {
        final key = path.map((a) => a.toLowerCase()).join(':');
        if (candidates.any(
          (p) => p.map((a) => a.toLowerCase()).join(':') == key,
        )) {
          return;
        }
        candidates.add(path);
      }

      if (tokenIn.native || tokenOut.native) {
        addPath([venueIn, venueOut]);
      } else {
        addPath([venueIn, venueOut]);
        final wrapped = venue.wrappedNative.toLowerCase();
        if (venueIn.toLowerCase() != wrapped &&
            venueOut.toLowerCase() != wrapped) {
          addPath([venueIn, venue.wrappedNative, venueOut]);
        }
      }

      for (final path in candidates) {
        try {
          final value = exactOutput
              ? await getAmountsIn(
                  rpc: rpc,
                  venue: venue,
                  amountOut: amountOut!,
                  path: path,
                )
              : await getAmountsOut(
                  rpc: rpc,
                  venue: venue,
                  amountIn: amountIn!,
                  path: path,
                );
          if (value <= BigInt.zero) continue;
          final better = exactOutput
              ? (bestValue == null || value < bestValue)
              : (bestValue == null || value > bestValue);
          if (better) {
            bestValue = value;
            bestPath = path;
            bestVenue = venue;
          }
        } catch (_) {
          // Try the next route or venue. A missing pair or a reverting pool
          // is not a quote; the caller gets the explicit "no route" error.
        }
      }
    }
    if (bestValue == null || bestPath == null || bestVenue == null) {
      throw StateError(
        'No liquid route was found for this pair on this chain. '
        'Try a different amount or asset.',
      );
    }
    final venue = bestVenue;
    final quotedIn = exactOutput ? bestValue : amountIn!;
    final quotedOut = exactOutput ? amountOut! : bestValue;
    final amountInMax = exactOutput
        ? maximumIn(quotedIn, slippageBps)
        : quotedIn;
    final amountOutMin = exactOutput
        ? quotedOut
        : minimumOut(quotedOut, slippageBps);
    if (amountInMax <= BigInt.zero) {
      throw StateError('The quoted input is too small to protect safely.');
    }
    if (amountOutMin <= BigInt.zero) {
      throw StateError('The quoted output is too small to protect safely.');
    }

    var impactBps = 0;
    if (exactOutput) {
      final probeOut = quotedOut ~/ BigInt.from(1000);
      if (probeOut > BigInt.zero) {
        try {
          final probeIn = await getAmountsIn(
            rpc: rpc,
            venue: venue,
            amountOut: probeOut,
            path: bestPath,
          );
          final spotIn = probeIn * quotedOut ~/ probeOut;
          if (spotIn > BigInt.zero && quotedIn > spotIn) {
            impactBps =
                ((quotedIn - spotIn) * BigInt.from(10000) ~/ quotedIn).toInt() -
                25 * (bestPath.length - 1);
            impactBps = math.max(0, impactBps);
          }
        } catch (_) {
          impactBps = 0;
        }
      }
    } else {
      final probe = quotedIn ~/ BigInt.from(1000);
      if (probe > BigInt.zero) {
        try {
          final probeOut = await getAmountsOut(
            rpc: rpc,
            venue: venue,
            amountIn: probe,
            path: bestPath,
          );
          final spotOut = probeOut * quotedIn ~/ probe;
          if (spotOut > quotedOut && spotOut > BigInt.zero) {
            impactBps =
                ((spotOut - quotedOut) * BigInt.from(10000) ~/ spotOut)
                    .toInt() -
                25 * (bestPath.length - 1);
            impactBps = math.max(0, impactBps);
          }
        } catch (_) {
          impactBps = 0;
        }
      }
    }

    final symbols = <String>[];
    for (final address in bestPath) {
      if (address.toLowerCase() == venue.wrappedNative.toLowerCase()) {
        symbols.add(venue.nativeSymbol);
      } else if (address.toLowerCase() == tokenIn.address.toLowerCase()) {
        symbols.add(tokenIn.symbol);
      } else if (address.toLowerCase() == tokenOut.address.toLowerCase()) {
        symbols.add(tokenOut.symbol);
      } else {
        symbols.add('${address.substring(0, 6)}…');
      }
    }

    if (!priceImpactIsSafe(impactBps)) {
      throw StateError(
        'No safe live route: price impact is ${(impactBps / 100).toStringAsFixed(2)}%. '
        'The reviewed V2 pool is too thin for this amount. Reduce the size or '
        'use a deeper venue.',
      );
    }

    return SwapQuote(
      venue: venue,
      tokenIn: tokenIn,
      tokenOut: tokenOut,
      amountIn: quotedIn,
      amountOut: quotedOut,
      amountOutMin: amountOutMin,
      amountInMax: amountInMax,
      exactOutput: exactOutput,
      path: List.unmodifiable(bestPath),
      routeLabel: symbols.join(' → '),
      priceImpactBps: impactBps,
      slippageBps: slippageBps,
      fetchedAt: DateTime.now(),
    );
  }

  /// Hex calldata for an exact-amount approval. Never an unlimited approval.
  static String approveCalldata(String spender, BigInt amount) =>
      bytesToHex(approveData(spender, amount), include0x: true);
}
