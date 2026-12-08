import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:xrpl_dart/xrpl_dart.dart';

/// Native XRP Ledger network. XRP is not an EVM chain and must never be
/// treated as one: it has account sequences, reserves, drops and its own DEX.
enum XrpNetwork { mainnet, testnet }

class XrpNetworkSpec {
  const XrpNetworkSpec({
    required this.network,
    required this.name,
    required this.rpcUrl,
    required this.explorerBase,
    required this.chainType,
    required this.isTestnet,
  });

  final XrpNetwork network;
  final String name;
  final String rpcUrl;
  final String explorerBase;
  final ChainType chainType;
  final bool isTestnet;

  String get key =>
      network == XrpNetwork.mainnet ? 'xrp-mainnet' : 'xrp-testnet';
  XrpNetworkSpec copyWith({String? rpcUrl, String? explorerBase}) =>
      XrpNetworkSpec(
        network: network,
        name: name,
        rpcUrl: rpcUrl ?? this.rpcUrl,
        explorerBase: explorerBase ?? this.explorerBase,
        chainType: chainType,
        isTestnet: isTestnet,
      );

  String get nativeSymbol => 'XRP';
  String get addressLabel => isTestnet ? 'XRP Testnet address' : 'XRP address';

  String explorerAccount(String address) => '$explorerBase/accounts/$address';
  String explorerTx(String hash) => '$explorerBase/transactions/$hash';
}

class XrpNetworks {
  XrpNetworks._();

  static const mainnet = XrpNetworkSpec(
    network: XrpNetwork.mainnet,
    name: 'XRP Ledger',
    rpcUrl: 'https://xrplcluster.com/',
    explorerBase: 'https://livenet.xrpl.org',
    chainType: ChainType.mainnet,
    isTestnet: false,
  );

  static const testnet = XrpNetworkSpec(
    network: XrpNetwork.testnet,
    name: 'XRP Ledger Testnet',
    rpcUrl: 'https://s.altnet.rippletest.net:51234/',
    explorerBase: 'https://testnet.xrpl.org',
    chainType: ChainType.testnet,
    isTestnet: true,
  );

  static XrpNetworkSpec spec(XrpNetwork network) =>
      network == XrpNetwork.mainnet ? mainnet : testnet;
}

class XrpWalletException implements Exception {
  const XrpWalletException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One BIP44 XRP account derived from the wallet's BIP39 phrase.
///
/// The standard XRP Ledger BIP44 coin type is 144. The default path is
/// `m/44'/144'/0'/0/0`; the account and address index are exposed for users
/// who deliberately derive another account.
class XrpAccount {
  const XrpAccount({
    required this.network,
    required this.address,
    required this.xAddress,
    required this.publicKeyHex,
    required this.path,
    required this.account,
    required this.index,
    required this.privateKey,
  });

  final XrpNetworkSpec network;
  final String address;
  final String xAddress;
  final String publicKeyHex;
  final String path;
  final int account;
  final int index;
  final XRPPrivateKey privateKey;

  bool get isTestnet => network.isTestnet;

  XRPBaseAddress get signingAddress =>
      XRPBaseAddress(address, chainType: network.chainType);
}

class XrpWallet {
  XrpWallet._();

  static List<int> seedFromMnemonic(String phrase, {String passphrase = ''}) {
    try {
      final mnemonic = Mnemonic.fromString(phrase.trim());
      return Bip39SeedGenerator(mnemonic).generate(passphrase);
    } on Exception catch (error) {
      throw XrpWalletException('Invalid BIP39 recovery phrase: $error');
    }
  }

  static XrpAccount derive({
    required String phrase,
    required XrpNetworkSpec network,
    String passphrase = '',
    int account = 0,
    int index = 0,
  }) {
    if (account < 0 || index < 0) {
      throw const XrpWalletException('Account and index must be zero or more.');
    }
    final seed = seedFromMnemonic(phrase, passphrase: passphrase);
    return deriveFromSeed(
      seed: seed,
      network: network,
      account: account,
      index: index,
    );
  }

