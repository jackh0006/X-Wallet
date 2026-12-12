// The vault envelope is overridden with a fast reversible encoder in this
// test; production Argon2id is covered by vault_test.dart and the KDF tests.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bnb_wallet_gui/app_state.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:bnb_wallet_gui/vault.dart';
import 'package:bnb_wallet_gui/wallet_core.dart';

class _MockPathProvider extends PathProviderPlatform {
  _MockPathProvider(this.dir);
  final String dir;

  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

const _keyA =
    '0x115b527ce6cb943286dee1503e7645b0d021cc0cd43b9cbf7cb80eeba9db6b49';
const _keyB =
    '0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;

  setUp(() async {
    AppStorage.resetPreferencesForTest();
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('x-wallet-multi-test-');
    PathProviderPlatform.instance = _MockPathProvider(tmp.path);
    await AppStorage.init();
    appState.lockForTest();
    AppState.vaultEncryptOverride = (password, plaintext, device) async {
      return base64Encode(
        utf8.encode(jsonEncode({'p': password, 'd': device, 'x': plaintext})),
      );
    };
    AppState.vaultDecryptOverride = (password, blob, device) async {
      final data = jsonDecode(utf8.decode(base64Decode(blob)));
      if (data['p'] != password || data['d'] != device) {
        throw const VaultException('Vault authentication failed.');
      }
      return data['x'] as String;
    };
  });

