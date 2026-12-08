import 'package:bnb_wallet_gui/chain_policy.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppStorage.init();
  });

  tearDown(() => ChainPolicy.debugSetTestnetOnly(false));

  test('a development build has no chain allowlist', () {
    expect(ChainPolicy.testnetOnly, isFalse);
    for (final chainId in [56, 97, 1, 11155111, 31337]) {
      expect(ChainPolicy.isAllowedChainId(chainId), isTrue);
    }
  });

  test('a testnet-only build refuses mainnet, unknown and dev chains', () {
    ChainPolicy.debugSetTestnetOnly(true);
    for (final chainId in [56, 1, 31337, 1337, 0]) {
      expect(
        ChainPolicy.isAllowedChainId(chainId),
        isFalse,
        reason: 'chain $chainId must be refused',
      );
      expect(
        () => ChainPolicy.requireChain(chainId, action: 'a test'),
        throwsStateError,
      );
    }
    for (final chainId in [97, 11155111]) {
      expect(ChainPolicy.isAllowedChainId(chainId), isTrue);
      expect(
        () => ChainPolicy.requireChain(chainId, action: 'a test'),
        returnsNormally,
      );
    }
  });

  test('a testnet-only build refuses mainnet by network key', () {
    ChainPolicy.debugSetTestnetOnly(true);
    expect(
      () => ChainPolicy.requireNetwork('mainnet', action: 'a test'),
      throwsStateError,
    );
    expect(
      () => ChainPolicy.requireNetwork('ethereum', action: 'a test'),
      throwsStateError,
    );
    expect(
      () => ChainPolicy.requireNetwork('not-a-chain', action: 'a test'),
      throwsStateError,
    );
    expect(
      () => ChainPolicy.requireNetwork('testnet', action: 'a test'),
      returnsNormally,
    );
    expect(
      () => ChainPolicy.requireNetwork('sepolia', action: 'a test'),
      returnsNormally,
    );
  });

  test('a restored mainnet preference is coerced to a testnet', () async {
    ChainPolicy.debugSetTestnetOnly(true);
    expect(ChainPolicy.sanitizeNetwork('mainnet'), 'testnet');
    expect(ChainPolicy.sanitizeNetwork('ethereum'), 'sepolia');
    expect(ChainPolicy.sanitizeNetwork('testnet'), 'testnet');
    expect(ChainPolicy.sanitizeNetwork('sepolia'), 'sepolia');
    expect(ChainPolicy.sanitizeNetwork('garbage'), 'testnet');

    // A value written directly into storage (a restored or edited preference
    // file) never reaches the rest of the app as a mainnet selection.
    await AppStorage.prefs.setString('network', 'mainnet');
    expect(AppStorage.network, 'testnet');

    await AppStorage.prefs.setString('network', 'ethereum');
    expect(AppStorage.network, 'sepolia');

    await AppStorage.setNetwork('mainnet');
    expect(AppStorage.prefs.getString('network'), 'testnet');
  });

  test('a development build keeps every saved network unchanged', () async {
    await AppStorage.prefs.setString('network', 'mainnet');
    expect(AppStorage.network, 'mainnet');
    expect(ChainPolicy.sanitizeNetwork('ethereum'), 'ethereum');
  });
}