  static XrpAccount deriveFromSeed({
    required List<int> seed,
    required XrpNetworkSpec network,
    int account = 0,
    int index = 0,
  }) {
    try {
      final derived = Bip44.fromSeed(seed, Bip44Coins.ripple).purpose.coin
          .account(account)
          .change(Bip44Changes.chainExt)
          .addressIndex(index);
      final key = XRPPrivateKey.fromBytes(
        derived.privateKey.raw,
        algorithm: XRPKeyAlgorithm.secp256k1,
      );
      final publicKey = key.getPublic();
      final address = publicKey.toClassicAddress().address;
      final xAddress = publicKey.toXAddress(network.chainType).address;
      return XrpAccount(
        network: network,
        address: address,
        xAddress: xAddress,
        publicKeyHex: publicKey.toHex(),
        path: "m/44'/144'/$account'/0/$index",
        account: account,
        index: index,
        privateKey: key,
      );
    } on Exception catch (error) {
      throw XrpWalletException('Could not derive the XRP account: $error');
    }
  }

  /// A raw secp256k1 private key wallet. No BIP32 path is involved; the key
  /// itself is the account. Accepts 64 hex characters with an optional 0x.
  static XrpAccount fromPrivateKeyHex({
    required String privateKeyHex,
    required XrpNetworkSpec network,
  }) {
    try {
      var normalized = privateKeyHex.trim();
      if (normalized.startsWith('0x') || normalized.startsWith('0X')) {
        normalized = normalized.substring(2);
      }
      if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(normalized)) {
        throw const XrpWalletException(
          'An XRP private key must be 64 hexadecimal characters.',
        );
      }
      final key = XRPPrivateKey.fromBytes(
        BytesUtils.fromHexString(normalized),
        algorithm: XRPKeyAlgorithm.secp256k1,
      );
      final publicKey = key.getPublic();
      return XrpAccount(
        network: network,
        address: publicKey.toClassicAddress().address,
        xAddress: publicKey.toXAddress(network.chainType).address,
        publicKeyHex: publicKey.toHex(),
        path: 'imported-private-key',
        account: 0,
        index: 0,
        privateKey: key,
      );
    } on XrpWalletException {
      rethrow;
    } catch (error) {
      throw XrpWalletException('Invalid XRP private key: $error');
    }
  }

  /// Validates a classic or X-address and returns the classic address plus an
  /// optional destination tag. X-addresses carry the tag inside the address.
  static (String, int?) parseDestination(String input, XrpNetworkSpec network) {
    final text = input.trim();
    if (text.isEmpty) {
      throw const XrpWalletException('Enter a destination address.');
    }
    try {
      final parsed = XRPBaseAddress(text);
      if (parsed is XRPXAddress) {
        if (parsed.chainType != network.chainType) {
          throw const XrpWalletException(
            'This X-address belongs to a different XRP network.',
          );
        }
        return (parsed.classicAddress, parsed.tag);
      }
      // A classic address has no network prefix; length and checksum are
      // checked by the decoder.
      return (parsed.classicAddress, null);
    } on XrpWalletException {
      rethrow;
    } on Exception catch (error) {
      throw XrpWalletException('Not a valid XRP address: $error');
    }
  }

  static bool isValidAddress(String input) {
    try {
      XRPBaseAddress(input.trim());
      return true;
    } catch (_) {
      return false;
    }
  }

  static BigInt parseXrp(String value) {
    final text = value.trim();
    if (!RegExp(r'^[0-9]+([.][0-9]{1,6})?$').hasMatch(text)) {
      throw const XrpWalletException(
        'XRP supports at most 6 decimal places (drops).',
      );
    }
    final parts = text.split('.');
    final whole = BigInt.parse(parts[0]);
    final fraction = parts.length == 1
        ? BigInt.zero
        : BigInt.parse(parts[1].padRight(6, '0'));
    return whole * BigInt.from(1000000) + fraction;
  }

  static String formatXrp(BigInt drops) {
    final negative = drops.isNegative;
    final value = negative ? -drops : drops;
    final whole = value ~/ BigInt.from(1000000);
    final fraction = value.remainder(BigInt.from(1000000));
    final text = fraction == BigInt.zero
        ? '$whole'
        : '$whole.${fraction.toString().padLeft(6, '0').replaceFirst(RegExp(r'0+$'), '')}';
    return negative ? '-$text' : text;
  }
}
