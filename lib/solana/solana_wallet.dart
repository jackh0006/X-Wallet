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
    this.createdAta = false,
  });

  final String base64Transaction;
  final String signature;
  final List<int> message;
  final String blockhash;
  final BigInt lamports;
  final bool createdAta;
}

class SolanaPda {
  const SolanaPda({
    required this.address,
    required this.bump,
    required this.hash,
  });

  final String address;
  final int bump;
  final List<int> hash;
}

class SolanaWallet {
  SolanaWallet._();

  static const systemProgramId = '11111111111111111111111111111111';
  static const tokenProgramId = 'TokenkegQfeZyiNwAJbNbGKPFXCWuBvf9Ss623VQ5DA';
  static const associatedTokenProgramId =
      'ATokenGPvbdGVxr1b2hvZbsiqW5xWH25efTNsLJA8knL';
  static const lamportsPerSol = 1000000000;
  static const int transactionFeeLamports = 5000;

  static final BigInt _ed25519P = (BigInt.one << 255) - BigInt.from(19);
  static final BigInt _ed25519D = () {
    final p = _ed25519P;
    final inv = BigInt.from(121666).modInverse(p);
    return ((-BigInt.from(121665) * inv) % p + p) % p;
  }();
  static final BigInt _ed25519SqrtMinusOne = BigInt.from(2)
      .modPow((_ed25519P - BigInt.one) >> 2, _ed25519P);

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

  /// Solana `findProgramAddress`: SHA-256(seeds || bump || programId ||
  /// "ProgramDerivedAddress"), accepting the first hash that is not a valid
  /// ed25519 curve point, starting at bump 255.
  static SolanaPda findProgramAddress({
    required List<List<int>> seeds,
    required String programId,
  }) {
    final program = Base58Decoder.decode(programId.trim());
    if (program.length != 32) {
      throw const SolanaWalletException('Invalid PDA program id.');
    }
    final flatSeeds = <int>[];
    for (final seed in seeds) {
      if (seed.length > 32) {
        throw const SolanaWalletException(
          'A PDA seed is longer than 32 bytes.',
        );
      }
      flatSeeds.addAll(seed);
    }
    final marker = utf8.encode('ProgramDerivedAddress');
    for (var bump = 255; bump >= 0; bump--) {
      final hash = QuickCrypto.sha256Hash([
        ...flatSeeds,
        bump,
        ...program,
        ...marker,
      ]);
      if (!isOnCurve(hash)) {
        return SolanaPda(
          address: Base58Encoder.encode(hash),
          bump: bump,
          hash: hash,
        );
      }
    }
    throw const SolanaWalletException('No off-curve PDA bump found.');
  }

  /// Standard Associated Token Account address:
  /// `findProgramAddress([owner, tokenProgram, mint], ATA program)`.
  static SolanaPda associatedTokenAddress({
    required String owner,
    required String mint,
    String? tokenProgram,
  }) {
    final ownerBytes = Base58Decoder.decode(owner.trim());
    final mintBytes = Base58Decoder.decode(mint.trim());
    final tokenProgramBytes = Base58Decoder.decode(
      (tokenProgram ?? tokenProgramId).trim(),
    );
    if (ownerBytes.length != 32 ||
        mintBytes.length != 32 ||
        tokenProgramBytes.length != 32) {
      throw const SolanaWalletException(
        'ATA owner, mint and token program must be 32-byte addresses.',
      );
    }
    return findProgramAddress(
      seeds: [ownerBytes, tokenProgramBytes, mintBytes],
      programId: associatedTokenProgramId,
    );
  }

  /// Ed25519 compressed-point validity check used by Solana PDA derivation.
  /// A point is on-curve when its compressed little-endian y is canonical and
  /// `x^2 = (y^2 - 1) / (d*y^2 + 1)` has a square root modulo 2^255 - 19.
  static bool isOnCurve(List<int> compressed) {
    if (compressed.length != 32) return false;
    final sign = (compressed[31] & 0x80) != 0;
    final yBytes = List<int>.from(compressed);
    yBytes[31] &= 0x7f;
    final y = _fromLittleEndian(yBytes);
    if (y >= _ed25519P) return false;
    final y2 = (y * y) % _ed25519P;
    final u = (y2 - BigInt.one) % _ed25519P;
    final v = (_ed25519D * y2 + BigInt.one) % _ed25519P;
    if (v == BigInt.zero) return false;
    final x2 = (u * v.modInverse(_ed25519P)) % _ed25519P;
    if (x2 == BigInt.zero) return !sign;
    var x = x2.modPow((_ed25519P + BigInt.from(3)) >> 3, _ed25519P);
    if ((x * x) % _ed25519P != x2) {
      x = (x * _ed25519SqrtMinusOne) % _ed25519P;
      if ((x * x) % _ed25519P != x2) return false;
    }
    return !(x == BigInt.zero && sign);
  }

