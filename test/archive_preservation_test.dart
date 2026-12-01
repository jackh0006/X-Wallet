@Tags(['sequential'])
library;

import 'dart:io';

import 'package:bnb_wallet_gui/app_state.dart';
import 'package:bnb_wallet_gui/encrypted_log_store.dart';
import 'package:bnb_wallet_gui/models.dart';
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
  late int oldMask;
  final keyA = EthPrivateKey.fromHex('0x${'11' * 32}');
  final keyB = EthPrivateKey.fromHex('0x${'22' * 32}');
  final receipt = LocalReceipt.fromJson({'hash': '0xreceipt-a'});

  setUp(() async {
    PosixFs.selfCheck();
    oldMask = PosixFs.setUmask(63);
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('xw-archive-test');
    PathProviderPlatform.instance = _Paths(dir.path);
    await AppStorage.init();
    appState.lockForTest();
    await appState.unlock(keyA);
    await EncryptedLogStore.flush();
  });
  tearDown(() async {
    await EncryptedLogStore.flush();
    appState.lockForTest();
    AppStorage.resetDeviceSecretMemo();
    await dir.delete(recursive: true);
    PosixFs.restoreUmask(oldMask);
  });

  test('different wallet cannot overwrite existing receipt archive', () async {
    expect(await appState.addLocalReceipt(receipt), isTrue);
    final original = await AppStorage.readReceipts(strict: true);
    expect(original, isNotNull);
    await appState.unlock(keyB);
    expect(
      await appState.addLocalReceipt(
        LocalReceipt.fromJson({'hash': '0xreceipt-b'}),
      ),
      isFalse,
    );
    expect(await AppStorage.readReceipts(strict: true), original);
    await appState.unlock(keyA);
    expect((await appState.loadLocalReceipts()).single.hash, receipt.hash);
  });

  test('corrupt receipt archive is not overwritten', () async {
    await AppStorage.writeReceiptsAtomic('unreadable-archive');
    expect(await appState.addLocalReceipt(receipt), isFalse);
    expect(await AppStorage.readReceipts(strict: true), 'unreadable-archive');
  });

  test('oversized receipt write preserves the existing archive', () async {
    expect(await appState.addLocalReceipt(receipt), isTrue);
    final original = await AppStorage.readReceipts(strict: true);
    await expectLater(
      AppStorage.writeReceiptsAtomic('a' * (5 * 1024 * 1024 + 1)),
      throwsStateError,
    );
    expect(await AppStorage.readReceipts(strict: true), original);
    expect((await appState.loadLocalReceipts()).single.hash, receipt.hash);
  });

  test('concurrent receipt writes retain both records', () async {
    final second = LocalReceipt.fromJson({'hash': '0xreceipt-b'});
    final results = await Future.wait([
      appState.addLocalReceipt(receipt),
      appState.addLocalReceipt(second),
    ]);
    expect(results, [true, true]);
    expect((await appState.loadLocalReceipts()).map((r) => r.hash).toSet(), {
      receipt.hash,
      second.hash,
    });
  });

  test('different wallet cannot overwrite the existing activity log', () async {
    final log = File('${dir.path}/bnb-wallet-log.bin');
    await EncryptedLogStore.append({'category': 'security', 'msg': 'wallet A'});
    final original = await log.readAsBytes();
    await appState.unlock(keyB);
    await EncryptedLogStore.flush();
    await expectLater(
      EncryptedLogStore.append({'category': 'security', 'msg': 'wallet B'}),
      throwsStateError,
    );
    expect(await log.readAsBytes(), original);
  });
}
