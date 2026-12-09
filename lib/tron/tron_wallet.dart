import 'dart:typed_data';

import 'package:blockchain_utils/blockchain_utils.dart';

/// Native Tron network. Tron is not an EVM chain even though it uses
/// secp256k1 keys: addresses are base58check with a 0x41 prefix, transactions
/// are protobuf with TAPOS replay protection, and fees are paid in bandwidth
/// or burned TRX.
enum TronNetwork { mainnet, testnet }

class TronNetworkSpec {
  const TronNetworkSpec({
    required this.network,
    required this.name,
    required this.rpcUrl,
    required this.explorerBase,
    required this.isTestnet,
  });

  final TronNetwork network;
  final String name;

  /// TronGrid HTTP base URL. The full-node API paths (`/wallet/...`) and the
  /// v1 account-history paths are appended to this value.
  final String rpcUrl;
  final String explorerBase;
  final bool isTestnet;

  String get key =>
      network == TronNetwork.mainnet ? 'tron-mainnet' : 'tron-testnet';
  String get nativeSymbol => 'TRX';
  String get addressLabel =>
      isTestnet ? 'Tron testnet address' : 'Tron address';

  String explorerAccount(String address) => '$explorerBase/#/address/$address';
  String explorerTx(String hash) => '$explorerBase/#/transaction/$hash';

  TronNetworkSpec copyWith({String? rpcUrl, String? explorerBase}) =>
      TronNetworkSpec(
        network: network,
        name: name,
        rpcUrl: rpcUrl ?? this.rpcUrl,
        explorerBase: explorerBase ?? this.explorerBase,
        isTestnet: isTestnet,
      );
}

class TronNetworks {
  TronNetworks._();

  static const mainnet = TronNetworkSpec(
    network: TronNetwork.mainnet,
    name: 'Tron',
    rpcUrl: 'https://api.trongrid.io',
    explorerBase: 'https://tronscan.org',
    isTestnet: false,
  );

  static const testnet = TronNetworkSpec(
    network: TronNetwork.testnet,
    name: 'Tron Nile Testnet',
    rpcUrl: 'https://nile.trongrid.io',
    explorerBase: 'https://nile.tronscan.org',
    isTestnet: true,
  );

  static TronNetworkSpec spec(TronNetwork network) =>
      network == TronNetwork.mainnet ? mainnet : testnet;
}

class TronWalletException implements Exception {
  const TronWalletException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One BIP44 Tron account derived from the wallet's BIP39 phrase.
///
/// Tron uses SLIP-44 coin type 195 for both mainnet and testnet addresses.
/// The default path is `m/44'/195'/0'/0/0`. BIP44 coin type 195 must be used
/// on testnet too; `Bip44Coins.tronTestnet` carries coin type 1 and would
/// derive a different account.
class TronAccount {
  const TronAccount({
    required this.network,
    required this.address,
    required this.addressHex,
    required this.publicKey,
    required this.privateKey,
    required this.path,
    required this.account,
    required this.index,
  });

  final TronNetworkSpec network;

  /// Base58check `T...` address.
  final String address;

  /// 21-byte hex address including the 0x41 Tron prefix.
  final String addressHex;

  /// 65-byte uncompressed secp256k1 public key.
  final List<int> publicKey;

  /// 32-byte secp256k1 private key.
  final List<int> privateKey;
  final String path;
  final int account;
  final int index;

