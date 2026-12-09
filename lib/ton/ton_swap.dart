import 'package:blockchain_utils/blockchain_utils.dart' show BigRational;
import 'package:ton_dart/ton_dart.dart' hide TonAccount;

import 'ton_token.dart';

/// DeDust Protocol v2 contracts verified through TonCenter get-methods on
/// mainnet on 2026-12-09.
///
/// Factory: `EQBfBWT7X2BHg9tXAxzhz2aKiNTU1tpt5NsiK0uSDW_YAJ67`.
/// Native vault and USDT vault are returned by `get_vault_address`; the
/// volatile TON/USDT pool is returned by `get_pool_address(0, ...)`.
class TonDedustContracts {
  TonDedustContracts._();

  static const factory = 'EQBfBWT7X2BHg9tXAxzhz2aKiNTU1tpt5NsiK0uSDW_YAJ67';
  static const nativeVault = 'EQDa4VOnTYlLvDJ0gZjNYm5PXfSmmtL6Vs6A_CZEtXCNICq_';
  static const usdtVault = 'EQAYqo4u7VF0fa4DPAebk4g9lBytj2VFny7pzXR0trjtXQaO';
  static const usdtMaster = 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs';
  static const tonUsdtPool = 'EQA-X_yo3fzzbDbJ_0bzFWKqtRuZFIRa1sJsveZJ1YpViO3r';

  static const int nativeSwapOp = 0xea06185d;
  static const int jettonSwapOp = 0xe3a0d482;
  static const int jettonTransferOp = 0x0f8a7ea5;
  static const int poolTypeVolatile = 0;

  static final BigInt nativeSwapGas = BigInt.from(250000000);
  static final BigInt jettonMessageValue = BigInt.from(300000000);
  static final BigInt jettonForwardGas = BigInt.from(250000000);
}

class TonSwapAsset {
  const TonSwapAsset({
    required this.symbol,
    required this.name,
    required this.contract,
    required this.decimals,
    this.logoAsset,
  });

  final String? contract;
  final String symbol;
  final String name;
  final int decimals;
  final String? logoAsset;

  bool get isNative => contract == null;

  static const native = TonSwapAsset(
    symbol: 'TON',
    name: 'Toncoin',
    contract: null,
    decimals: 9,
    logoAsset: 'assets/tokens/ton.png',
  );

  factory TonSwapAsset.fromToken(TonToken token) => TonSwapAsset(
    symbol: token.symbol,
    name: token.name,
    contract: token.master,
    decimals: token.decimals,
    logoAsset: token.logoAsset,
  );

  @override
  bool operator ==(Object other) =>
      other is TonSwapAsset &&
      other.contract == contract &&
      other.symbol == symbol;

  @override
  int get hashCode => Object.hash(contract, symbol);
}

class TonDedustQuote {
  const TonDedustQuote({
    required this.input,
    required this.output,
    required this.amountIn,
    required this.amountOut,
    required this.amountOutMin,
    required this.slippageBps,
    required this.deadline,
    required this.pool,
    required this.inputVault,
    required this.userJettonWallet,
    required this.reserveIn,
    required this.reserveOut,
    required this.feeNumerator,
    required this.feeDenominator,
    required this.priceImpact,
  });

  final TonSwapAsset input;
  final TonSwapAsset output;
  final BigInt amountIn;
  final BigInt amountOut;
  final BigInt amountOutMin;
  final int slippageBps;
  final int deadline;
  final String pool;
  final String inputVault;

  /// The sender's jetton wallet for a jetton input; null for native TON.
  final String? userJettonWallet;
  final BigInt reserveIn;
  final BigInt reserveOut;
  final int feeNumerator;
  final int feeDenominator;
  final BigRational? priceImpact;

  bool get nativeInput => input.isNative;
  int get messageCount => 1;
  BigInt get attachedTon => nativeInput
      ? amountIn + TonDedustContracts.nativeSwapGas
      : TonDedustContracts.jettonMessageValue;
  BigInt get forwardTon => nativeInput
      ? TonDedustContracts.nativeSwapGas
      : TonDedustContracts.jettonForwardGas;

  /// Human-readable output units per one input unit, using each asset's
  /// declared decimals.
  BigRational get rate => BigRational(
    amountOut * BigInt.from(10).pow(input.decimals),
    denominator: amountIn * BigInt.from(10).pow(output.decimals),
  );
}

class TonDedust {
  TonDedust._();

  /// DeDust `SwapParams`: deadline (uint32), recipient, referral, fulfill and
  /// reject payloads.
  static Cell swapParams({required int deadline, required String recipient}) {
    final address = TonAddress(recipient);
    return beginCell()
        .storeUint(deadline, 32)
        .storeAddress(address)
        .storeAddress(null)
        .storeMaybeRef()
        .storeMaybeRef()
        .endCell();
  }

  /// `VaultNative.SWAP`: op, query id, amount, pool, reserved bit, limit,
  /// next step and swap params.
  static Cell nativeSwapBody({
    required BigInt amount,
    required String pool,
    required BigInt limit,
    required int deadline,
    required String recipient,
  }) {
    final poolAddress = TonAddress(pool);
    return beginCell()
        .storeUint(TonDedustContracts.nativeSwapOp, 32)
        .storeUint(0, 64)
        .storeCoins(amount)
        .storeAddress(poolAddress)
        .storeUint(0, 1)
        .storeCoins(limit)
        .storeMaybeRef()
        .storeRef(swapParams(deadline: deadline, recipient: recipient))
        .endCell();
  }

  /// `VaultJetton.SWAP` payload carried inside a TEP-74 jetton transfer.
  static Cell jettonSwapPayload({
    required String pool,
    required BigInt limit,
    required int deadline,
    required String recipient,
  }) {
    final poolAddress = TonAddress(pool);
    return beginCell()
        .storeUint(TonDedustContracts.jettonSwapOp, 32)
        .storeAddress(poolAddress)
        .storeUint(0, 1)
        .storeCoins(limit)
        .storeMaybeRef()
        .storeRef(swapParams(deadline: deadline, recipient: recipient))
        .endCell();
  }
}
