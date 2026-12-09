import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart';

import 'solana_wallet.dart';

/// Parsed Solana v0 message header.
class SolanaMessageHeader {
  const SolanaMessageHeader({
    required this.requiredSignatures,
    required this.readonlySigned,
    required this.readonlyUnsigned,
  });

  final int requiredSignatures;
  final int readonlySigned;
  final int readonlyUnsigned;

  @override
  String toString() =>
      'required=$requiredSignatures readonlySigned=$readonlySigned '
      'readonlyUnsigned=$readonlyUnsigned';
}

/// One compiled instruction in a Solana message.
class SolanaCompiledInstruction {
  const SolanaCompiledInstruction({
    required this.programIdIndex,
    required this.accountKeyIndexes,
    required this.data,
  });

  final int programIdIndex;
  final List<int> accountKeyIndexes;
  final List<int> data;
}

/// One address-table lookup in a Solana v0 message.
class SolanaAddressTableLookup {
  const SolanaAddressTableLookup({
    required this.accountKey,
    required this.writableIndexes,
    required this.readonlyIndexes,
  });

  final List<int> accountKey;
  final List<int> writableIndexes;
  final List<int> readonlyIndexes;

  String get accountKeyAddress => Base58Encoder.encode(accountKey);

  int get addressCount => writableIndexes.length + readonlyIndexes.length;
}

/// A versioned Solana transaction parsed without re-serializing its message.
///
/// The exact `messageBytes` slice, including the v0 version prefix, is what the
/// wallet signs. Signing the original bytes avoids any parser/serializer drift
/// with the Jupiter-built transaction.
class SolanaVersionedTransaction {
  const SolanaVersionedTransaction({
    required this.bytes,
    required this.signatureCount,
    required this.signatureStart,
    required this.messageStart,
    required this.signatures,
    required this.version,
    required this.header,
    required this.staticAccountKeys,
    required this.recentBlockhash,
    required this.instructions,
    required this.addressTableLookups,
    required this.messageBytes,
  });

  final List<int> bytes;
  final int signatureCount;

  /// Offset of the first 64-byte signature slot.
  final int signatureStart;

  /// Offset of the first message byte (the v0 version prefix).
  final int messageStart;
  final List<List<int>> signatures;
  final int version;
  final SolanaMessageHeader header;
  final List<List<int>> staticAccountKeys;
  final List<int> recentBlockhash;
  final List<SolanaCompiledInstruction> instructions;
  final List<SolanaAddressTableLookup> addressTableLookups;
  final List<int> messageBytes;

  String get feePayerAddress => Base58Encoder.encode(staticAccountKeys.first);
  String get blockhash => Base58Encoder.encode(recentBlockhash);

  bool get isUnsigned =>
      signatures.every((signature) => signature.every((byte) => byte == 0));

  int get totalAccountKeys =>
      staticAccountKeys.length +
      addressTableLookups.fold<int>(
        0,
        (sum, lookup) => sum + lookup.addressCount,
      );

