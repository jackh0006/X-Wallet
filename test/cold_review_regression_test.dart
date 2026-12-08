import 'package:bnb_wallet_gui/app_state.dart';
import 'package:bnb_wallet_gui/chains.dart';
import 'package:bnb_wallet_gui/cold_wallet.dart';
import 'package:bnb_wallet_gui/cold_wallet_protocol.dart';
import 'package:bnb_wallet_gui/cold_wallet_service.dart';
import 'package:bnb_wallet_gui/screens/cold_wallet_dialogs.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:bnb_wallet_gui/wallet_core.dart';
import 'package:bnb_wallet_gui/widgets/hold_to_confirm.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const phrase = 'test test test test test test test test test test test junk';
  const passphrase = '  secret passphrase  ';
  const recipient = '0x70997970C51812dc3A010C7d01b50e0d17dc79C8';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppStorage.init();
    await appState.setWalletMode(1);
    await appState.unlock(
      WalletCore.derivePrivateKey(phrase: phrase),
      mnemonic: phrase,
    );
  });

  tearDown(() async {
    appState.lockForTest();
    await appState.setWalletMode(0);
  });

  testWidgets('pairing uses the exact BIP-39 passphrase', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => coldExportPairing(context),
              child: const Text('Pair'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Pair'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), passphrase);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final payload = tester.widget<SelectableText>(find.byType(SelectableText));
    final pairing = ColdWalletProtocol.decodePairingEnvelope(payload.data!);
    expect(
      pairing.addresses.first,
      WalletCore.deriveAddressList(
        phrase: phrase,
        passphrase: passphrase,
        count: 1,
      ).single,
    );
  });

  testWidgets('transferFrom review names the token owner', (tester) async {
    appState.rpc.setNetwork('mainnet');
    const owner = '0x6666666666666666666666666666666666666666';
    const contract = '0x4444444444444444444444444444444444444444';
    final from = WalletCore.deriveAddressList(
      phrase: phrase,
      passphrase: passphrase,
      count: 1,
    ).single;
    final request = ColdWalletService.instance.createRequest(
      chainId: 56,
      from: from,
      to: contract,
      value: BigInt.zero,
      gasLimit: BigInt.from(100000),
      maxFeePerGas: BigInt.from(1000000000),
      maxPriorityFeePerGas: BigInt.from(1000000000),
      nonce: 0,
      data:
          '0x23b872dd${owner.substring(2).padLeft(64, '0')}'
          '${recipient.substring(2).padLeft(64, '0')}${'0' * 63}1',
      assetInfo: const ColdTxAssetInfo(
        isNative: false,
        contractAddress: contract,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  coldSignPendingRequest(context, request: request),
              child: const Text('Start'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), passphrase);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Token owner: $owner'), findsOneWidget);
    expect(find.textContaining('To: $recipient'), findsOneWidget);
    expect(
      find.textContaining('Amount: 1 token base units (decimals unknown)'),
      findsOneWidget,
    );
  });

  testWidgets('locking and unlocking during review cancels signing', (
    tester,
  ) async {
    appState.rpc.setNetwork('mainnet');
    final key = appState.privateKey!;
    final from = WalletCore.deriveAddressList(phrase: phrase, count: 1).single;
    final request = ColdWalletService.instance.createRequest(
      chainId: 56,
      from: from,
      to: recipient,
      value: BigInt.one,
      gasLimit: BigInt.from(21000),
      maxFeePerGas: BigInt.from(1000000000),
      maxPriorityFeePerGas: BigInt.from(1000000000),
      nonce: 0,
      data: '0x',
      assetInfo: const ColdTxAssetInfo(isNative: true),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  coldSignPendingRequest(context, request: request),
              child: const Text('Start'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Review offline signing'), findsOneWidget);
    appState.lockForTest();
    await appState.unlock(key, mnemonic: phrase);
    await tester.ensureVisible(find.byType(HoldToConfirm));
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(HoldToConfirm)),
    );
    await tester.pump(const Duration(milliseconds: 1700));
    await tester.pumpAndSettle();
    await gesture.up();
    expect(find.textContaining('Cold signing was cancelled'), findsOneWidget);
    expect(
      await ColdWalletService.instance.signatureForRequest(request.id!),
      isNull,
    );
  });

  for (final chain in Chains.all) {
    testWidgets(
      'cold review uses ${chain.name} and preserves passphrase whitespace',
      (tester) async {
        appState.rpc.setNetwork(chain.key);
        final from = WalletCore.deriveAddressList(
          phrase: phrase,
          passphrase: passphrase,
          count: 1,
        ).single;
        final request = ColdWalletService.instance.createRequest(
          chainId: chain.chainId,
          from: from,
          to: recipient,
          value: BigInt.from(10).pow(18),
          gasLimit: BigInt.from(21000),
          maxFeePerGas: BigInt.from(1000000000),
          maxPriorityFeePerGas: BigInt.from(1000000000),
          nonce: 0,
          data: '0x',
          assetInfo: ColdTxAssetInfo(
            isNative: true,
            symbol: chain.nativeSymbol,
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      coldSignPendingRequest(context, request: request),
                  child: const Text('Start'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Start'));
        await tester.pumpAndSettle();
        expect(find.text('BIP-39 passphrase'), findsOneWidget);
        await tester.enterText(find.byType(TextField), passphrase);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(find.text('Review offline signing'), findsOneWidget);
        expect(
          find.textContaining('Network: ${chain.name} (${chain.chainId})'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Amount: 1 ${chain.nativeSymbol}'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Max fee: 0.000021 ${chain.nativeSymbol}'),
          findsOneWidget,
        );
      },
    );
  }
}
