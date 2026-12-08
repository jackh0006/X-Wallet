import 'chains.dart';

/// One reviewed on-chain DEX deployment.
///
/// The router address is compiled in, not fetched from a remote service. A
/// swap is only built for one of these exact routers on its own chain, so a
/// malicious or mistyped address cannot become the spender of an approval.
class DexVenue {
  const DexVenue({
    required this.key,
    required this.name,
    required this.version,
    required this.chainId,
    required this.router,
    required this.wrappedNative,
    required this.nativeSymbol,
  });

  final String key;
  final String name;
  final String version;
  final int chainId;
  final String router;
  final String wrappedNative;
  final String nativeSymbol;

  String get label => '$name $version';

  bool isKnownRouter(String address) =>
      address.trim().toLowerCase() == router.toLowerCase();
}

class DexVenues {
  DexVenues._();

  /// PancakeSwap V2 on BNB Smart Chain mainnet.
  static const pancakeBnb = DexVenue(
    key: 'pancake-v2-bnb',
    name: 'PancakeSwap',
    version: 'V2',
    chainId: 56,
    router: '0x10ED43C718714eb63d5aA57B78B54704E256024E',
    wrappedNative: '0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c',
    nativeSymbol: 'BNB',
  );

  /// BakerySwap V2 on BNB Smart Chain mainnet.
  static const bakeryBnb = DexVenue(
    key: 'bakery-v2-bnb',
    name: 'BakerySwap',
    version: 'V2',
    chainId: 56,
    router: '0xCDe540d7eAFE93aC5fE6233Bee57E1270D3E330F',
    wrappedNative: '0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c',
    nativeSymbol: 'BNB',
  );

  /// BiSwap V2 on BNB Smart Chain mainnet.
  static const biswapBnb = DexVenue(
    key: 'biswap-v2-bnb',
    name: 'BiSwap',
    version: 'V2',
    chainId: 56,
    router: '0x3a6d8cA21D1CF76F653A67577FA0D27453350dD8',
    wrappedNative: '0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c',
    nativeSymbol: 'BNB',
  );

  /// PancakeSwap V2 on BNB Smart Chain testnet.
  static const pancakeBnbTestnet = DexVenue(
    key: 'pancake-v2-bnb-testnet',
    name: 'PancakeSwap',
    version: 'V2 testnet',
    chainId: 97,
    router: '0xD99D1c33F9fC3444f8101754aBC46c52416557f09',
    wrappedNative: '0xae13d989daC2f0dEbFf460aC112a837C89BAa7cd',
    nativeSymbol: 'tBNB',
  );

  /// Uniswap V2 Router02 on Ethereum mainnet.
  static const uniswapEthereum = DexVenue(
    key: 'uniswap-v2-ethereum',
    name: 'Uniswap',
    version: 'V2',
    chainId: 1,
    router: '0x7a250d5630B4cF539739dF2C5dAcb4c659F2488D',
    wrappedNative: '0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2',
    nativeSymbol: 'ETH',
  );

  /// SushiSwap V2 on Ethereum mainnet.
  static const sushiEthereum = DexVenue(
    key: 'sushi-v2-ethereum',
    name: 'SushiSwap',
    version: 'V2',
    chainId: 1,
    router: '0xd9e1cE17f2641f24aE83637ab66a2cca9C378B9F',
    wrappedNative: '0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2',
    nativeSymbol: 'ETH',
  );

  static const List<DexVenue> all = [
    pancakeBnb,
    bakeryBnb,
    biswapBnb,
    pancakeBnbTestnet,
    uniswapEthereum,
    sushiEthereum,
  ];

  static List<DexVenue> forChainIdAll(int chainId) => [
    for (final venue in all)
      if (venue.chainId == chainId) venue,
  ];

  static DexVenue? forChainId(int chainId) {
    final venues = forChainIdAll(chainId);
    return venues.isEmpty ? null : venues.first;
  }

  static DexVenue? forChain(ChainSpec chain) => forChainId(chain.chainId);

  /// True only for an exact compiled router on its own chain.
  static bool isKnownRouter(int chainId, String router) =>
      forChainIdAll(chainId).any((venue) => venue.isKnownRouter(router));

  /// True when this chain has a reviewed V2 router. Sepolia is intentionally
  /// absent: Uniswap V2 is not officially deployed there, and guessing a
  /// testnet router would put an unverified spender in front of an approval.
  static bool supportsChain(int chainId) => forChainId(chainId) != null;
}