  static BigInt tokenSendSolCost({
    required BigInt rentLamports,
    bool createAta = true,
  }) =>
      BigInt.from(transactionFeeLamports) +
      (createAta ? rentLamports : BigInt.zero);

  static bool canPayTokenSend({
    required BigInt solBalance,
    required BigInt rentLamports,
    bool createAta = true,
  }) =>
      solBalance >=
      tokenSendSolCost(rentLamports: rentLamports, createAta: createAta);

  static BigInt _fromLittleEndian(List<int> bytes) {
    var value = BigInt.zero;
    for (var i = bytes.length - 1; i >= 0; i--) {
      value = (value << 8) | BigInt.from(bytes[i]);
    }
    return value;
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

  /// Builds and signs a legacy SPL Token transfer. When
  /// [createDestinationAta] is true, a `createIdempotent` Associated Token
  /// Account instruction is prepended and [destinationTokenAccount] must be
  /// the exact ATA derived from [destinationOwner] and [mint].
  static SolanaTransferPlan buildTokenTransfer({
    required SolanaAccount from,
    required String sourceTokenAccount,
    required String destinationTokenAccount,
    required BigInt amount,
    required String blockhash,
    String? destinationOwner,
    String? mint,
    bool createDestinationAta = false,
  }) {
    if (!isValidAddress(sourceTokenAccount) ||
        !isValidAddress(destinationTokenAccount)) {
      throw const SolanaWalletException('Invalid SPL token account.');
    }
    if (sourceTokenAccount.trim() == destinationTokenAccount.trim()) {
      throw const SolanaWalletException(
        'Source and destination token accounts are the same.',
      );
    }
    if (amount <= BigInt.zero) {
      throw const SolanaWalletException('Amount must be greater than zero.');
    }
    if (amount > BigInt.parse('18446744073709551615')) {
      throw const SolanaWalletException('Token amount is too large.');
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
    final tokenProgramKey = Base58Decoder.decode(tokenProgramId);
    final List<int> message;
    if (createDestinationAta) {
      final ownerText = destinationOwner?.trim() ?? '';
      final mintText = mint?.trim() ?? '';
      if (!isValidAddress(ownerText) || !isValidAddress(mintText)) {
        throw const SolanaWalletException(
          'ATA creation needs a valid destination owner and mint.',
        );
      }
      final ata = associatedTokenAddress(owner: ownerText, mint: mintText);
      if (ata.address != destinationTokenAccount.trim()) {
        throw const SolanaWalletException(
          'Destination token account is not the derived ATA.',
        );
      }
      final ownerKey = Base58Decoder.decode(ownerText);
      final mintKey = Base58Decoder.decode(mintText);
      final ataProgramKey = Base58Decoder.decode(associatedTokenProgramId);
      final systemKey = List<int>.filled(32, 0);
      final keys = <List<int>>[
        fromKey,
        destinationKey,
        sourceKey,
        ataProgramKey,
        ownerKey,
        mintKey,
        systemKey,
        tokenProgramKey,
      ];
      message = <int>[
        1,
        0,
        5,
        ..._compact(keys.length),
        for (final key in keys) ...key,
        ...blockhashBytes,
        ..._compact(2),
        3, // Associated Token Account program
        ..._compact(6),
        0, // payer (sender)
        1, // destination ATA
        4, // allocated owner
        5, // mint
        6, // system program
        7, // token program
        ..._compact(1),
        1, // CreateIdempotent
        7, // SPL Token program
        ..._compact(3),
        2, // source token account
        1, // destination ATA
        0, // owner (sender)
        ..._compact(9),
        3, // Transfer
        ..._u64(amount),
      ];
    } else {
      final keys = <List<int>>[
        fromKey,
        sourceKey,
        destinationKey,
        tokenProgramKey,
      ];
      message = <int>[
        1,
        0,
        1,
        ..._compact(keys.length),
        for (final key in keys) ...key,
        ...blockhashBytes,
        ..._compact(1),
        3, // SPL Token program
        ..._compact(3),
        1, // source token account
        2, // destination token account
        0, // owner (sender)
        ..._compact(9),
        3, // Transfer
        ..._u64(amount),
      ];
    }
    final signature = from.sign(message);
    if (!Ed25519Verifier.fromKeyBytes(fromKey).verify(message, signature)) {
      throw const SolanaWalletException(
        'The locally produced Solana token signature did not verify; nothing '
        'was signed or sent.',
      );
    }
    final transaction = <int>[..._compact(1), ...signature, ...message];
    return SolanaTransferPlan(
      base64Transaction: base64Encode(transaction),
      signature: Base58Encoder.encode(signature),
      message: message,
      blockhash: blockhash,
      lamports: amount,
      createdAta: createDestinationAta,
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
    var remaining = value;
    for (var i = 0; i < 8; i++) {
      data.setUint8(i, (remaining & BigInt.from(0xff)).toInt());
      remaining >>= 8;
    }
    return data.buffer.asUint8List();
  }
}
