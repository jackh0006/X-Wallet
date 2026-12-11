import 'chains.dart';
import 'utxo/utxo_logos.dart';
import 'solana/solana_wallet.dart';
import 'ton/ton_wallet.dart';
import 'tron/tron_wallet.dart';
import 'utxo/utxo_network.dart';
import 'xrp/xrp_wallet.dart';

enum NetworkFamily { evm, bitcoin, litecoin, dogecoin, xrp, solana, tron, ton }

/// One network the wallet can actually open.
///
/// EVM chains live in [ChainSpec], UTXO chains in [UtxoNetworkSpec], and the
/// native account chains in [XrpNetworkSpec], [SolanaNetworkSpec],
/// [TronNetworkSpec] and [TonNetworkSpec]. The catalog is the one place the UI
/// asks "what can I choose?" so Wallet, Send and Settings cannot drift apart.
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
    this.solana,
    this.tron,
    this.ton,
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
  final SolanaNetworkSpec? solana;
  final TronNetworkSpec? tron;
  final TonNetworkSpec? ton;

  bool get isEvm => family == NetworkFamily.evm;
  bool get isUtxo =>
      family == NetworkFamily.bitcoin ||
      family == NetworkFamily.litecoin ||
      family == NetworkFamily.dogecoin;
  bool get isXrp => family == NetworkFamily.xrp;
  bool get isSolana => family == NetworkFamily.solana;
  bool get isTron => family == NetworkFamily.tron;
  bool get isTon => family == NetworkFamily.ton;

  String get familyLabel => switch (family) {
    NetworkFamily.evm => 'EVM',
    NetworkFamily.bitcoin => 'Bitcoin',
    NetworkFamily.litecoin => 'Litecoin',
    NetworkFamily.dogecoin => 'Dogecoin',
    NetworkFamily.xrp => 'XRP Ledger',
    NetworkFamily.solana => 'Solana',
    NetworkFamily.tron => 'Tron',
    NetworkFamily.ton => 'TON',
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
    for (final network in [SolanaNetworks.mainnet, SolanaNetworks.devnet])
      WalletNetwork(
        key: 'solana:${network.key}',
        name: network.name,
        shortName: network.isTestnet ? 'SOL Devnet' : 'SOL',
        symbol: network.nativeSymbol,
        family: NetworkFamily.solana,
        isTestnet: network.isTestnet,
        logoAsset: 'assets/tokens/sol.png',
        solana: network,
      ),
    for (final network in [TronNetworks.mainnet, TronNetworks.testnet])
      WalletNetwork(
        key: 'tron:${network.key}',
        name: network.name,
        shortName: network.isTestnet ? 'TRX Testnet' : 'TRX',
        symbol: network.nativeSymbol,
        family: NetworkFamily.tron,
        isTestnet: network.isTestnet,
        logoAsset: 'assets/tokens/trx.png',
        tron: network,
      ),
    for (final network in [TonNetworks.mainnet, TonNetworks.testnet])
      WalletNetwork(
        key: 'ton:${network.key}',
        name: network.name,
        shortName: network.isTestnet ? 'TON Testnet' : 'TON',
        symbol: network.nativeSymbol,
        family: NetworkFamily.ton,
        isTestnet: network.isTestnet,
        logoAsset: 'assets/tokens/ton.png',
        ton: network,
      ),
  ];

  /// Networks shown in the picker. Testnets are intentionally hidden.
  static List<WalletNetwork> get visible => [
    for (final network in all)
      if (!network.isTestnet) network,
  ];

  static WalletNetwork? byKey(String key) {
    for (final network in all) {
      if (network.key == key) return network;
    }
    return null;
  }

  /// Networks that are not implemented yet. The UI lists them only under a
  /// clearly marked "not available" section; it never offers a fake action.
  static const List<(String, String)> planned = [];
}
