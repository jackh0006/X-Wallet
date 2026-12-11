import 'package:bnb_wallet_gui/app_state.dart';
import 'package:bnb_wallet_gui/main.dart';
import 'package:bnb_wallet_gui/screens/common.dart';
import 'package:bnb_wallet_gui/rpc_story.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('swap asset chooser selects the requested asset', (tester) async {
    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SwapAssetPicker(
            initialValue: 'a',
            decoration: const InputDecoration(labelText: 'Pay'),
            items: const [
              DropdownMenuItem(value: 'a', child: Text('Asset A')),
              DropdownMenuItem(value: 'b', child: Text('Asset B')),
            ],
            onChanged: (value) => selected = value,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Asset A'));
    await tester.pumpAndSettle();
    expect(find.text('You pay'), findsOneWidget);
    await tester.tap(find.text('Asset B'));
    await tester.pumpAndSettle();
    expect(selected, 'b');
  });

  // Hermetic setup mirroring real startup: mock prefs, then AppStorage.init.
  // No network connect happens (AppState.init is not called), matching the
  // old tests' runtime behaviour.
  Future<void> bootstrap() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await AppStorage.init();
  }

  testWidgets('app launches with X Wallet branding', (tester) async {
    await bootstrap();
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const XWalletApp());

    expect(find.text('X Wallet'), findsOneWidget);
  });

  testWidgets('connection story lines appear on the Home tab', (tester) async {
    await bootstrap();
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    appState.rpc.clearStory();
    appState.rpc.note(
      'I knocked on example-door.org and it answered.',
      kind: RpcStoryKind.ok,
      detail: 'in 123 ms',
    );
    await tester.pumpWidget(const XWalletApp());
    await tester.pump();

    expect(find.textContaining('knocked on example-door.org'), findsOneWidget);
    expect(
      find.textContaining('Direct HTTPS — encrypted in transit'),
      findsOneWidget,
    );
  });

  testWidgets('app lock screen shows when PIN is enabled', (tester) async {
    await bootstrap();
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await appState.setUsePin(true);
    await tester.pumpWidget(const XWalletApp());
    await tester.pump();

    expect(find.text('Enter your PIN to continue'), findsOneWidget);
  });
}
