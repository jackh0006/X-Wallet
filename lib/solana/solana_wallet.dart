import 'dart:convert';
import 'dart:typed_data';

import 'package:blockchain_utils/blockchain_utils.dart';

enum SolanaNetwork { mainnet, devnet }

class SolanaNetworkSpec {
  const SolanaNetworkSpec({
    required this.network,
    required this.name,
    required this.rpcUrl,
    required this.explorerBase,
    required this.isTestnet,
  });

  final SolanaNetwork network;
  final String name;
  final String rpcUrl;
  final String explorerBase;
  final bool isTestnet;

  String get key =>
      network == SolanaNetwork.mainnet ? 'solana-mainnet' : 'solana-devnet';
  String get nativeSymbol => 'SOL';
  String get addressLabel =>
      isTestnet ? 'Solana devnet address' : 'Solana address';

  String explorerAccount(String address) =>
      '$explorerBase/address/$address${isTestnet ? '?cluster=devnet' : ''}';
  String explorerTx(String signature) =>
      '$explorerBase/tx/$signature${isTestnet ? '?cluster=devnet' : ''}';

  SolanaNetworkSpec copyWith({String? rpcUrl, String? explorerBase}) =>
      SolanaNetworkSpec(
        network: network,
        name: name,
        rpcUrl: rpcUrl ?? this.rpcUrl,
        explorerBase: explorerBase ?? this.explorerBase,
        isTestnet: isTestnet,
      );
}

class SolanaNetworks {
  SolanaNetworks._();

  static const mainnet = SolanaNetworkSpec(
    network: SolanaNetwork.mainnet,
    name: 'Solana',
    rpcUrl: 'https://api.mainnet-beta.solana.com',
    explorerBase: 'https://explorer.solana.com',
    isTestnet: false,
  );

  static const devnet = SolanaNetworkSpec(
    network: SolanaNetwork.devnet,
    name: 'Solana Devnet',
    rpcUrl: 'https://api.devnet.solana.com',
    explorerBase: 'https://explorer.solana.com',
    isTestnet: true,
  );

  static SolanaNetworkSpec spec(SolanaNetwork network) =>
      network == SolanaNetwork.mainnet ? mainnet : devnet;
}

class SolanaWalletException implements Exception {
  const SolanaWalletException(this.message);
  final String message;
  @override
  String toString() => message;
}

class SolanaAccount {
  const SolanaAccount({
    required this.network,
    required this.address,
    required this.publicKey,
    required this.privateKey,
    required this.path,
    required this.account,
    required this.index,
  });

  final SolanaNetworkSpec network;
  final String address;
  final List<int> publicKey;
  final List<int> privateKey;
  final String path;
  final int account;
  final int index;

  List<int> sign(List<int> message) =>
      Ed25519Signer.fromKeyBytes(privateKey).sign(message);
}

class SolanaTransferPlan {
  const SolanaTransferPlan({
    required this.base64Transaction,
    required this.signature,
    required this.message,
    required this.blockhash,
    required this.lamports,
  });

  final String base64Transaction;
  final String signature;
  final List<int> message;
  final String blockhash;
  final BigInt lamports;
}

class SolanaWallet {
  SolanaWallet._();

  static const systemProgramId = '11111111111111111111111111111111';
  static const lamportsPerSol = 1000000000;

  static SolanaAccount derive({
    required String phrase,
    required SolanaNetworkSpec network,
    String passphrase = '',
    int account = 0,
    int index = 0,
  }) {
    if (account < 0 || index < 0) {
      throw const SolanaWalletException(
        'Account and index must be zero or more.',
      );
    }
    try {
      final mnemonic = Mnemonic.fromString(phrase.trim());
      final seed = Bip39SeedGenerator(mnemonic).generate(passphrase);
      final root = Bip32Slip10Ed25519.fromSeed(seed);
      final path = "m/44'/501'/$account'/$index'";
      final derived = root.derivePath(path);
      final privateKey = List<int>.from(derived.privateKey.raw);
      final publicKey = List<int>.from(derived.publicKey.compressed);
      return _account(
        network: network,
        privateKey: privateKey,
        publicKey: publicKey,
        path: path,
        account: account,
        index: index,
      );
    } on SolanaWalletException {
      rethrow;
    } catch (error) {
      throw SolanaWalletException(
        'Could not derive the Solana account: $error',
      );
    }
  }

