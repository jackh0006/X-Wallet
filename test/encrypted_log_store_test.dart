import 'dart:convert';
import 'dart:io';

import 'package:bnb_wallet_gui/app_state.dart';
import 'package:bnb_wallet_gui/encrypted_log_store.dart';
import 'package:bnb_wallet_gui/posix_fs.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web3dart/web3dart.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late int previousUmask;

  setUp(() async {
    PosixFs.selfCheck();
    previousUmask = PosixFs.setUmask(63);
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('xw-log-test');
    PathProviderPlatform.instance = _Paths(dir.path);
    await AppStorage.init();
    appState.lockForTest();
    await appState.unlock(EthPrivateKey.fromHex('0x${'11' * 32}'));
    await EncryptedLogStore.flush();
    await EncryptedLogStore.clear();
  });

  tearDown(() async {
    await EncryptedLogStore.flush();
    appState.lockForTest();
    AppStorage.resetDeviceSecretMemo();
    await dir.delete(recursive: true);
    PosixFs.restoreUmask(previousUmask);
  });

  test('round-trips an encrypted log entry', () async {
    await EncryptedLogStore.append({
      'category': 'security',
      'level': 'info',
      'msg': 'round trip',
    });
    final entries = await EncryptedLogStore.readAll();
    expect(entries, hasLength(1));
    expect(entries.single['msg'], 'round trip');
    expect(
      await File('${dir.path}/bnb-wallet-log.bin').readAsString(),
      isNot(contains('round trip')),
    );
  });

  test('reads an empty list when the archive is absent', () async {
    expect(await EncryptedLogStore.readAll(), isEmpty);
  });

  test('exports real entries as JSON', () async {
    await EncryptedLogStore.append({
      'category': 'security',
      'level': 'info',
      'msg': 'exported entry',
    });
    final rows =
        jsonDecode(await EncryptedLogStore.export(json: true)) as List<dynamic>;
    expect(rows, hasLength(1));
    expect((rows.single as Map<String, dynamic>)['msg'], 'exported entry');
  });

  test('log categories and levels remain defined', () {
    expect(LogCategory.values.length, 9);
    expect(LogLevel.values.length, 4);
  });
}
