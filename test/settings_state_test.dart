import 'package:bnb_wallet_gui/app_state.dart';
import 'package:bnb_wallet_gui/net/network_gate.dart';
import 'package:bnb_wallet_gui/models.dart';
import 'package:bnb_wallet_gui/net/native_node_log.dart';
import 'package:bnb_wallet_gui/networks.dart';
import 'package:bnb_wallet_gui/screens/settings_page.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('global route report warns when a node has a direct override', () {
    const direct = RpcNode(
      label: 'direct',
      url: 'https://node.example',
      transport: NodeTransport.direct,
    );
    const inherited = RpcNode(label: 'default', url: 'https://node.example');
    expect(
      privacyNodeRouteDisclosure(direct, 'inherited'),
      contains('may reveal your real IP'),
    );
    expect(privacyNodeRouteDisclosure(inherited, 'inherited'), 'inherited');
  });

  test(
    'node labels follow the selected transport and global proxy priority',
    () {
      const inherited = RpcNode(label: 'node', url: 'https://node.example');
      const direct = RpcNode(
        label: 'node',
        url: 'http://127.0.0.1:8545',
        transport: NodeTransport.direct,
      );
      const proxy = GlobalProxyConfig(
        type: ProxyType.socks5h,
        host: '127.0.0.1',
        port: 9050,
      );
      const incomplete = GlobalProxyConfig(
        type: ProxyType.socks5h,
        host: '',
        port: 9050,
      );
      expect(
        privacyNodeTransportLabel(inherited, proxy, true),
        contains('SOCKS5h'),
      );
      expect(
        privacyNodeTransportLabel(inherited, incomplete, true),
        contains('blocked'),
      );
      expect(privacyNodeTransportLabel(direct, proxy, true), 'Direct HTTP');
    },
  );

  test('overlapping mode changes finish in the last requested mode', () async {
    SharedPreferences.setMockInitialValues({});
    await AppStorage.init();
    final cold = appState.setWalletMode(1);
    expect(NetworkGate.coldOrTransitioning, isTrue);
    final hot = appState.setWalletMode(0);
    await Future.wait([cold, hot]);
    expect(appState.hotMode, isTrue);
    expect(NetworkGate.coldOrTransitioning, isFalse);

    final hotAgain = appState.setWalletMode(0);
    final coldAgain = appState.setWalletMode(1);
    expect(NetworkGate.coldOrTransitioning, isTrue);
    await Future.wait([hotAgain, coldAgain]);
    expect(appState.coldMode, isTrue);
    expect(NetworkGate.coldOrTransitioning, isTrue);
    await appState.setWalletMode(0);
  });

  testWidgets('privacy route test refuses to run in cold mode', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppStorage.init();
    final transition = appState.setWalletMode(1);
    expect(NetworkGate.coldOrTransitioning, isTrue);
    await transition;
    addTearDown(() async => appState.setWalletMode(0));
    tester.view.physicalSize = const Size(1100, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    await tester.pumpAndSettle();
    final button = find.text('Test privacy route — who sees what');
    await tester.scrollUntilVisible(
      button,
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Cold-signer mode blocks network requests'),
      findsOneWidget,
    );
  });

  testWidgets(
    'native nodes card exposes log semantics and clear/speed actions',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await AppStorage.init();
      final network = WalletNetworks.byKey('utxo:btc-mainnet')!;
      await appState.selectWalletNetwork(network);
      addTearDown(
        () =>
            appState.selectWalletNetwork(WalletNetworks.byKey('evm:mainnet')!),
      );
      NativeNodeLog.instance.clear();
      NativeNodeLog.instance.add(
        chain: 'btc-mainnet',
        method: 'get utxos',
        latencyMs: 42,
        ok: true,
        timestamp: DateTime(2026, 1, 1, 12, 34, 56),
      );
      NativeNodeLog.instance.add(
        chain: 'btc-mainnet',
        method: 'broadcast',
        latencyMs: 7,
        ok: false,
        timestamp: DateTime(2026, 1, 1, 12, 35, 1),
      );
      addTearDown(NativeNodeLog.instance.clear);
      tester.view.physicalSize = const Size(1100, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: ThemeData.dark(), home: const SettingsPage()),
      );
      await tester.pumpAndSettle();
      final title = find.text('Recent node requests');
      await tester.scrollUntilVisible(
        title,
        500,
        scrollable: find.byType(Scrollable).first,
      );
      expect(title, findsOneWidget);
      expect(find.text('get utxos'), findsOneWidget);
      expect(find.text('42 ms'), findsOneWidget);
      expect(find.text('OK'), findsWidgets);
      expect(find.text('FAIL'), findsWidgets);
      final semantics = tester.ensureSemantics();
      expect(
        tester.getSemantics(find.text('get utxos')).label,
        contains('42 milliseconds'),
      );
      semantics.dispose();
      final speedButton = find.widgetWithText(FilledButton, 'Speed test');
      expect(speedButton, findsOneWidget);
      expect(tester.getSize(speedButton).height, greaterThanOrEqualTo(44));
      expect(
        tester.getSize(find.widgetWithText(OutlinedButton, 'Clear log')).height,
        greaterThanOrEqualTo(44),
      );
      await tester.tap(find.widgetWithText(OutlinedButton, 'Clear log'));
      await tester.pump();
      expect(find.text('get utxos'), findsNothing);
      expect(find.text('No requests recorded yet.'), findsOneWidget);

      addTearDown(() => appState.setNetworkKillSwitch(false));
      await appState.setNetworkKillSwitch(true);
      await tester.pump();
      await tester.tap(speedButton);
      await tester.pump();
      expect(find.textContaining('network kill switch is on'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Start live test'));
      await tester.pump();
      expect(find.text('Stop live test'), findsNothing);
      expect(NativeNodeLog.instance.forChain('btc-mainnet'), isEmpty);
    },
  );

  testWidgets('settings rebuilds when network and toggles change', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await AppStorage.init();
    tester.view.physicalSize = const Size(1100, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(theme: ThemeData.light(), home: const SettingsPage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('BNB Smart Chain'), findsOneWidget);
    expect(find.text('EVM · chain 56 · BNB · MAINNET'), findsOneWidget);

    appState.rpc.setNetwork('testnet');
    await tester.pump();
    expect(find.text('BNB Smart Chain Testnet'), findsOneWidget);
    expect(find.text('EVM · chain 97 · tBNB · TESTNET'), findsOneWidget);

    appState.rpc.setNetwork('ethereum');
    await tester.pump();
    expect(find.text('Ethereum'), findsOneWidget);
    expect(find.text('EVM · chain 1 · ETH · MAINNET'), findsOneWidget);

    expect(appState.liteMode, isFalse);
    await appState.setLiteMode(true);
    expect(appState.liteMode, isTrue);
  });
}
