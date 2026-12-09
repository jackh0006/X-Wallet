import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart'
    show BytesUtils, Ed25519Verifier;
import 'package:bnb_wallet_gui/app_state.dart';
import 'package:bnb_wallet_gui/screens/ton_page.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:bnb_wallet_gui/ton/ton_service.dart';
import 'package:bnb_wallet_gui/ton/ton_token.dart';
import 'package:bnb_wallet_gui/ton/ton_wallet.dart';
import 'package:flutter/material.dart' show MaterialApp;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ton_dart/ton_dart.dart' show Cell, Message;

const _phrase =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const _publicKeyHex =
    '7952e94118f34607c75e23258dd9220d66ccac5a3ee074125c25068e8107bfbf';
const _rawAddress =
    '0:335996ba9cce6625ebfdd7019ced50927c1a08b1846a289a55efc37c01d77df9';
const _friendlyAddress = 'UQAzWZa6nM5mJev91wGc7VCSfBoIsYRqKJpV78N8Add9-RKY';
const _bounceableAddress = 'EQAzWZa6nM5mJev91wGc7VCSfBoIsYRqKJpV78N8Add9-U9d';
// Generated independently with @ton/ton WalletContractV4 (seqno 88,
// valid_until 1800000000, send mode 1, 1 TON self-transfer, bounce true).
const _transferBoc =
    'te6cckEBAgEAqgAB4YgAZrMtdTmczEvX+64DOdqhJPg0EWMI1FE0q9+G+AOu+/IEn/LaUnoxBRls/T5p3ReeqCG0mK6VyKdQ3GthDdqtpt6+cj8P5sbQk4FMECJnj7haZnv7bWX/qkESWQTA046QSU1NGLtaTpAAAAACwAAMAQBoYgAZrMtdTmczEvX+64DOdqhJPg0EWMI1FE0q9+G+AOu+/KHc1lAAAAAAAAAAAAAAAAAAAN1KieM=';
const _jettonBody =
    'te6cckEBAQEAWAAArA+KfqUAAAAAAAAAADD0JAgAZrMtdTmczEvX+64DOdqhJPg0EWMI1FE0q9+G+AOu+/MADNZlrqczmYl6/3XAZztUJJ8GgixhGoomlXvw3wB1335HMS0Arf84Ow==';

