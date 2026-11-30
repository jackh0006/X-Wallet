import 'dart:convert';

import 'package:bnb_wallet_gui/chain_policy.dart';
import 'package:bnb_wallet_gui/cold_wallet.dart';
import 'package:bnb_wallet_gui/cold_wallet_service.dart';
import 'package:bnb_wallet_gui/rpc_service.dart';
import 'package:bnb_wallet_gui/signing_authority.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:bnb_wallet_gui/wallet_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web3dart/web3dart.dart';

/// The signing boundary is enforced by the services themselves, not by the
/// screens. These tests enter through the service API directly, exactly as an
/// integration, a future feature or a bug would, and prove it fails closed.

const _phrase = 'test test test test test test test test test test test junk';
const _from = '0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266';
const _to = '0x70997970C51812dc3A010C7d01b50e0d17dc79C8';
const _other = '0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC';

http.Response _rpc(Object? id, Object? result) => http.Response(
  jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': result}),
  200,
  headers: {'content-type': 'application/json'},
);

RpcService _service({required String network, required String chainHex}) {
  final rpc = RpcService(
    httpClient: MockClient((request) async {
      final body = jsonDecode(request.body);
      if (body is! Map) return http.Response('not a request', 400);
      return switch (body['method']) {
        'eth_chainId' => _rpc(body['id'], chainHex),
        'eth_getTransactionCount' => _rpc(body['id'], '0x0'),
        _ => http.Response(
          jsonEncode({
            'jsonrpc': '2.0',
            'id': body['id'],
            'error': {'code': -32601, 'message': 'method not found'},
          }),
          200,
          headers: {'content-type': 'application/json'},
        ),
      };
    }),
  );
  rpc.setNetwork(network);
  rpc.setStrictFlag(true);
  rpc.setConfiguredRpc('http://127.0.0.1:8545');
  addTearDown(rpc.dispose);
  return rpc;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppStorage.init();
  });

  setUp(() async {
    await ColdWalletService.resetForTests();
    await AppStorage.setSpendingFrozen(false);
    await AppStorage.setSpendingMaxPerTxWei(BigInt.zero);
    await AppStorage.prefs.remove('spending_allowlist');
    ChainPolicy.debugSetTestnetOnly(false);
    SigningAuthority.debugBindOpenSession();
  });

  tearDown(() async {
    SigningAuthority.debugReset();
    ChainPolicy.debugSetTestnetOnly(false);
  });

  ColdTxRequest newRequest({
    int chainId = 97,
    BigInt? value,
    String recipient = _to,
  }) => ColdWalletService.instance.createRequest(
    chainId: chainId,
    from: _from,
    to: recipient,
    value: value ?? BigInt.from(10).pow(16),
    gasLimit: BigInt.from(21000),
    maxFeePerGas: BigInt.from(1000000000),
    maxPriorityFeePerGas: BigInt.from(1000000000),
    nonce: 0,
    data: '0x',
    assetInfo: const ColdTxAssetInfo(isNative: true, symbol: 'tBNB'),
    lifetime: const Duration(minutes: 10),
  );

  group('cold signing entered directly, without any screen', () {
    test('a frozen policy refuses before a signature exists', () async {
      await AppStorage.setSpendingFrozen(true);
      final request = newRequest();
      await expectLater(
        ColdWalletService.instance.signRequestWithKey(
          request: request,
          key: WalletCore.derivePrivateKey(phrase: _phrase),
        ),
        throwsA(
          isA<SigningRefused>().having(
            (error) => error.message,
            'message',
            contains('frozen'),
          ),
        ),
      );
      expect(
        await ColdWalletService.instance.signatureForRequest(request.id!),
        isNull,
      );
      expect(
        await ColdWalletService.instance.isRequestSigned(request.id!),
        isFalse,
      );
    });

    test('the per-transaction limit applies to a direct call', () async {
      await AppStorage.setSpendingMaxPerTxWei(BigInt.from(10).pow(15));
      await expectLater(
        ColdWalletService.instance.signRequestWithKey(
          request: newRequest(value: BigInt.from(10).pow(17)),
          key: WalletCore.derivePrivateKey(phrase: _phrase),
        ),
        throwsA(isA<SigningRefused>()),
      );
    });

    test('the allowlist applies to a direct call', () async {
      await AppStorage.setSpendingAllowlist([_other]);
      await expectLater(
        ColdWalletService.instance.signRequestWithKey(
          request: newRequest(),
          key: WalletCore.derivePrivateKey(phrase: _phrase),
        ),
        throwsA(isA<SigningRefused>()),
      );
      // The listed recipient still passes while the policy is active.
      final allowed = await ColdWalletService.instance.signRequestWithKey(
        request: newRequest(recipient: _other),
        key: WalletCore.derivePrivateKey(phrase: _phrase),
      );
      expect(allowed.signedTxHash, isNotEmpty);
    });

    test('an unreadable allowlist fails closed instead of allowing', () async {
      await AppStorage.prefs.setString('spending_allowlist', '{not json');
      await expectLater(
        ColdWalletService.instance.signRequestWithKey(
          request: newRequest(),
          key: WalletCore.derivePrivateKey(phrase: _phrase),
        ),
        throwsA(isA<SigningRefused>()),
      );
    });

    test('no authenticated session means no signature', () async {
      SigningAuthority.debugReset();
      await expectLater(
        ColdWalletService.instance.signRequestWithKey(
          request: newRequest(),
          key: WalletCore.derivePrivateKey(phrase: _phrase),
        ),
        throwsA(
          isA<SigningRefused>().having(
            (error) => error.message,
            'message',
            contains('authenticated wallet session'),
          ),
        ),
      );
    });

    test('a session for another account refuses the signature', () async {
      SigningAuthority.bindSession(isValid: () => true, address: () => _other);
      await expectLater(
        ColdWalletService.instance.signRequestWithKey(
          request: newRequest(),
          key: WalletCore.derivePrivateKey(phrase: _phrase),
        ),
        throwsA(
          isA<SigningRefused>().having(
            (error) => error.message,
            'message',
            contains('does not match'),
          ),
        ),
      );
    });
  });

  group('chain allowlist entered directly', () {
    test('a testnet-only build refuses to create a mainnet request', () {
      ChainPolicy.debugSetTestnetOnly(true);
      expect(() => newRequest(chainId: 56), throwsStateError);
    });

    test('a request created before enforcement cannot be signed', () async {
      final request = newRequest(chainId: 56);
      ChainPolicy.debugSetTestnetOnly(true);
      await expectLater(
        ColdWalletService.instance.signRequestWithKey(
          request: request,
          key: WalletCore.derivePrivateKey(phrase: _phrase),
        ),
        throwsA(
          isA<SigningRefused>().having(
            (error) => error.message,
            'message',
            contains('test networks'),
          ),
        ),
      );
      expect(
        await ColdWalletService.instance.isRequestSigned(request.id!),
        isFalse,
      );
    });
  });

  group('hot signing service entry point', () {
    test('refuses while the spending policy is frozen', () async {
      await AppStorage.setSpendingFrozen(true);
      final rpc = _service(network: 'testnet', chainHex: '0x61');
      final key = EthPrivateKey.fromHex(
        '0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80',
      );
      await expectLater(
        rpc.signOnly(Transaction(to: key.address), key),
        throwsA(
          isA<SigningRefused>().having(
            (error) => error.message,
            'message',
            contains('frozen'),
          ),
        ),
      );
    });

    test('refuses without an authenticated session', () async {
      SigningAuthority.debugReset();
      final rpc = _service(network: 'testnet', chainHex: '0x61');
      final key = EthPrivateKey.fromHex(
        '0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80',
      );
      await expectLater(
        rpc.signOnly(Transaction(to: key.address), key),
        throwsA(isA<SigningRefused>()),
      );
    });

    test('enforces the chain allowlist', () async {
      final rpc = _service(network: 'mainnet', chainHex: '0x38');
      ChainPolicy.debugSetTestnetOnly(true);
      final key = EthPrivateKey.fromHex(
        '0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80',
      );
      await expectLater(
        rpc.signOnly(Transaction(to: key.address), key),
        throwsA(isA<SigningRefused>()),
      );
    });
  });
}
