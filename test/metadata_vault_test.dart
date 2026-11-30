import 'dart:io';
import 'dart:convert';

import 'package:bnb_wallet_gui/metadata_vault.dart';
import 'package:bnb_wallet_gui/posix_fs.dart';
import 'package:bnb_wallet_gui/vault.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('migration authenticates the stored copy and protects cleanup on unlock failure', () async {
    PosixFs.selfCheck();
    final dir = await Directory.systemTemp.createTemp('wallet-metadata-');
    addTearDown(() => dir.delete(recursive: true));
    final paths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(dir.path);
    addTearDown(() => PathProviderPlatform.instance = paths);
    SharedPreferences.setMockInitialValues({
      'cold_pairing_v1': 'test-pairing-canary',
    });
    final prefs = await SharedPreferences.getInstance();
    final file = File('${dir.path}/metadata.bin');
    final vault = MetadataVault(file);
    Future<Map<String, dynamic>> open(String pw, bool create) =>
        vault.unlockAndMigrate(
          password: pw,
          device: 'test-only-device',
          legacy: prefs,
          keys: {'cold_pairing_v1'},
          create: create,
        );
    final created = await open('test-only-password', true);
    expect(created['cold_pairing_v1'], 'test-pairing-canary');
    expect(prefs.containsKey('cold_pairing_v1'), isFalse);
    final original = await file.readAsString();
    expect(
      latin1.decode(base64Decode(original)),
      isNot(contains('test-pairing-canary')),
    );
    expect(await open('test-only-password', false), created);
    await Future.wait([
      vault.update(
        'test-only-password',
        'test-only-device',
        (values) => values['route'] = 'test-route',
      ),
      vault.update(
        'test-only-password',
        'test-only-device',
        (values) => values['second'] = true,
      ),
    ]);
    final updated = await open('test-only-password', false);
    expect(updated['route'], 'test-route');
    expect(updated['second'], isTrue);
    final beforeFailure = await file.readAsString();
    await prefs.setString('cold_pairing_v1', 'unmigrated');
    await expectLater(open('wrong', false), throwsA(isA<VaultException>()));
    expect(await file.readAsString(), beforeFailure);
    await expectLater(open('test-only-password', false), throwsStateError);
    final bytes = base64Decode(original);
    bytes[bytes.length - 1] ^= 1;
    await file.writeAsString(base64Encode(bytes));
    await expectLater(
      open('test-only-password', false),
      throwsA(isA<VaultException>()),
    );
    expect(prefs.getString('cold_pairing_v1'), 'unmigrated');
  });
}
