import 'package:bnb_wallet_gui/app_state.dart';
import 'package:bnb_wallet_gui/screens/networks_page.dart';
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

  void big(WidgetTester tester) {
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('networks page lists every implemented network', (tester) async {
    big(tester);
    await tester.pumpWidget(const MaterialApp(home: NetworksPage()));
    await tester.pumpAndSettle();
    expect(find.text('BNB Smart Chain'), findsOneWidget);
    expect(find.text('Ethereum'), findsOneWidget);
    expect(find.text('Bitcoin'), findsOneWidget);
    expect(find.text('Litecoin'), findsOneWidget);
    expect(find.text('Dogecoin'), findsOneWidget);
    expect(find.text('XRP Ledger'), findsWidgets);
    expect(find.text('Solana'), findsWidgets);
    expect(find.text('Solana Devnet'), findsOneWidget);
    expect(find.text('Tron'), findsWidgets);
    expect(find.text('Tron Nile Testnet'), findsOneWidget);
    expect(find.text('TON'), findsWidgets);
    expect(find.text('TON Testnet'), findsOneWidget);
    expect(find.text('Not available in this build'), findsNothing);
  });

  testWidgets('choosing Bitcoin changes the global workspace', (tester) async {
    big(tester);
    await tester.pumpWidget(const MaterialApp(home: NetworksPage()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Bitcoin'));
    await tester.tap(find.text('Bitcoin'));
    await tester.pumpAndSettle();
    expect(appState.activeNetwork.key, 'utxo:btc-mainnet');
    expect(appState.activeNetwork.isUtxo, isTrue);
  });

  testWidgets('choosing XRP changes the global workspace', (tester) async {
    big(tester);
    await tester.pumpWidget(const MaterialApp(home: NetworksPage()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('XRP Ledger').last);
    await tester.tap(find.text('XRP Ledger').last);
    await tester.pumpAndSettle();
    expect(appState.activeNetwork.key, 'xrp:xrp-mainnet');
    expect(appState.activeNetwork.isXrp, isTrue);
  });

  testWidgets('choosing Tron changes the global workspace', (tester) async {
    big(tester);
    await tester.pumpWidget(const MaterialApp(home: NetworksPage()));
    await tester.pumpAndSettle();
    final tron = find.widgetWithText(ListTile, 'Tron');
    await tester.ensureVisible(tron);
    await tester.tap(tron);
    await tester.pumpAndSettle();
    expect(appState.activeNetwork.key, 'tron:tron-mainnet');
    expect(appState.activeNetwork.isTron, isTrue);
  });

  testWidgets('choosing TON changes the global workspace', (tester) async {
    big(tester);
    await tester.pumpWidget(const MaterialApp(home: NetworksPage()));
    await tester.pumpAndSettle();
    final ton = find.widgetWithText(ListTile, 'TON');
    await tester.ensureVisible(ton);
    await tester.tap(ton);
    await tester.pumpAndSettle();
    expect(appState.activeNetwork.key, 'ton:ton-mainnet');
    expect(appState.activeNetwork.isTon, isTrue);
  });
}
