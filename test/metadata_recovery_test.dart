import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bnb_wallet_gui/storage.dart';

class _MockPathProvider extends PathProviderPlatform {
  _MockPathProvider(this.dir);
  final String dir;

  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'migrated_setting': 'value'});
    AppStorage.resetPreferencesForTest();
    tmp = await Directory.systemTemp.createTemp('x-wallet-recovery-test-');
    PathProviderPlatform.instance = _MockPathProvider(tmp.path);
  });

  tearDown(() async {
    AppStorage.resetPreferencesForTest();
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  test('settings recovery removes only the metadata vault', () async {
    final metadata = await AppStorage.metadataFile();
    await metadata.writeAsString('encrypted metadata placeholder');
    final vault = File('${tmp.path}/vaults/main.bnb');
    await vault.parent.create(recursive: true);
    await vault.writeAsString('encrypted vault placeholder');

    final ok = await AppStorage.resetMetadataForRecovery();

    expect(ok, isTrue);
    expect(await metadata.exists(), isFalse);
    expect(
      await vault.exists(),
      isTrue,
      reason: 'recovery must never delete a wallet vault file',
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty);
  });

  test(
    'recovery reports failure when the metadata path is a directory',
    () async {
      final metadata = await AppStorage.metadataFile();
      await Directory(metadata.path).create(recursive: true);

      final ok = await AppStorage.resetMetadataForRecovery();

      expect(ok, isFalse);
      expect(await Directory(metadata.path).exists(), isTrue);
    },
  );
}
