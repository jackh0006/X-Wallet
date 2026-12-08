import 'chains.dart';
import 'utxo/utxo_logos.dart';
import 'utxo/utxo_network.dart';
import 'xrp/xrp_wallet.dart';

enum NetworkFamily { evm, bitcoin, litecoin, dogecoin, xrp }

/// One network the wallet can actually open.
///
/// EVM chains live in [ChainSpec], UTXO chains in [UtxoNetworkSpec] and XRP in
/// [XrpNetworkSpec]. The catalog is the one place the UI asks "what can I
/// choose?" so Wallet, Send and Settings cannot drift apart.
class WalletNetwork {
  const WalletNetwork({
    required this.key,
    required this.name,
    required this.shortName,
    required this.symbol,
    required this.family,
    required this.isTestnet,
    required this.logoAsset,
    this.evmChain,
    this.utxo,
    this.xrp,
  });

  final String key;
  final String name;
  final String shortName;
  final String symbol;
  final NetworkFamily family;
  final bool isTestnet;
  final String logoAsset;
  final ChainSpec? evmChain;
  final UtxoNetworkSpec? utxo;
  final XrpNetworkSpec? xrp;

  bool get isEvm => family == NetworkFamily.evm;
  bool get isUtxo =>
      family == NetworkFamily.bitcoin ||
      family == NetworkFamily.litecoin ||
      family == NetworkFamily.dogecoin;
  bool get isXrp => family == NetworkFamily.xrp;

  String get familyLabel => switch (family) {
    NetworkFamily.evm => 'EVM',
    NetworkFamily.bitcoin => 'Bitcoin',
    NetworkFamily.litecoin => 'Litecoin',
    NetworkFamily.dogecoin => 'Dogecoin',
    NetworkFamily.xrp => 'XRP Ledger',
  };
}

class WalletNetworks {
  WalletNetworks._();

  static List<WalletNetwork> get all => [
    for (final chain in Chains.all)
      WalletNetwork(
        key: 'evm:${chain.key}',
        name: chain.name,
        shortName: chain.shortName,
        symbol: chain.nativeSymbol,
        family: NetworkFamily.evm,
        isTestnet: chain.isTestnet,
        logoAsset: chain.isEthereum
            ? 'assets/tokens/eth.png'
            : 'assets/tokens/bnb.png',
        evmChain: chain,
      ),
    for (final network in UtxoNetworks.all)
      WalletNetwork(
        key: 'utxo:${network.key}',
        name: network.name,
        shortName: network.shortName,
        symbol: network.nativeSymbol,
        family: switch (network.chain) {
          UtxoChain.bitcoin => NetworkFamily.bitcoin,
          UtxoChain.litecoin => NetworkFamily.litecoin,
          UtxoChain.dogecoin => NetworkFamily.dogecoin,
        },
        isTestnet: network.isTestnet,
        logoAsset: UtxoLogos.assetFor(network.chain),
        utxo: network,
      ),
    for (final network in [XrpNetworks.mainnet, XrpNetworks.testnet])
      WalletNetwork(
        key: 'xrp:${network.key}',
        name: network.name,
        shortName: network.isTestnet ? 'XRP Testnet' : 'XRP',
        symbol: network.nativeSymbol,
        family: NetworkFamily.xrp,
        isTestnet: network.isTestnet,
        logoAsset: 'assets/tokens/xrp.png',
        xrp: network,
      ),
  ];

  static WalletNetwork? byKey(String key) {
    for (final network in all) {
      if (network.key == key) return network;
    }
    return null;
  }

  /// Networks that are not implemented yet. The UI lists them only under a
  /// clearly marked "not available" section; it never offers a fake action.
  static const List<(String, String)> planned = [
    ('Solana', 'SOL'),
    ('Tron', 'TRX'),
    ('TON / Gram', 'TON'),
  ];
}
