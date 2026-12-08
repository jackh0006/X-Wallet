import 'package:bnb_wallet_gui/app_state.dart';
import 'package:bnb_wallet_gui/screens/utxo_page.dart';
import 'package:bnb_wallet_gui/utxo/utxo_network.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppStorage.resetPreferencesForTest();
    await AppStorage.init();
    appState.lockForTest();
  });

  testWidgets('UTXO page explains the missing phrase or private key', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: UtxoPage(initialNetwork: UtxoNetworks.btcMainnet),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Unlock a wallet with a recovery phrase or a private key',
      ),
      findsOneWidget,
    );
    expect(find.text('Bitcoin'), findsWidgets);
  });

  testWidgets('Litecoin states that MWEB is unsupported', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: UtxoPage(initialNetwork: UtxoNetworks.ltcMainnet),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('MWEB is NOT supported'), findsOneWidget);
  });

  testWidgets('a test network shows an unmistakable warning', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: UtxoPage(initialNetwork: UtxoNetworks.btcTestnet),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'TESTNET — these coins have no ordinary monetary value',
      ),
      findsOneWidget,
    );
  });
}