  /// Signs a 32-byte digest and returns Tron's canonical 65-byte
  /// `r || s || v` signature. `v` is the raw recovery id (0 or 1), which is
  /// what the Tron protocol expects; it is not the Ethereum `27/28` form.
  List<int> signDigest(List<int> digest) {
    if (digest.length != 32) {
      throw const TronWalletException(
        'A Tron signature needs a 32-byte SHA-256 digest.',
      );
    }
    // Do not use blockchain_utils' TronSigner here: it adds 27 to the
    // recovery id. The Tron protocol expects the raw 0/1 byte, so sign with
    // the secp256k1 ECDSA key directly and append the recovery id unchanged.
    final signingKey = Secp256k1SigningKey.fromBytes(keyBytes: privateKey);
    final (signature, recoveryId) = signingKey.sign(digest: digest);
    if (recoveryId != 0 && recoveryId != 1) {
      throw const TronWalletException(
        'The signing library returned an unexpected recovery id.',
      );
    }
    return [...signature.toBytes(32), recoveryId];
  }
}

class TronTransferPlan {
  const TronTransferPlan({
    required this.txId,
    required this.rawData,
    required this.rawDataHex,
    required this.signature,
    required this.transactionBytes,
    required this.amountSun,
    required this.ownerAddress,
    required this.toAddress,
    required this.ownerAddressHex,
    required this.toAddressHex,
    required this.refBlockBytesHex,
    required this.refBlockHashHex,
    required this.expiration,
    required this.timestamp,
  });

  /// SHA-256 of [rawData], hex encoded. This is the transaction id.
  final String txId;
  final List<int> rawData;
  final String rawDataHex;

  /// 65-byte `r || s || v` signature.
  final List<int> signature;

  /// Serialized `Transaction` protobuf (raw_data + signature).
  final List<int> transactionBytes;
  final BigInt amountSun;
  final String ownerAddress;
  final String toAddress;
  final String ownerAddressHex;
  final String toAddressHex;
  final String refBlockBytesHex;
  final String refBlockHashHex;
  final int expiration;
  final int timestamp;

  String get signatureHex => BytesUtils.toHexString(signature);
  String get transactionHex => BytesUtils.toHexString(transactionBytes);

  /// JSON body accepted by TronGrid's `/wallet/broadcasttransaction`.
  ///
  /// The node validates `raw_data_hex` and the signature; the nested
  /// `raw_data` object is included because TronGrid expects the normal
  /// TronWeb transaction shape.
  Map<String, dynamic> broadcastJson() => {
    'visible': false,
    'txID': txId,
    'raw_data': {
      'contract': [
        {
          'parameter': {
            'value': {
              'owner_address': ownerAddressHex,
              'to_address': toAddressHex,
              'amount': amountSun.toInt(),
            },
            'type_url': TronWallet.tronTransferTypeUrl,
          },
          'type': 'TransferContract',
        },
      ],
      'ref_block_bytes': refBlockBytesHex,
      'ref_block_hash': refBlockHashHex,
      'expiration': expiration,
      'timestamp': timestamp,
    },
    'raw_data_hex': rawDataHex,
    'signature': [signatureHex],
  };
}

class TronWallet {
  TronWallet._();

  static const int sunPerTrx = 1000000;
  static const int coinType = 195;
  static const String tronTransferTypeUrl =
      'type.googleapis.com/protocol.TransferContract';
  static final BigInt maxInt64 = BigInt.parse('9223372036854775807');

  /// Derives the standard Tron account (`m/44'/195'/<account>'/0/<index>`).
  static TronAccount derive({
    required String phrase,
    required TronNetworkSpec network,
    String passphrase = '',
    int account = 0,
    int index = 0,
  }) {
    if (account < 0 || index < 0) {
      throw const TronWalletException(
        'Account and index must be zero or more.',
      );
    }
    try {
      final mnemonic = Mnemonic.fromString(phrase.trim());
      final seed = Bip39SeedGenerator(mnemonic).generate(passphrase);
      return deriveFromSeed(
        seed: seed,
        network: network,
        account: account,
        index: index,
      );
    } on TronWalletException {
      rethrow;
    } catch (error) {
      throw TronWalletException('Could not derive the Tron account: $error');
    }
  }

  static TronAccount deriveFromSeed({
    required List<int> seed,
    required TronNetworkSpec network,
    int account = 0,
    int index = 0,
  }) {
    if (account < 0 || index < 0) {
      throw const TronWalletException(
        'Account and index must be zero or more.',
      );
    }
    try {
      final derived = Bip44.fromSeed(seed, Bip44Coins.tron).purpose.coin
          .account(account)
          .change(Bip44Changes.chainExt)
          .addressIndex(index);
      return _account(
        network: network,
        privateKey: List<int>.from(derived.privateKey.raw),
        publicKey: List<int>.from(derived.publicKey.uncompressed),
        path: "m/44'/195'/$account'/0/$index",
        account: account,
        index: index,
      );
    } on TronWalletException {
      rethrow;
    } catch (error) {
      throw TronWalletException('Could not derive the Tron account: $error');
    }
  }

