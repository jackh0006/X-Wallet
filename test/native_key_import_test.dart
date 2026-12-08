import 'package:bnb_wallet_gui/screens/wallet_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final keyOne = '${'0' * 63}1';
  const keyOneHex =
      '0x0000000000000000000000000000000000000000000000000000000000000001';
  // Compressed mainnet WIF for the secp256k1 scalar 1.
  const keyOneWif = 'KwDiBf89QgGbjEhKnhXJuH7LrciVrZi3qYjgd9M7rFU73sVHnoWn';

  test('private key import accepts 0x hex, bare hex and WIF', () {
    expect(normalizeImportedPrivateKey(keyOneHex), keyOneHex);
    expect(normalizeImportedPrivateKey(keyOne), keyOneHex);
    expect(normalizeImportedPrivateKey('  $keyOne  '), keyOneHex);
    expect(normalizeImportedPrivateKey(keyOneWif), keyOneHex);
  });

  test('private key import rejects malformed values', () {
    expect(normalizeImportedPrivateKey(''), isNull);
    expect(normalizeImportedPrivateKey('0x1234'), isNull);
    expect(normalizeImportedPrivateKey('not a key'), isNull);
    expect(normalizeImportedPrivateKey('z' * 64), isNull);
  });
}
