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
  });

  final DexVenue venue;
  final TokenInfo tokenIn;
  final TokenInfo tokenOut;
  final BigInt amountIn;
  final BigInt amountOut;
  final BigInt amountOutMin;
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

/// Pure V2 ABI encoding/decoding and the on-chain quote path.
///
/// The wallet only builds calls for the reviewed routers in [DexVenues]. It
/// never asks a remote aggregator API for calldata; the node sees an ordinary
/// eth_call and the exact router interaction, nothing about the other accounts
/// on this device.
class SwapQuoter {
  SwapQuoter._();

  static const String _getAmountsOut = 'd06ca61f';
  static const String _allowance = 'dd62ed3e';
  static const String _approve = '095ea7b3';
  static const String _swapTokensForTokens = '38ed1739';
  static const String _swapEthForTokens = '7ff36ab5';
  static const String _swapTokensForEth = '18cbafe5';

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

  /// Builds the exact router call for a reviewed quote.
  static Uint8List swapData({
    required SwapQuote quote,
    required String recipient,
    required int deadline,
  }) {
    if (quote.amountIn <= BigInt.zero || quote.amountOutMin <= BigInt.zero) {
      throw StateError('Refusing a swap with a zero amount or minimum.');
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

  static Future<SwapQuote> quote({
    required RpcService rpc,
    required TokenInfo tokenIn,
    required TokenInfo tokenOut,
    required BigInt amountIn,
    required int slippageBps,
    DexVenue? onlyVenue,
  }) async {
    if (amountIn <= BigInt.zero) {
      throw ArgumentError('Amount must be above zero.');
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
    final inAddress = tokenIn.native
        ? venues.first.wrappedNative
        : tokenIn.address;
    final outAddress = tokenOut.native
        ? venues.first.wrappedNative
        : tokenOut.address;

    BigInt? bestOut;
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
          final out = await getAmountsOut(
            rpc: rpc,
            venue: venue,
            amountIn: amountIn,
            path: path,
          );
          if (out > BigInt.zero && (bestOut == null || out > bestOut)) {
            bestOut = out;
            bestPath = path;
            bestVenue = venue;
          }
        } catch (_) {
          // Try the next route or venue. A missing pair or a reverting pool
          // is not a quote; the caller gets the explicit "no route" error.
        }
      }
    }
    if (bestOut == null || bestPath == null || bestVenue == null) {
      throw StateError(
        'No liquid route was found for this pair on this chain. '
        'Try a different amount or asset.',
      );
    }
    final venue = bestVenue;
    if (inAddress.toLowerCase() == outAddress.toLowerCase()) {
      throw StateError('Choose two different assets.');
    }

    final amountOutMin = minimumOut(bestOut, slippageBps);
    if (amountOutMin <= BigInt.zero) {
      throw StateError('The quoted output is too small to protect safely.');
    }

    var impactBps = 0;
    final probe = amountIn ~/ BigInt.from(1000);
    if (probe > BigInt.zero) {
      try {
        final probeOut = await getAmountsOut(
          rpc: rpc,
          venue: venue,
          amountIn: probe,
          path: bestPath,
        );
        final spotOut = probeOut * amountIn ~/ probe;
        if (spotOut > bestOut && spotOut > BigInt.zero) {
          impactBps = ((spotOut - bestOut) * BigInt.from(10000) ~/ spotOut)
              .toInt();
          // A V2 pool fee is not price impact. Remove the 0.25% per hop so the
          // displayed number is the actual pool movement.
          impactBps = math.max(0, impactBps - 25 * (bestPath.length - 1));
        }
      } catch (_) {
        impactBps = 0;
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

    return SwapQuote(
      venue: venue,
      tokenIn: tokenIn,
      tokenOut: tokenOut,
      amountIn: amountIn,
      amountOut: bestOut,
      amountOutMin: amountOutMin,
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