  static TronAccount fromPrivateKeyBytes({
    required List<int> privateKey,
    required TronNetworkSpec network,
  }) {
    if (privateKey.length != 32) {
      throw const TronWalletException('A Tron private key must be 32 bytes.');
    }
    try {
      final key = Secp256k1PrivateKey.fromBytes(privateKey);
      return _account(
        network: network,
        privateKey: List<int>.from(privateKey),
        publicKey: List<int>.from(key.publicKey.uncompressed),
        path: 'imported-private-key',
        account: 0,
        index: 0,
      );
    } catch (error) {
      throw TronWalletException('Invalid Tron private key: $error');
    }
  }

  /// A raw secp256k1 private key. Accepts 64 hex characters with an optional
  /// `0x` prefix.
  static TronAccount fromPrivateKeyHex({
    required String privateKeyHex,
    required TronNetworkSpec network,
  }) {
    var text = privateKeyHex.trim();
    if (text.startsWith('0x') || text.startsWith('0X')) {
      text = text.substring(2);
    }
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(text)) {
      throw const TronWalletException(
        'A Tron private key must be 64 hexadecimal characters.',
      );
    }
    return fromPrivateKeyBytes(
      privateKey: BytesUtils.fromHexString(text),
      network: network,
    );
  }

  static TronAccount _account({
    required TronNetworkSpec network,
    required List<int> privateKey,
    required List<int> publicKey,
    required String path,
    required int account,
    required int index,
  }) {
    final address = TrxAddrEncoder().encodeKey(publicKey);
    return TronAccount(
      network: network,
      address: address,
      addressHex: addressToHex41(address),
      publicKey: List<int>.unmodifiable(publicKey),
      privateKey: List<int>.unmodifiable(privateKey),
      path: path,
      account: account,
      index: index,
    );
  }

  /// Decodes and validates a base58check Tron address, returning all 21 bytes
  /// including the 0x41 prefix.
  static List<int> decodeAddress(String input) {
    final text = input.trim();
    if (text.isEmpty) {
      throw const TronWalletException('Enter a Tron address.');
    }
    try {
      final decoded = Base58Decoder.checkDecode(text);
      if (decoded.length != 21 || decoded.first != 0x41) {
        throw const TronWalletException(
          'Not a Tron address (expected a 21-byte 0x41 base58check value).',
        );
      }
      return decoded;
    } on TronWalletException {
      rethrow;
    } catch (error) {
      throw TronWalletException('Not a valid Tron address: $error');
    }
  }

  /// Returns the 21-byte hex form (`41...`) used by the Tron HTTP API.
  static String addressToHex41(String input) =>
      BytesUtils.toHexString(decodeAddress(input));

  /// Converts a 21-byte `41...` hex address back to base58check, or null when
  /// the value is malformed. Used only for display of peer addresses.
  static String? addressFromHex41(String input) {
    try {
      final bytes = BytesUtils.fromHexString(input.trim());
      if (bytes.length != 21 || bytes.first != 0x41) return null;
      return Base58Encoder.checkEncode(bytes);
    } catch (_) {
      return null;
    }
  }

  static bool isValidAddress(String input) {
    try {
      decodeAddress(input);
      return true;
    } catch (_) {
      return false;
    }
  }

  static BigInt parseTrx(String value) {
    final text = value.trim().replaceAll(',', '');
    if (!RegExp(r'^\d+(\.\d{0,6})?$').hasMatch(text)) {
      throw const TronWalletException(
        'Enter a TRX amount with at most six decimal places.',
      );
    }
    final parts = text.split('.');
    final whole = BigInt.parse(parts[0]);
    final fraction = parts.length == 1
        ? ''
        : parts[1].padRight(6, '0').substring(0, 6);
    return whole * BigInt.from(sunPerTrx) +
        BigInt.parse(fraction.isEmpty ? '0' : fraction);
  }

