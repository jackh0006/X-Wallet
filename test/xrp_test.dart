import 'package:blockchain_utils/blockchain_utils.dart' show BytesUtils;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xrpl_dart/xrpl_dart.dart';

import 'package:bnb_wallet_gui/app_state.dart';
import 'package:bnb_wallet_gui/screens/xrp_page.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:bnb_wallet_gui/xrp/xrp_wallet.dart';

const _phrase =
    'spawn have inflict celery market settle expand foil scrub august valid cactus';

void main() {
  testWidgets('XRP page explains when no recovery phrase is available', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    AppStorage.resetPreferencesForTest();
    await AppStorage.init();
    appState.lockForTest();
    await tester.pumpWidget(const MaterialApp(home: XrpPage()));
    await tester.pump();
    expect(find.text('Recovery phrase required'), findsOneWidget);
  });

  test('standard BIP44 XRP path derives a deterministic account', () {
    final account = XrpWallet.derive(
      phrase: _phrase,
      network: XrpNetworks.mainnet,
    );
    expect(account.path, "m/44'/144'/0'/0/0");
    expect(account.address, 'rp1TND7By8vNj9i4JKRBwQxRNAmvcpmpBX');
    expect(account.xAddress, startsWith('X'));
    expect(account.publicKeyHex, startsWith('02'));
    expect(
      XrpWallet.derive(phrase: _phrase, network: XrpNetworks.testnet).xAddress,
      startsWith('T'),
    );
  });

  test('a BIP39 passphrase changes the derived account', () {
    final plain = XrpWallet.derive(
      phrase: _phrase,
      network: XrpNetworks.mainnet,
    );
    final withPass = XrpWallet.derive(
      phrase: _phrase,
      passphrase: 'correct horse battery staple',
      network: XrpNetworks.mainnet,
    );
    expect(withPass.address, isNot(plain.address));
  });

  test('the xrpl_dart secp256k1 address vector is preserved', () {
    final key = XRPPrivateKey.fromEntropy(
      'f7f9ff93d716eaced222a3c52a3b2a36',
      algorithm: XRPKeyAlgorithm.secp256k1,
    );
    expect(
      key.getPublic().toClassicAddress().address,
      'rs3xN42EFLE23gUDG2Rw4rwxhR9MnjwZKQ',
    );
  });

  test('XRP amount conversion uses exactly six decimal places', () {
    expect(XrpWallet.parseXrp('1'), BigInt.from(1000000));
    expect(XrpWallet.parseXrp('0.000001'), BigInt.one);
    expect(XrpWallet.parseXrp('12.345678'), BigInt.from(12345678));
    expect(XrpWallet.formatXrp(BigInt.from(12345678)), '12.345678');
    expect(XrpWallet.formatXrp(BigInt.from(1000000)), '1');
    expect(
      () => XrpWallet.parseXrp('1.0000001'),
      throwsA(isA<XrpWalletException>()),
    );
    expect(() => XrpWallet.parseXrp('-1'), throwsA(isA<XrpWalletException>()));
  });

  test('classic and X-address validation', () {
    final (classic, tag) = XrpWallet.parseDestination(
      'rs3xN42EFLE23gUDG2Rw4rwxhR9MnjwZKQ',
      XrpNetworks.mainnet,
    );
    expect(classic, 'rs3xN42EFLE23gUDG2Rw4rwxhR9MnjwZKQ');
    expect(tag, isNull);
    expect(
      XrpWallet.isValidAddress('rs3xN42EFLE23gUDG2Rw4rwxhR9MnjwZKQ'),
      isTrue,
    );
    expect(XrpWallet.isValidAddress('not-an-xrp-address'), isFalse);
    final (xClassic, xTag) = XrpWallet.parseDestination(
      'X72W51px1i7iPTf4EwKFY2Nygdh5tGGNkvBFfbiuXKPxEPY',
      XrpNetworks.mainnet,
    );
    expect(xClassic, 'rs3xN42EFLE23gUDG2Rw4rwxhR9MnjwZKQ');
    expect(xTag, isNull);
  });

  test('a raw private key reproduces the same XRP account', () {
    final derived = XrpWallet.derive(
      phrase: _phrase,
      network: XrpNetworks.mainnet,
    );
    final imported = XrpWallet.fromPrivateKeyHex(
      privateKeyHex: BytesUtils.toHexString(derived.privateKey.toBytes()),
      network: XrpNetworks.mainnet,
    );
    expect(imported.address, derived.address);
    expect(imported.xAddress, derived.xAddress);
    expect(imported.path, 'imported-private-key');
  });
}
