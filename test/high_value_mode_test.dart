import 'package:bnb_wallet_gui/app_state.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('high-value mode cannot be enabled on a hot software wallet', () async {
    SharedPreferences.setMockInitialValues({});
    AppStorage.resetPreferencesForTest();
    await AppStorage.init();
    appState.lockForTest();
    await appState.setUsePin(true);
    await expectLater(
      appState.setHighValueMode(true),
      throwsA(isA<StateError>()),
    );
  });

  test('watch-only coordinator mode blocks a hot-wallet switch', () async {
    SharedPreferences.setMockInitialValues({});
    AppStorage.resetPreferencesForTest();
    await AppStorage.init();
    appState.lockForTest();
    await appState.setUsePin(true);
    await appState.openWatchOnly('0x115b527ce6cb943286dee1503e7645b0d021cc0c');
    await appState.setHighValueMode(true);
    expect(appState.highValueMode, isTrue);
    expect(appState.privateKey, isNull);
    expect(() => appState.setWalletMode(0), throwsA(isA<StateError>()));
    await appState.setHighValueMode(false);
    expect(appState.highValueMode, isFalse);
  });
}