  static String formatTrx(BigInt sun) {
    final negative = sun.isNegative;
    final value = negative ? -sun : sun;
    final whole = value ~/ BigInt.from(sunPerTrx);
    final fraction = (value % BigInt.from(sunPerTrx))
        .toString()
        .padLeft(6, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    return '${negative ? '-' : ''}$whole'
        '${fraction.isEmpty ? '' : '.$fraction'}';
  }

  /// Builds and signs a protobuf `TransferContract`. The signature covers
  /// `SHA-256(raw_data)` and is stored as `r || s || v` with `v` being the
  /// raw recovery id (0 or 1).
  ///
  /// The signature is verified locally before it is returned, so a malformed
  /// or incorrectly-recovered signature can never reach the broadcast call.
  static TronTransferPlan buildTransfer({
    required TronAccount from,
    required String to,
    required BigInt amountSun,
    required String refBlockBytesHex,
    required String refBlockHashHex,
    required int expiration,
    required int timestamp,
  }) {
    if (!isValidAddress(to)) {
      throw const TronWalletException('Recipient is not a Tron address.');
    }
    if (amountSun <= BigInt.zero) {
      throw const TronWalletException('Amount must be greater than zero.');
    }
    if (amountSun > maxInt64) {
      throw const TronWalletException('Amount is too large.');
    }
    if (expiration <= 0 || timestamp <= 0) {
      throw const TronWalletException(
        'Tron transaction timestamps must be positive.',
      );
    }
    if (expiration <= timestamp || expiration - timestamp > 86400000) {
      throw const TronWalletException(
        'Tron expiration must be after the timestamp and within 24 hours.',
      );
    }
    final refBytes = _hexField(refBlockBytesHex, 2, 'reference block bytes');
    final refHash = _hexField(refBlockHashHex, 8, 'reference block hash');
    final owner = decodeAddress(from.address);
    final recipient = decodeAddress(to);

    final transfer = _encodeTransferContract(
      owner: owner,
      to: recipient,
      amount: amountSun.toInt(),
    );
    final parameter = _encodeAny(tronTransferTypeUrl, transfer);
    final contract = _encodeContract(parameter);
    final rawData = _encodeRawData(
      refBlockBytes: refBytes,
      refBlockHash: refHash,
      expiration: expiration,
      contract: contract,
      timestamp: timestamp,
    );
    final digest = QuickCrypto.sha256Hash(rawData);
    final signature = from.signDigest(digest);
    verifySignature(from: from, digest: digest, signature: signature);
    final transaction = _encodeTransaction(rawData, signature);
    return TronTransferPlan(
      txId: BytesUtils.toHexString(digest),
      rawData: rawData,
      rawDataHex: BytesUtils.toHexString(rawData),
      signature: signature,
      transactionBytes: transaction,
      amountSun: amountSun,
      ownerAddress: from.address,
      toAddress: to,
      ownerAddressHex: BytesUtils.toHexString(owner),
      toAddressHex: BytesUtils.toHexString(recipient),
      refBlockBytesHex: BytesUtils.toHexString(refBytes),
      refBlockHashHex: BytesUtils.toHexString(refHash),
      expiration: expiration,
      timestamp: timestamp,
    );
  }

  /// Verifies a 65-byte Tron `r || s || v` signature against [from]'s public
  /// key, including the recovery-id check. Throws [TronWalletException] if the
  /// signature is malformed or does not recover to the owner key.
  static void verifySignature({
    required TronAccount from,
    required List<int> digest,
    required List<int> signature,
  }) {
    if (signature.length != 65) {
      throw const TronWalletException(
        'A Tron signature must be exactly 65 bytes.',
      );
    }
    final recoveryId = signature[64];
    if (recoveryId != 0 && recoveryId != 1) {
      throw const TronWalletException(
        'A Tron signature recovery id must be 0 or 1.',
      );
    }
    try {
      final verifier = TronVerifier.fromKeyBytes(from.publicKey);
      if (!verifier.verify(digest, signature.sublist(0, 64))) {
        throw const TronWalletException(
          'The locally produced Tron signature did not verify; nothing was '
          'signed or sent.',
        );
      }
      final signatureObject = ECDSASignature.fromBytes(
        signature.sublist(0, 64),
        Curves.generatorSecp256k1,
      );
      final recovered = signatureObject.recoverPublicKey(
        digest,
        Curves.generatorSecp256k1,
        recoveryId,
      );
      final expected = Secp256k1PublicKey.fromBytes(from.publicKey);
      if (recovered.point != expected.point) {
        throw const TronWalletException(
          'The Tron signature recovery id does not match the owner key; '
          'nothing was signed or sent.',
        );
      }
    } on TronWalletException {
      rethrow;
    } catch (error) {
      throw TronWalletException(
        'The locally produced Tron signature did not verify: $error',
      );
    }
  }

  /// Tron `protocol.TransferContract`:
  /// `bytes owner_address = 1; bytes to_address = 2; int64 amount = 3;`
  static List<int> _encodeTransferContract({
    required List<int> owner,
    required List<int> to,
    required int amount,
  }) {
    final out = <int>[];
    _writeBytes(out, 1, owner);
    _writeBytes(out, 2, to);
    _writeVarintField(out, 3, amount);
    return out;
  }

  /// `google.protobuf.Any { string type_url = 1; bytes value = 2; }`
  static List<int> _encodeAny(String typeUrl, List<int> value) {
    final out = <int>[];
    _writeBytes(out, 1, Uint8List.fromList(typeUrl.codeUnits));
    _writeBytes(out, 2, value);
    return out;
  }

  /// `Transaction.Contract { ContractType type = 1; Any parameter = 2; }`
  static List<int> _encodeContract(List<int> parameter) {
    final out = <int>[];
    _writeVarintField(out, 1, 1); // TransferContract = 1
    _writeBytes(out, 2, parameter);
    return out;
  }

  /// `Transaction.raw` fields used for a TRX transfer:
  /// `ref_block_bytes = 1`, `ref_block_hash = 4`, `expiration = 8`,
  /// `contract = 11`, `timestamp = 14`.
  static List<int> _encodeRawData({
    required List<int> refBlockBytes,
    required List<int> refBlockHash,
    required int expiration,
    required List<int> contract,
    required int timestamp,
  }) {
    final out = <int>[];
    _writeBytes(out, 1, refBlockBytes);
    _writeBytes(out, 4, refBlockHash);
    _writeVarintField(out, 8, expiration);
    _writeBytes(out, 11, contract);
    _writeVarintField(out, 14, timestamp);
    return out;
  }

  /// `Transaction { Raw raw = 1; repeated bytes signature = 2; }`
  static List<int> _encodeTransaction(List<int> rawData, List<int> signature) {
    final out = <int>[];
    _writeBytes(out, 1, rawData);
    _writeBytes(out, 2, signature);
    return out;
  }

  static List<int> _hexField(String value, int byteLength, String label) {
    final text = value.trim().toLowerCase();
    if (!RegExp('^[0-9a-f]{${byteLength * 2}}\$').hasMatch(text)) {
      throw TronWalletException('Invalid $label.');
    }
    return BytesUtils.fromHexString(text);
  }

  static void _writeBytes(List<int> out, int field, List<int> value) {
    out.addAll(_varint((field << 3) | 2));
    out.addAll(_varint(value.length));
    out.addAll(value);
  }

  static void _writeVarintField(List<int> out, int field, int value) {
    out.addAll(_varint(field << 3));
    out.addAll(_varint(value));
  }

  static List<int> _varint(int value) {
    if (value < 0) {
      throw const TronWalletException(
        'Protobuf varints in a Tron transfer must not be negative.',
      );
    }
    final out = <int>[];
    var remaining = value;
    while (true) {
      final byte = remaining & 0x7f;
      remaining >>= 7;
      if (remaining == 0) {
        out.add(byte);
        break;
      }
      out.add(byte | 0x80);
    }
    return out;
  }
}
