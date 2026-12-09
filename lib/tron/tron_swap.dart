import 'package:blockchain_utils/blockchain_utils.dart' show BigRational;

import 'tron_token.dart';
import 'tron_wallet.dart';

/// SunSwap V2 contracts verified through TronGrid `getcontract` and
/// `triggerconstantcontract` on mainnet on 2026-12-09.
///
/// Router: `UniswapV2Router02`, `factory()` -> [factory], `WETH()` -> [wtrx],
/// and it exposes `getAmountsOut`, `swapExactTokensForTokens`,
/// `swapExactETHForTokens` and `swapExactTokensForETH`.
class TronSwapContracts {
  TronSwapContracts._();

  static const router = 'TKzxdSv2FZKQrEqkKVgp5DcwEXBEKMg2Ax';
  static const factory = 'TKWJdrQkqHisa1X8HUdHEfREvTzw4pMAaY';
  static const wtrx = 'TNUC9Qb1rRpS5CbWLmNMxXBjyFoydXjWFR';
  static const usdt = 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t';
}

class TronSwapAsset {
  const TronSwapAsset({
    required this.symbol,
    required this.name,
    required this.contract,
    required this.decimals,
    this.logoAsset,
  });

  /// The native asset has no contract.
  final String? contract;
  final String symbol;
  final String name;
  final int decimals;
  final String? logoAsset;

  bool get isTrx => contract == null;

  static const trx = TronSwapAsset(
    symbol: 'TRX',
    name: 'Tron',
    contract: null,
    decimals: 6,
    logoAsset: 'assets/tokens/trx.png',
  );

  factory TronSwapAsset.fromToken(TronToken token) => TronSwapAsset(
    symbol: token.symbol,
    name: token.name,
    contract: token.contract,
    decimals: token.decimals,
    logoAsset: token.logoAsset,
  );
}

class TronPairInfo {
  const TronPairInfo({
    required this.pair,
    required this.token0,
    required this.token1,
    required this.reserve0,
    required this.reserve1,
  });

  final String pair;
  final String token0;
  final String token1;
  final BigInt reserve0;
  final BigInt reserve1;

  BigInt? reserveFor(String token) {
    if (token == token0) return reserve0;
    if (token == token1) return reserve1;
    return null;
  }
}

class TronSwapQuote {
  const TronSwapQuote({
    required this.input,
    required this.output,
    required this.path,
    required this.amountIn,
    required this.amountOut,
    required this.amountOutMin,
    required this.slippageBps,
    required this.deadline,
    required this.callValueSun,
    required this.functionName,
    required this.selector,
    required this.reserveIn,
    required this.reserveOut,
    required this.priceImpact,
  });

  final TronSwapAsset input;
  final TronSwapAsset output;
  final List<String> path;
  final BigInt amountIn;
  final BigInt amountOut;
  final BigInt amountOutMin;
  final int slippageBps;
  final int deadline;
  final BigInt callValueSun;
  final String functionName;
  final String selector;

  /// Direct-pair reserves in [input]/[output] order. Null when the verified
  /// path has an intermediate hop, because a single pair does not describe it.
  final BigInt? reserveIn;
  final BigInt? reserveOut;

  /// Direct-pair price impact excluding the standard 0.30% SunSwap V2 fee.
  final BigRational? priceImpact;

  bool get isTrxInput => input.isTrx;
  bool get isTrxOutput => output.isTrx;
  bool get direct => path.length == 2;
  int get hops => path.length - 1;
  int get poolFeeBpsPerHop => 30;

  BigRational get rate => BigRational(amountOut, denominator: amountIn);

  String get routeLabel {
    if (path.length == 2) return '${input.symbol} → ${output.symbol}';
    return '${input.symbol} → USDT → ${output.symbol}';
  }

  String get minimumReceivedText =>
      '${amountOutMin.toString()} raw ${output.symbol}';
}

/// Builds the two or three-hop candidates that the wallet verifies with
/// `getAmountsOut`. No candidate is assumed to exist; the router must return
/// a valid amount array for the path to be used.
List<List<String>> tronSwapPathCandidates({
  required TronSwapAsset input,
  required TronSwapAsset output,
}) {
  final inputContract = input.contract;
  final outputContract = output.contract;
  if (inputContract == null && outputContract == null) {
    throw const TronWalletException('TRX cannot be swapped for TRX.');
  }
  if (inputContract != null && inputContract == outputContract) {
    throw const TronWalletException('Choose two different Tron assets.');
  }
  const wtrx = TronSwapContracts.wtrx;
  const usdt = TronSwapContracts.usdt;
  final paths = <List<String>>[];
  void add(List<String> path) {
    if (path.any((address) => !TronWallet.isValidAddress(address))) {
      throw const TronWalletException('Swap path contains an invalid address.');
    }
    final key = path.join(':');
    if (!paths.any((item) => item.join(':') == key)) paths.add(path);
  }

  if (inputContract == null) {
    add([wtrx, outputContract!]);
    if (outputContract != usdt) add([wtrx, usdt, outputContract]);
  } else if (outputContract == null) {
    add([inputContract, wtrx]);
    if (inputContract != usdt) add([inputContract, usdt, wtrx]);
  } else {
    add([inputContract, outputContract]);
    if (inputContract != usdt && outputContract != usdt) {
      add([inputContract, usdt, outputContract]);
    }
  }
  return paths;
}

/// The swap function used for the selected direction.
class TronSwapFunction {
  const TronSwapFunction({required this.name, required this.selector});

  final String name;
  final String selector;

  static const tokensForTokens = TronSwapFunction(
    name: TronTokenAbi.swapExactTokensForTokensFunction,
    selector: TronTokenAbi.swapExactTokensForTokensSelector,
  );
  static const ethForTokens = TronSwapFunction(
    name: TronTokenAbi.swapExactETHForTokensFunction,
    selector: TronTokenAbi.swapExactETHForTokensSelector,
  );
  static const tokensForEth = TronSwapFunction(
    name: TronTokenAbi.swapExactTokensForETHFunction,
    selector: TronTokenAbi.swapExactTokensForETHSelector,
  );

  static TronSwapFunction forAssets(TronSwapAsset input, TronSwapAsset output) {
    if (input.isTrx) return ethForTokens;
    if (output.isTrx) return tokensForEth;
    return tokensForTokens;
  }
}
