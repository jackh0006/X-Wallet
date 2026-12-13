import 'package:bnb_wallet_gui/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an inherited 10-failure wipe setting migrates to off', () async {
    SharedPreferences.setMockInitialValues({'wipe_after_failures': 10});
    AppStorage.resetPreferencesForTest();
    await AppStorage.init();
    expect(AppStorage.wipeAfterFailures, 0);
    await AppStorage.migrateWipeDefaultV2();
    expect(AppStorage.wipeAfterFailures, 0);
    expect(AppStorage.prefs.getBool('wipe_opt_in_v1'), isFalse);
  });

  test(
    'destructive wipe requires an explicit opt-in and survives migration',
    () async {
      SharedPreferences.setMockInitialValues({});
      AppStorage.resetPreferencesForTest();
      await AppStorage.init();
      await AppStorage.migrateWipeDefaultV2();
      expect(AppStorage.wipeAfterFailures, 0);

      await AppStorage.setWipeAfterFailures(10);
      expect(AppStorage.wipeAfterFailures, 10);
      expect(AppStorage.prefs.getBool('wipe_opt_in_v1'), isTrue);

      // A later migration marker must not silently turn an explicit choice off.
      await AppStorage.migrateWipeDefaultV2();
      expect(AppStorage.wipeAfterFailures, 10);
    },
  );
}