  tearDown(() async {
    AppState.vaultEncryptOverride = null;
    AppState.vaultDecryptOverride = null;
    appState.lockForTest();
    AppStorage.resetDeviceSecretMemo();
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  test('one vault password holds multiple wallets', () async {
    await appState.saveVaultAccount(
      'x',
      label: 'Spending',
      key: WalletCore.privateKeyFromHex(_keyA),
    );
    await appState.saveVaultAccount(
      'x',
      label: 'Savings',
      key: WalletCore.privateKeyFromHex(_keyB),
    );

    final accounts = await appState.loadVaultAccounts('x');
    expect(accounts.map((a) => a.label), ['Spending', 'Savings']);
    expect(accounts, hasLength(2));
  });

  test('the last opened vault wallet is restored after unlock', () async {
    await appState.saveVaultAccount(
      'x',
      label: 'Spending',
      key: WalletCore.privateKeyFromHex(_keyA),
    );
    await appState.saveVaultAccount(
      'x',
      label: 'Savings',
      key: WalletCore.privateKeyFromHex(_keyB),
    );
    final accounts = await appState.unlockVaultAccounts('x');
    await appState.activateVaultAccount(accounts[1]);
    final expected = WalletCore.privateKeyFromHex(_keyB).address.eip55With0x;
    expect(appState.address?.toLowerCase(), expected.toLowerCase());

    // Simulate a cold start: keys and the in-memory vault cache are gone, but
    // the public locator remains.
    appState.lock();
    expect(appState.privateKey, isNull);
    expect(appState.vaultUnlocked, isFalse);

    await appState.unlockVaultAccounts('x');
    expect(await appState.restoreLastVaultAccount(), isTrue);
    expect(appState.address?.toLowerCase(), expected.toLowerCase());
    expect(WalletCore.privateKeyHex(appState.privateKey!), _keyB);
  });

  test('a second password cannot silently create a second vault', () async {
    await appState.saveVaultAccount(
      'first-password',
      label: 'First',
      key: WalletCore.privateKeyFromHex(_keyA),
    );

    await expectLater(
      appState.saveVaultAccount(
        'second-password',
        label: 'Second',
        key: WalletCore.privateKeyFromHex(_keyB),
      ),
      throwsA(isA<VaultException>()),
    );
  });

  test('session unlock lists, switches, renames, and removes', () async {
    await appState.saveVaultAccount(
      'x',
      label: 'Spending',
      key: WalletCore.privateKeyFromHex(_keyA),
    );
    await appState.saveVaultAccount(
      'x',
      label: 'Savings',
      key: WalletCore.privateKeyFromHex(_keyB),
    );

    final accounts = await appState.unlockVaultAccounts('x');
    expect(appState.vaultUnlocked, isTrue);
    expect(appState.vaultAccountAt(0).label, 'Spending');
    expect(
      accounts[0].address,
      WalletCore.privateKeyFromHex(_keyA).address.eip55With0x,
    );

    await appState.renameVaultAccount('x', 0, 'Daily spending');
    expect(appState.vaultAccountAt(0).label, 'Daily spending');

    await appState.deleteVaultAccount('x', accounts[1].address);
    expect(appState.vaultAccountsCache, hasLength(1));
    expect(appState.vaultAccountAt(0).label, 'Daily spending');

    appState.lockForTest();
    expect(appState.vaultUnlocked, isFalse);
  });

  test('wrong password is rejected', () async {
    await appState.saveVaultAccount(
      'x',
      label: 'Spending',
      key: WalletCore.privateKeyFromHex(_keyA),
    );
    await expectLater(
      appState.unlockVaultAccounts('not-x'),
      throwsA(isA<VaultException>()),
    );
  });

  test('an app-lock transition keeps the vault session open', () async {
    await appState.saveVaultAccount(
      'x',
      label: 'Spending',
      key: WalletCore.privateKeyFromHex(_keyA),
    );
    await appState.unlockVaultAccounts('x');
    await appState.activateVaultAccount(appState.vaultAccountAt(0));
    expect(appState.vaultUnlocked, isTrue);
    expect(appState.unlocked, isTrue);
    final address = appState.address;

    appState.lockSigningKeys(keepVaultSession: true);
    expect(appState.unlocked, isFalse);
    expect(appState.privateKey, isNull);
    expect(appState.vaultUnlocked, isTrue);
    expect(appState.vaultAccountAt(0).label, 'Spending');

    expect(await appState.restoreLastVaultAccount(), isTrue);
    expect(appState.address, address);
    expect(appState.unlocked, isTrue);

    appState.lock();
    expect(appState.vaultUnlocked, isFalse);
  });

  test('auto-lock off disables the app lock for app and vault', () async {
    await appState.setUsePin(true);
    expect(appState.usePin, isTrue);
    await appState.setAutoLockEnabled(false);
    expect(appState.autoLockEnabled, isFalse);
    appState.lockApp();
    expect(appState.appLocked, isFalse);
    await appState.setAutoLockEnabled(true);
    expect(appState.autoLockEnabled, isTrue);
  });

  test('a wallet-mode change drops the vault key cache', () async {
    await appState.saveVaultAccount(
      'x',
      label: 'Spending',
      key: WalletCore.privateKeyFromHex(_keyA),
    );
    await appState.unlockVaultAccounts('x');
    expect(appState.vaultUnlocked, isTrue);

    await appState.setWalletMode(2);
    expect(appState.vaultUnlocked, isFalse);
    expect(appState.privateKey, isNull);
    expect(appState.mnemonic, isNull);

    await appState.setWalletMode(0);
    expect(appState.vaultUnlocked, isFalse);
  });

  test('a vault key with an insignificant leading 00 byte unlocks', () async {
    final key = WalletCore.privateKeyFromHex(_keyA);
    final body = WalletCore.privateKeyHex(key).substring(2);
    final legacyHex = '0x00$body';
    final record = {
      'label': 'Legacy key',
      'address': key.address.eip55With0x,
      'privateKeyHex': legacyHex,
      'savedAt': '2026-11-08T00:00:00.000000',
    };
    final device = await AppStorage.getOrGenerateDeviceSecret();
    final blob = await AppState.vaultEncryptOverride!(
      'x',
      jsonEncode([record]),
      device,
    );
    await AppStorage.writeVaultAtomic(blob);

    final accounts = await appState.loadVaultAccounts('x');
    expect(accounts, hasLength(1));
    expect(accounts.single.label, 'Legacy key');
    expect(accounts.single.address, key.address.eip55With0x);
  });

  test('private-key normalization strips only insignificant zero bytes', () {
    final key = WalletCore.privateKeyFromHex(_keyA);
    final body = WalletCore.privateKeyHex(key).substring(2);
    expect(
      WalletCore.normalizePrivateKeyHex('0x00$body'),
      WalletCore.privateKeyHex(key),
    );
    expect(
      WalletCore.normalizePrivateKeyHex(body),
      WalletCore.privateKeyHex(key),
    );
  });
}