  static SolanaVersionedTransaction parse(String base64Transaction) {
    late final List<int> bytes;
    try {
      bytes = base64Decode(base64Transaction.trim());
    } catch (_) {
      throw const SolanaWalletException(
        'Jupiter returned a transaction that is not valid base64.',
      );
    }
    final reader = _Reader(bytes);
    final signatureCount = reader.readCompactU16('signature count');
    if (signatureCount < 1 || signatureCount > 256) {
      throw const SolanaWalletException(
        'Invalid Solana transaction signature count.',
      );
    }
    final signatureStart = reader.offset;
    final signatures = <List<int>>[];
    for (var i = 0; i < signatureCount; i++) {
      signatures.add(reader.readBytes(64, 'signature $i'));
    }
    final messageStart = reader.offset;
    final versionByte = reader.readU8('message version');
    if ((versionByte & 0x80) == 0) {
      throw const SolanaWalletException(
        'Jupiter returned a legacy Solana message; only v0 versioned '
        'transactions are enabled.',
      );
    }
    final version = versionByte & 0x7f;
    if (version != 0) {
      throw SolanaWalletException(
        'Unsupported Solana message version $version.',
      );
    }
    final header = SolanaMessageHeader(
      requiredSignatures: reader.readU8('required signatures'),
      readonlySigned: reader.readU8('readonly signed accounts'),
      readonlyUnsigned: reader.readU8('readonly unsigned accounts'),
    );
    if (header.requiredSignatures < 1 ||
        header.requiredSignatures != signatureCount) {
      throw const SolanaWalletException(
        'Solana message signature header does not match the signature count.',
      );
    }
    if (header.readonlySigned > header.requiredSignatures) {
      throw const SolanaWalletException(
        'Solana message has more read-only signers than signers.',
      );
    }
    final staticCount = reader.readCompactU16('static account key count');
    if (staticCount < header.requiredSignatures || staticCount > 256) {
      throw const SolanaWalletException(
        'Invalid Solana static account key count.',
      );
    }
    if (header.readonlyUnsigned > staticCount - header.requiredSignatures) {
      throw const SolanaWalletException(
        'Solana message has more read-only unsigned keys than static keys.',
      );
    }
    final staticAccountKeys = <List<int>>[];
    for (var i = 0; i < staticCount; i++) {
      staticAccountKeys.add(reader.readBytes(32, 'static account key $i'));
    }
    final recentBlockhash = reader.readBytes(32, 'recent blockhash');
    if (recentBlockhash.every((byte) => byte == 0)) {
      throw const SolanaWalletException(
        'Jupiter returned a transaction with a zero recent blockhash.',
      );
    }
    final instructionCount = reader.readCompactU16('instruction count');
    final instructions = <SolanaCompiledInstruction>[];
    for (var i = 0; i < instructionCount; i++) {
      final programIdIndex = reader.readU8('instruction $i program id');
      final accountCount = reader.readCompactU16(
        'instruction $i account count',
      );
      final accountIndexes = reader.readBytes(
        accountCount,
        'instruction $i accounts',
      );
      final dataLength = reader.readCompactU16('instruction $i data length');
      final data = reader.readBytes(dataLength, 'instruction $i data');
      instructions.add(
        SolanaCompiledInstruction(
          programIdIndex: programIdIndex,
          accountKeyIndexes: accountIndexes,
          data: data,
        ),
      );
    }
    final lookupCount = reader.readCompactU16('address table lookup count');
    final lookups = <SolanaAddressTableLookup>[];
    for (var i = 0; i < lookupCount; i++) {
      final accountKey = reader.readBytes(32, 'lookup $i table key');
      final writableCount = reader.readCompactU16('lookup $i writable count');
      final writableIndexes = reader.readBytes(
        writableCount,
        'lookup $i writable indexes',
      );
      final readonlyCount = reader.readCompactU16('lookup $i readonly count');
      final readonlyIndexes = reader.readBytes(
        readonlyCount,
        'lookup $i readonly indexes',
      );
      lookups.add(
        SolanaAddressTableLookup(
          accountKey: accountKey,
          writableIndexes: writableIndexes,
          readonlyIndexes: readonlyIndexes,
        ),
      );
    }
    if (reader.offset != bytes.length) {
      throw const SolanaWalletException(
        'Solana transaction has trailing bytes after the message.',
      );
    }
    final loadedCount = lookups.fold<int>(
      0,
      (sum, lookup) => sum + lookup.addressCount,
    );
    final totalAccounts = staticAccountKeys.length + loadedCount;
    if (totalAccounts > 256) {
      throw const SolanaWalletException(
        'Solana transaction has more than 256 account keys.',
      );
    }
    for (final instruction in instructions) {
      if (instruction.programIdIndex >= totalAccounts) {
        throw const SolanaWalletException(
          'Solana instruction program id index is out of range.',
        );
      }
      for (final index in instruction.accountKeyIndexes) {
        if (index >= totalAccounts) {
          throw const SolanaWalletException(
            'Solana instruction account index is out of range.',
          );
        }
      }
    }
    return SolanaVersionedTransaction(
      bytes: bytes,
      signatureCount: signatureCount,
      signatureStart: signatureStart,
      messageStart: messageStart,
      signatures: signatures,
      version: version,
      header: header,
      staticAccountKeys: staticAccountKeys,
      recentBlockhash: recentBlockhash,
      instructions: instructions,
      addressTableLookups: lookups,
      messageBytes: bytes.sublist(messageStart),
    );
  }