void main() {
  testWidgets('TON page explains when no wallet is unlocked', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppStorage.resetPreferencesForTest();
    await AppStorage.init();
    appState.lockForTest();
    await tester.pumpWidget(const MaterialApp(home: TonPage()));
    await tester.pump();
    expect(find.textContaining('Unlock a wallet'), findsOneWidget);
    expect(find.text('Send TON'), findsOneWidget);
  });

  test('TON BIP44/SLIP-0010 derivation matches the independent vector', () {
    final account = TonWallet.derive(
      phrase: _phrase,
      network: TonNetworks.mainnet,
    );
    expect(account.path, "m/44'/607'/0'");
    expect(BytesUtils.toHexString(account.publicKey), _publicKeyHex);
    expect(account.rawAddress, _rawAddress);
    expect(account.address, _friendlyAddress);
    expect(account.bounceableAddress, _bounceableAddress);
    expect(
      TonWallet.isValidAddress(_friendlyAddress, TonNetworks.mainnet),
      isTrue,
    );
    expect(
      TonWallet.isValidAddress(_friendlyAddress, TonNetworks.testnet),
      isFalse,
    );
    expect(
      TonWallet.isValidAddress(_bounceableAddress, TonNetworks.mainnet),
      isTrue,
    );
    expect(
      TonWallet.isValidAddress('not-a-ton-address', TonNetworks.mainnet),
      isFalse,
    );
    final testnet = TonWallet.derive(
      phrase: _phrase,
      network: TonNetworks.testnet,
    );
    expect(testnet.rawAddress, _rawAddress);
    expect(
      TonWallet.isValidAddress(testnet.address, TonNetworks.testnet),
      isTrue,
    );
    expect(
      TonWallet.isValidAddress(testnet.address, TonNetworks.mainnet),
      isFalse,
    );
  });

  test('raw ed25519 key reproduces the derived TON account', () {
    final derived = TonWallet.derive(
      phrase: _phrase,
      network: TonNetworks.mainnet,
    );
    final imported = TonWallet.fromPrivateKeyHex(
      privateKeyHex: '0x${BytesUtils.toHexString(derived.privateKey)}',
      network: TonNetworks.mainnet,
    );
    expect(imported.address, derived.address);
    expect(imported.rawAddress, derived.rawAddress);
    expect(imported.path, 'imported-private-key');
  });

  test('TON amount conversion uses nine decimals', () {
    expect(TonWallet.parseTon('1'), BigInt.from(1000000000));
    expect(TonWallet.parseTon('0.000000001'), BigInt.one);
    expect(TonWallet.parseTon('12.345678901'), BigInt.from(12345678901));
    expect(TonWallet.formatTon(BigInt.from(12345678901)), '12.345678901');
    expect(TonWallet.formatTon(BigInt.from(1000000000)), '1');
    expect(
      () => TonWallet.parseTon('1.0000000001'),
      throwsA(isA<TonWalletException>()),
    );
  });

  test('wallet v4R2 external BOC matches the independent @ton/ton vector', () {
    final account = TonWallet.derive(
      phrase: _phrase,
      network: TonNetworks.mainnet,
    );
    final plan = TonWallet.buildTransfer(
      from: account,
      to: _bounceableAddress,
      amountNano: BigInt.from(1000000000),
      seqno: 88,
      active: true,
      validUntil: 1800000000,
      sendMode: 1,
    );
    expect(plan.bocBase64, _transferBoc);
    expect(
      plan.externalHashHex,
      BytesUtils.toHexString(Cell.fromBase64(_transferBoc).hash()),
    );
    expect(plan.signature.length, 64);
    expect(
      Ed25519Verifier.fromKeyBytes(
        account.publicKey,
      ).verify(BytesUtils.fromHexString(plan.signingHashHex), plan.signature),
      isTrue,
    );
    final external = Message.deserialize(
      Cell.fromBase64(plan.bocBase64).beginParse(),
    );
    expect(external.init, isNull);
  });

  test('new-wallet transfer includes wallet v4R2 state init', () {
    final account = TonWallet.derive(
      phrase: _phrase,
      network: TonNetworks.mainnet,
    );
    final plan = TonWallet.buildTransfer(
      from: account,
      to: _bounceableAddress,
      amountNano: BigInt.from(1000000000),
      seqno: 0,
      active: false,
      validUntil: 1800000000,
    );
    expect(plan.includeStateInit, isTrue);
    expect(
      Ed25519Verifier.fromKeyBytes(
        account.publicKey,
      ).verify(BytesUtils.fromHexString(plan.signingHashHex), plan.signature),
      isTrue,
    );
    final external = Message.deserialize(
      Cell.fromBase64(plan.bocBase64).beginParse(),
    );
    expect(external.init, isNotNull);
  });

  test('jetton transfer body matches the independent @ton/ton vector', () {
    final body = TonWallet.jettonTransferBody(
      destinationOwner: _bounceableAddress,
      network: TonNetworks.mainnet,
      responseOwner: _bounceableAddress,
      amount: BigInt.from(1000000),
      forwardTonAmount: BigInt.from(10000000),
    );
    expect(body.toBase64(), _jettonBody);
  });

  test('TON service reads wallet info, history, sends and probes', () async {
    final account = TonWallet.derive(
      phrase: _phrase,
      network: TonNetworks.mainnet,
    );
    final lt = BigInt.parse('121748455000006');
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final method = body['method'];
      final params = body['params'] as Map<String, dynamic>;
      if (method == 'getWalletInformation') {
        expect(params['address'], account.address);
        return _json({
          'ok': true,
          'result': {
            '@type': 'ext.accounts.walletInformation',
            'wallet': true,
            'balance': '1593484620284606',
            'account_state': 'active',
            'wallet_type': 'wallet v4 r2',
            'seqno': 88,
            'wallet_id': 698983191,
            'last_transaction_id': {
              '@type': 'internal.transactionId',
              'lt': lt.toString(),
              'hash': 'hD+AZre9BEQ62b8HpmGt7VShjpAxHP8gwShJkgwVDI8=',
            },
          },
        });
      }
      if (method == 'getTransactions') {
        expect(params['address'], account.address);
        return _json({
          'ok': true,
          'result': [
            {
              '@type': 'ext.transaction',
              'address': {'account_address': account.address},
              'account': _rawAddress.toUpperCase(),
              'utime': 1796244084,
              'transaction_id': {
                '@type': 'internal.transactionId',
                'lt': lt.toString(),
                'hash': 'hD+AZre9BEQ62b8HpmGt7VShjpAxHP8gwShJkgwVDI8=',
              },
              'fee': '1375',
              'in_msg': {
                '@type': 'ext.message',
                'source': '',
                'destination': account.address,
                'value': '1',
              },
              'out_msgs': [
                {
                  '@type': 'int.message',
                  'source': account.address,
                  'destination': _bounceableAddress,
                  'value': '1000000000',
                },
              ],
            },
          ],
        });
      }
      if (method == 'sendBoc') {
        expect(params['boc'], isA<String>());
        return _json({
          'ok': true,
          'result': {'@type': 'ok'},
        });
      }
      if (method == 'getMasterchainInfo') {
        return _json({
          'ok': true,
          'result': {
            'last': {'seqno': 110621167},
          },
        });
      }
      fail('unexpected TON method $method');
    });
    final service = TonService(
      network: TonNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);

    final info = await service.accountInfo(account.address);
    expect(info.balanceNano, BigInt.parse('1593484620284606'));
    expect(info.seqno, 88);
    expect(info.active, isTrue);
    expect(info.walletType, 'wallet v4 r2');
    expect(info.lastLt, lt);

    final history = await service.history(account.address);
    expect(history.single.direction, 'out');
    expect(history.single.amountNano, BigInt.from(1000000000));
    expect(history.single.counterparty, _bounceableAddress);

    final plan = TonWallet.buildTransfer(
      from: account,
      to: account.address,
      amountNano: BigInt.one,
      seqno: 88,
      active: true,
      validUntil: 1800000000,
    );
    final broadcast = await service.broadcastTransfer(plan);
    expect(broadcast.accepted, isTrue);
    expect(broadcast.externalHashHex, plan.externalHashHex);

    final probe = await service.testNode();
    expect(probe.blockSeqno, 110621167);
    expect(probe.endpoint, TonNetworks.mainnet.rpcUrl);
  });

  test(
    'TON service prepares a signed transfer after key verification',
    () async {
      final account = TonWallet.derive(
        phrase: _phrase,
        network: TonNetworks.mainnet,
      );
      final service = TonService(
        network: TonNetworks.mainnet,
        client: MockClient((request) async {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          if (body['method'] == 'getWalletInformation') {
            return _json({
              'ok': true,
              'result': {
                'wallet': true,
                'balance': '10000000000',
                'account_state': 'active',
                'wallet_type': 'wallet v4 r2',
                'seqno': 88,
                'wallet_id': 698983191,
                'last_transaction_id': {
                  'lt': '1',
                  'hash': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
                },
              },
            });
          }
          expect(body['method'], 'runGetMethod');
          final params = body['params'] as Map<String, dynamic>;
          expect(params['method'], 'get_public_key');
          return _json({
            'ok': true,
            'result': {
              '@type': 'smc.runResult',
              'gas_used': 1,
              'exit_code': 0,
              'stack': [
                ['num', '0x$_publicKeyHex'],
              ],
            },
          });
        }),
        killSwitch: () => false,
      );
      addTearDown(service.dispose);
      final plan = await service.prepareTransfer(
        from: account,
        to: account.bounceableAddress,
        amountNano: BigInt.from(1000000000),
      );
      expect(plan.seqno, 88);
      expect(plan.includeStateInit, isFalse);
      expect(
        Ed25519Verifier.fromKeyBytes(
          account.publicKey,
        ).verify(BytesUtils.fromHexString(plan.signingHashHex), plan.signature),
        isTrue,
      );
      final external = Message.deserialize(
        Cell.fromBase64(plan.bocBase64).beginParse(),
      );
      expect(external.init, isNull);
    },
  );

  test('TON service funds an undeployed recipient with bounce=false', () async {
    final account = TonWallet.derive(
      phrase: _phrase,
      network: TonNetworks.mainnet,
    );
    final recipient = TonWallet.derive(
      phrase: _phrase,
      network: TonNetworks.mainnet,
      account: 1,
    );
    final service = TonService(
      network: TonNetworks.mainnet,
      client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['method'] == 'getWalletInformation') {
          final params = body['params'] as Map<String, dynamic>;
          if (params['address'] == account.address) {
            return _json({
              'ok': true,
              'result': {
                'wallet': true,
                'balance': '10000000000',
                'account_state': 'active',
                'wallet_type': 'wallet v4 r2',
                'seqno': 88,
                'wallet_id': 698983191,
                'last_transaction_id': {
                  'lt': '1',
                  'hash': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
                },
              },
            });
          }
          return _json({
            'ok': true,
            'result': {
              'wallet': false,
              'balance': '0',
              'account_state': 'uninitialized',
            },
          });
        }
        expect(body['method'], 'runGetMethod');
        final params = body['params'] as Map<String, dynamic>;
        expect(params['address'], account.address);
        expect(params['method'], 'get_public_key');
        return _json({
          'ok': true,
          'result': {
            '@type': 'smc.runResult',
            'gas_used': 1,
            'exit_code': 0,
            'stack': [
              ['num', '0x$_publicKeyHex'],
            ],
          },
        });
      }),
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    final plan = await service.prepareTransfer(
      from: account,
      to: recipient.address,
      amountNano: BigInt.from(1000000000),
    );
    expect(plan.bounce, isFalse);
    expect(plan.includeStateInit, isFalse);
    expect(
      Ed25519Verifier.fromKeyBytes(
        account.publicKey,
      ).verify(BytesUtils.fromHexString(plan.signingHashHex), plan.signature),
      isTrue,
    );
  });

  test('TON confirmation matches the external message hash', () async {
    final account = TonWallet.derive(
      phrase: _phrase,
      network: TonNetworks.mainnet,
    );
    final externalHex = 'ab' * 32;
    final externalBase64 = base64Encode(BytesUtils.fromHexString(externalHex));
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final service = TonService(
      network: TonNetworks.mainnet,
      client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['method'] == 'getWalletInformation') {
          return _json({
            'ok': true,
            'result': {
              'wallet': true,
              'balance': '10000000000',
              'account_state': 'active',
              'wallet_type': 'wallet v4 r2',
              'seqno': 89,
              'wallet_id': 698983191,
              'last_transaction_id': {'lt': '2', 'hash': 'AA=='},
            },
          });
        }
        expect(body['method'], 'getTransactions');
        return _json({
          'ok': true,
          'result': [
            {
              'utime': now,
              'transaction_id': {'lt': '2', 'hash': 'AA=='},
              'fee': '1',
              'in_msg': {
                '@type': 'ext.message',
                'hash': externalBase64,
                'value': '1',
              },
              'out_msgs': [
                {
                  '@type': 'int.message',
                  'destination': account.address,
                  'value': '1000000000',
                },
              ],
            },
          ],
        });
      }),
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    final confirmation = await service.waitConfirmed(
      account.address,
      sinceLt: BigInt.one,
      sentAt: now,
      expectedExternalHashHex: externalHex,
    );
    expect(confirmation, isNotNull);
    expect(confirmation!.lt, BigInt.from(2));
  });

  test('TON service honours the kill switch', () async {
    final service = TonService(
      network: TonNetworks.mainnet,
      client: MockClient((request) async => fail('no request allowed')),
      killSwitch: () => true,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.accountInfo(_friendlyAddress),
      throwsA(isA<TonServiceException>()),
    );
    await expectLater(service.testNode(), throwsA(isA<TonServiceException>()));
  });

  test('USDT is the only default mainnet jetton', () {
    expect(defaultTonTokens.length, 1);
    final usdt = defaultTonTokens.single;
    expect(usdt.master, 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs');
    expect(usdt.name, 'Tether USD');
    expect(usdt.symbol, 'USDT');
    expect(usdt.decimals, 6);
    expect(usdt.isDefault, isTrue);
  });
}

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: const {'content-type': 'application/json'},
);
