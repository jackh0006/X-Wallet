import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bnb_wallet_gui/chain_policy.dart';
import 'package:bnb_wallet_gui/price_service.dart';
import 'package:bnb_wallet_gui/storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    AppStorage.resetPreferencesForTest();
    SharedPreferences.setMockInitialValues({});
    await AppStorage.init();
  });

  tearDown(() => AppStorage.resetPreferencesForTest());

  test('an old USD-off preference is migrated once, not forever', () async {
    AppStorage.resetPreferencesForTest();
    SharedPreferences.setMockInitialValues({'show_usd': false});
    await AppStorage.init();
    expect(AppStorage.showUsd, isFalse);

    await AppStorage.migrateUsdDefaultV2();
    expect(AppStorage.showUsd, isTrue);

    await AppStorage.setShowUsd(false);
    await AppStorage.migrateUsdDefaultV2();
    expect(
      AppStorage.showUsd,
      isFalse,
      reason: 'a deliberate later choice must not be overridden again',
    );
  });

  test('a saved testnet is migrated to mainnet on a mainnet build', () async {
    if (ChainPolicy.testnetOnly) return;
    AppStorage.resetPreferencesForTest();
    SharedPreferences.setMockInitialValues({'network': 'testnet'});
    await AppStorage.init();
    await AppStorage.migrateMainnetDefaultV2();
    expect(AppStorage.network, 'mainnet');

    // A deliberate later testnet selection is preserved after the one-time
    // migration flag is set.
    await AppStorage.setNetwork('testnet');
    await AppStorage.migrateMainnetDefaultV2();
    expect(AppStorage.network, 'testnet');
  });

  test('Binance rows fill only the fixed known pairs', () {
    final out = <String, double>{};
    final found = PriceService.applyBinance(
      [
        {'symbol': 'BNBUSDT', 'price': '612.5'},
        {'symbol': 'ETHUSDT', 'price': '3010.25'},
        {'symbol': 'NOTWANTED', 'price': '9.99'},
      ],
      out,
      {'BNB': 'BNBUSDT', 'ETH': 'ETHUSDT'},
    );
    expect(found, 2);
    expect(out['BNB'], 612.5);
    expect(out['ETH'], 3010.25);
    expect(out.containsKey('NOTWANTED'), isFalse);
  });

  test('a malformed Binance response is ignored', () {
    final out = <String, double>{};
    expect(PriceService.applyBinance('not a list', out, const {}), 0);
    expect(out, isEmpty);
  });
}