  /// Signs the fee-payer slot of this single-signer v0 transaction.
  ///
  /// The transaction must be unsigned, the fee payer must be [account], and
  /// the signature is verified locally before the re-encoded transaction is
  /// returned.
  SolanaSignedVersionedTransaction signForFeePayer({
    required SolanaAccount account,
  }) {
    final publicKey = _publicKeyBytes(account);
    if (Base58Encoder.encode(publicKey) != account.address) {
      throw const SolanaWalletException(
        'The signing account does not match the Solana public key.',
      );
    }
    if (signatureCount != 1 || header.requiredSignatures != 1) {
      throw const SolanaWalletException(
        'The Jupiter transaction does not have exactly one required signer.',
      );
    }
    if (instructions.isEmpty) {
      throw const SolanaWalletException(
        'The Jupiter transaction has no instructions.',
      );
    }
    if (!isUnsigned) {
      throw const SolanaWalletException(
        'The Jupiter transaction is already signed; refusing to sign again.',
      );
    }
    if (!_listEquals(staticAccountKeys.first, publicKey)) {
      throw const SolanaWalletException(
        'The Jupiter transaction fee payer is not this wallet.',
      );
    }
    if (staticAccountKeys.length < header.requiredSignatures) {
      throw const SolanaWalletException(
        'The Jupiter transaction has too few static account keys.',
      );
    }
    final signature = account.sign(messageBytes);
    if (signature.length != 64) {
      throw const SolanaWalletException(
        'The Solana signer returned an invalid signature length.',
      );
    }
    if (!Ed25519Verifier.fromKeyBytes(publicKey)
        .verify(messageBytes, signature)) {
      throw const SolanaWalletException(
        'The locally produced Solana v0 signature did not verify; nothing '
        'was signed or sent.',
      );
    }
    final signedBytes = List<int>.from(bytes);
    signedBytes.setRange(signatureStart, signatureStart + 64, signature);
    return SolanaSignedVersionedTransaction(
      base64Transaction: base64Encode(signedBytes),
      signature: Base58Encoder.encode(signature),
      signatureBytes: signature,
      message: messageBytes,
      transactionBytes: signedBytes,
    );
  }

  /// Verifies the fee-payer signature against the exact parsed message bytes.
  bool verifyFeePayerSignature({required List<int> publicKey}) {
    final key = publicKey.length == 33 ? publicKey.sublist(1) : publicKey;
    if (key.length != 32 || signatures.isEmpty) return false;
    return Ed25519Verifier.fromKeyBytes(key)
        .verify(messageBytes, signatures.first);
  }

  static List<int> _publicKeyBytes(SolanaAccount account) {
    final publicKey = account.publicKey;
    if (publicKey.length == 32) return publicKey;
    if (publicKey.length == 33) return publicKey.sublist(1);
    throw const SolanaWalletException(
      'The Solana account public key must be 32 bytes.',
    );
  }

  static bool _listEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class SolanaSignedVersionedTransaction {
  const SolanaSignedVersionedTransaction({
    required this.base64Transaction,
    required this.signature,
    required this.signatureBytes,
    required this.message,
    required this.transactionBytes,
  });

  final String base64Transaction;
  final String signature;
  final List<int> signatureBytes;
  final List<int> message;
  final List<int> transactionBytes;
}

class _Reader {
  _Reader(this.bytes);

  final List<int> bytes;
  int offset = 0;

  int readU8(String field) {
    if (offset >= bytes.length) {
      throw SolanaWalletException('Solana transaction ended before $field.');
    }
    return bytes[offset++];
  }

  int readCompactU16(String field) {
    var value = 0;
    for (var i = 0; i < 3; i++) {
      final byte = readU8(field);
      value |= (byte & 0x7f) << (7 * i);
      if ((byte & 0x80) == 0) {
        if (value > 0xffff) {
          throw SolanaWalletException('$field is too large.');
        }
        return value;
      }
    }
    throw SolanaWalletException('$field uses an invalid compact-u16.');
  }

  List<int> readBytes(int count, String field) {
    if (count < 0 || offset + count > bytes.length) {
      throw SolanaWalletException('Solana transaction ended inside $field.');
    }
    final out = bytes.sublist(offset, offset + count);
    offset += count;
    return out;
  }
}