  static SolanaAccount fromPrivateKeyBytes({
    required List<int> privateKey,
    required SolanaNetworkSpec network,
  }) {
    if (privateKey.length != 32) {
      throw const SolanaWalletException(
        'A Solana private key must be 32 bytes.',
      );
    }
    try {
      final key = Ed25519PrivateKey.fromBytes(privateKey);
      final publicKey = List<int>.from(key.publicKey.compressed);
      return _account(
        network: network,
        privateKey: privateKey,
        publicKey: publicKey,
        path: 'imported-private-key',
        account: 0,
        index: 0,
      );
    } catch (error) {
      throw SolanaWalletException('Invalid Solana private key: $error');
    }
  }

  static SolanaAccount fromPrivateKeyHex({
    required String privateKeyHex,
    required SolanaNetworkSpec network,
  }) {
    var text = privateKeyHex.trim();
    if (text.startsWith('0x') || text.startsWith('0X')) {
      text = text.substring(2);
    }
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(text)) {
      throw const SolanaWalletException(
        'A Solana private key must be 64 hexadecimal characters.',
      );
    }
    return fromPrivateKeyBytes(
      privateKey: BytesUtils.fromHexString(text),
      network: network,
    );
  }

  static SolanaAccount _account({
    required SolanaNetworkSpec network,
    required List<int> privateKey,
    required List<int> publicKey,
    required String path,
    required int account,
    required int index,
  }) {
    final address = SolAddrEncoder().encodeKey(publicKey);
    return SolanaAccount(
      network: network,
      address: address,
      publicKey: publicKey,
      privateKey: privateKey,
      path: path,
      account: account,
      index: index,
    );
  }

  static bool isValidAddress(String input) {
    try {
      final decoded = Base58Decoder.decode(input.trim());
      return decoded.length == 32;
    } catch (_) {
      return false;
    }
  }

  static BigInt parseSol(String value) {
    final text = value.trim().replaceAll(',', '');
    if (!RegExp(r'^\d+(\.\d{0,9})?$').hasMatch(text)) {
      throw const SolanaWalletException(
        'Enter a SOL amount with at most nine decimal places.',
      );
    }
    final parts = text.split('.');
    final whole = BigInt.parse(parts[0]);
    final fraction = parts.length == 1
        ? ''
        : parts[1].padRight(9, '0').substring(0, 9);
    return whole * BigInt.from(lamportsPerSol) +
        BigInt.parse(fraction.isEmpty ? '0' : fraction);
  }

  static String formatSol(BigInt lamports) {
    final value = lamports.abs();
    final whole = value ~/ BigInt.from(lamportsPerSol);
    final fraction = (value % BigInt.from(lamportsPerSol))
        .toString()
        .padLeft(9, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    return '${lamports.isNegative ? '-' : ''}$whole'
        '${fraction.isEmpty ? '' : '.$fraction'}';
  }

  /// Builds and signs a legacy SPL Token transfer. Both token accounts must
  /// already exist; this build deliberately does not create an Associated
  /// Token Account without an independently verified PDA vector.
  static SolanaTransferPlan buildTokenTransfer({
    required SolanaAccount from,
    required String sourceTokenAccount,
    required String destinationTokenAccount,
    required BigInt amount,
    required String blockhash,
  }) {
    if (!isValidAddress(sourceTokenAccount) ||
        !isValidAddress(destinationTokenAccount)) {
      throw const SolanaWalletException('Invalid SPL token account.');
    }
    if (amount <= BigInt.zero) {
      throw const SolanaWalletException('Amount must be greater than zero.');
    }
    final blockhashBytes = Base58Decoder.decode(blockhash.trim());
    if (blockhashBytes.length != 32) {
      throw const SolanaWalletException('Invalid recent blockhash.');
    }
    final fromKey = from.publicKey.length == 33
        ? from.publicKey.sublist(1)
        : from.publicKey;
    final sourceKey = Base58Decoder.decode(sourceTokenAccount.trim());
    final destinationKey = Base58Decoder.decode(destinationTokenAccount.trim());
    final tokenProgram = Base58Decoder.decode(
      'TokenkegQfeZyiNwAJbNbGKPFXCWuBvf9Ss623VQ5DA',
    );
    final message = <int>[
      1,
      0,
      1,
      ..._compact(4),
      ...fromKey,
      ...sourceKey,
      ...destinationKey,
      ...tokenProgram,
      ...blockhashBytes,
      ..._compact(1),
      3,
      ..._compact(3),
      1,
      2,
      0,
      ..._compact(9),
      3,
      ..._u64(amount),
    ];
    final signature = from.sign(message);
    final transaction = <int>[..._compact(1), ...signature, ...message];
    return SolanaTransferPlan(
      base64Transaction: base64Encode(transaction),
      signature: Base58Encoder.encode(signature),
      message: message,
      blockhash: blockhash,
      lamports: amount,
    );
  }

  /// Builds and signs a legacy Solana SystemProgram transfer. The message is
  /// byte-for-byte the standard layout: header, account keys, blockhash and one
  /// instruction. No external transaction library is involved.
  static SolanaTransferPlan buildTransfer({
    required SolanaAccount from,
    required String to,
    required BigInt lamports,
    required String blockhash,
  }) {
    if (!isValidAddress(to)) {
      throw const SolanaWalletException('Recipient is not a Solana address.');
    }
    if (lamports <= BigInt.zero) {
      throw const SolanaWalletException('Amount must be greater than zero.');
    }
    if (lamports > BigInt.parse('18446744073709551615')) {
      throw const SolanaWalletException('Amount is too large.');
    }
    final toKey = Base58Decoder.decode(to.trim());
    final blockhashBytes = Base58Decoder.decode(blockhash.trim());
    if (blockhashBytes.length != 32) {
      throw const SolanaWalletException('Invalid recent blockhash.');
    }
    final fromKey = from.publicKey.length == 33
        ? from.publicKey.sublist(1)
        : from.publicKey;
    final systemKey = List<int>.filled(32, 0);
    final message = <int>[
      1, // one required signature
      0, // no read-only signed accounts
      1, // system program is read-only unsigned
      ..._compact(3), // from, to, system program
    ];
    message
      ..addAll(fromKey)
      ..addAll(toKey)
      ..addAll(systemKey)
      ..addAll(blockhashBytes)
      ..addAll(_compact(1)) // one instruction
      ..add(2) // system program index
      ..addAll(_compact(2)) // two instruction accounts
      ..add(0)
      ..add(1)
      ..addAll(_compact(12)) // u32 instruction + u64 lamports
      ..addAll(_u32(2))
      ..addAll(_u64(lamports));
    final signature = from.sign(message);
    final transaction = <int>[..._compact(1), ...signature, ...message];
    return SolanaTransferPlan(
      base64Transaction: base64Encode(transaction),
      signature: Base58Encoder.encode(signature),
      message: message,
      blockhash: blockhash,
      lamports: lamports,
    );
  }

  static List<int> _compact(int value) {
    final out = <int>[];
    var remaining = value;
    while (true) {
      var byte = remaining & 0x7f;
      remaining >>= 7;
      if (remaining == 0) {
        out.add(byte);
        break;
      }
      out.add(byte | 0x80);
    }
    return out;
  }

  static List<int> _u32(int value) {
    final data = ByteData(4)..setUint32(0, value, Endian.little);
    return data.buffer.asUint8List();
  }

  static List<int> _u64(BigInt value) {
    final data = ByteData(8);
    data.setUint64(0, value.toInt(), Endian.little);
    return data.buffer.asUint8List();
  }
}
