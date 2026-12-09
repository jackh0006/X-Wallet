import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart'
    show BytesUtils, Ed25519Verifier;
import 'package:bnb_wallet_gui/ton/ton_service.dart';
import 'package:bnb_wallet_gui/ton/ton_token.dart';
import 'package:bnb_wallet_gui/ton/ton_wallet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ton_dart/ton_dart.dart'
    show Cell, JettonOnChainMetadata, Message, TonAddress, beginCell;

const _phrase =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const _master = 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs';
const _publicKeyHex =
    '7952e94118f34607c75e23258dd9220d66ccac5a3ee074125c25068e8107bfbf';

void main() {
  late TonAccount account;
  late TonAccount recipient;
  late String senderJetton;
  late String recipientJetton;

  setUp(() {
    account = TonWallet.derive(phrase: _phrase, network: TonNetworks.mainnet);
    recipient = TonWallet.derive(
      phrase: _phrase,
      network: TonNetworks.mainnet,
      account: 1,
    );
    senderJetton = TonWallet.derive(
      phrase: _phrase,
      network: TonNetworks.mainnet,
      account: 2,
    ).address;
    recipientJetton = TonWallet.derive(
      phrase: _phrase,
      network: TonNetworks.mainnet,
      account: 3,
    ).address;
  });

  test(
    'jetton master returns the sender and recipient wallet addresses',
    () async {
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['method'], 'runGetMethod');
        final params = body['params'] as Map<String, dynamic>;
        expect(params['address'], _master);
        expect(params['method'], 'get_wallet_address');
        final stack = params['stack'] as List;
        final ownerSlice = (stack.first as List)[1];
        if (ownerSlice == _ownerSlice(account)) {
          return _runResult([
            [
              'cell',
              {'bytes': _addressCell(senderJetton)},
            ],
          ]);
        }
        if (ownerSlice == _ownerSlice(recipient)) {
          return _runResult([
            [
              'cell',
              {'bytes': _addressCell(recipientJetton)},
            ],
          ]);
        }
        fail('unexpected owner slice');
      });
      final service = TonService(
        network: TonNetworks.mainnet,
        client: client,
        killSwitch: () => false,
      );
      addTearDown(service.dispose);
      final sender = await service.jettonWalletAddress(
        account.address,
        _master,
      );
      expect(sender.rawAddress, TonAddress(senderJetton).toRawAddress());
      final destination = await service.jettonWalletAddress(
        recipient.address,
        _master,
      );
      expect(
        destination.rawAddress,
        TonAddress(recipientJetton).toRawAddress(),
      );
    },
  );

  test(
    'jetton balance reads get_wallet_data and verifies owner/minter',
    () async {
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final method = body['method'];
        final params = body['params'] as Map<String, dynamic>;
        if (method == 'getWalletInformation') {
          expect(params['address'], TonAddress(senderJetton).toRawAddress());
          return _walletInfo(active: true, balance: '1000000000');
        }
        expect(method, 'runGetMethod');
        if (params['address'] == _master) {
          expect(params['method'], 'get_wallet_address');
          return _runResult([
            [
              'cell',
              {'bytes': _addressCell(senderJetton)},
            ],
          ]);
        }
        expect(params['address'], TonAddress(senderJetton).toRawAddress());
        expect(params['method'], 'get_wallet_data');
        return _runResult([
          ['num', '0x0f4240'],
          [
            'cell',
            {'bytes': _addressCell(account.address)},
          ],
          [
            'cell',
            {'bytes': _addressCell(_master)},
          ],
          [
            'cell',
            {'bytes': beginCell().endCell().toBase64()},
          ],
        ]);
      });
      final service = TonService(
        network: TonNetworks.mainnet,
        client: client,
        killSwitch: () => false,
      );
      addTearDown(service.dispose);
      final info = await service.jettonWalletInfo(account.rawAddress, _master);
      expect(info.active, isTrue);
      expect(info.balance, BigInt.from(1000000));
      expect(info.wallet.rawAddress, TonAddress(senderJetton).toRawAddress());
    },
  );

  test('jetton metadata reads on-chain name/symbol/decimals', () async {
    final content = JettonOnChainMetadata.snakeFormat(
      name: 'Test Jetton',
      symbol: 'TST',
      decimals: 9,
    ).toContent();
    final service = TonService(
      network: TonNetworks.mainnet,
      client: MockClient(
        (request) async => _json({
          'ok': true,
          'result': {
            '@type': 'smc.runResult',
            'gas_used': 1,
            'exit_code': 0,
            'stack': [
              ['num', '0x0'],
              ['num', '-0x1'],
              ['null'],
              [
                'cell',
                {'bytes': content.toBase64()},
              ],
              [
                'cell',
                {'bytes': beginCell().endCell().toBase64()},
              ],
            ],
          },
        }),
      ),
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    final token = await service.jettonMetadata(_master);
    expect(token.name, 'Test Jetton');
    expect(token.symbol, 'TST');
    expect(token.decimals, 9);
  });

  test('semi-chain jetton metadata merges the off-chain URI JSON', () async {
    final content = JettonOnChainMetadata.snakeFormat(
      uri: 'https://metadata.example/jetton.json',
      decimals: 6,
    ).toContent();
    final client = MockClient((request) async {
      if (request.method == 'GET') {
        expect(request.url.toString(), 'https://metadata.example/jetton.json');
        return _json({'name': 'Tether USD', 'symbol': 'USD₮'});
      }
      return _json({
        'ok': true,
        'result': {
          '@type': 'smc.runResult',
          'gas_used': 1,
          'exit_code': 0,
          'stack': [
            ['num', '0x0'],
            ['num', '-0x1'],
            ['null'],
            [
              'cell',
              {'bytes': content.toBase64()},
            ],
            [
              'cell',
              {'bytes': beginCell().endCell().toBase64()},
            ],
          ],
        },
      });
    });
    final service = TonService(
      network: TonNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    final token = await service.jettonMetadata(_master);
    expect(token.name, 'Tether USD');
    expect(token.symbol, 'USD₮');
    expect(token.decimals, 6);
  });

  test('prepareJettonTransfer verifies both wallets and signs', () async {
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final method = body['method'];
      final params = body['params'] as Map<String, dynamic>;
      if (method == 'getWalletInformation') {
        final address = '${params['address']}';
        if (address == account.address) {
          return _walletInfo(active: true, balance: '10000000000');
        }
        if (address == TonAddress(senderJetton).toRawAddress()) {
          return _walletInfo(active: true, balance: '1000000000');
        }
        if (address == TonAddress(recipientJetton).toRawAddress()) {
          return _walletInfo(active: true, balance: '1');
        }
        fail('unexpected account $address');
      }
      expect(method, 'runGetMethod');
      if (params['address'] == account.address) {
        expect(params['method'], 'get_public_key');
        return _runResult([
          ['num', '0x$_publicKeyHex'],
        ]);
      }
      if (params['address'] == _master) {
        expect(params['method'], 'get_wallet_address');
        final stack = params['stack'] as List;
        final ownerSlice = (stack.first as List)[1];
        if (ownerSlice == _ownerSlice(account)) {
          return _runResult([
            [
              'cell',
              {'bytes': _addressCell(senderJetton)},
            ],
          ]);
        }
        if (ownerSlice == _ownerSlice(recipient)) {
          return _runResult([
            [
              'cell',
              {'bytes': _addressCell(recipientJetton)},
            ],
          ]);
        }
        fail('unexpected owner slice');
      }
      if (params['address'] == TonAddress(senderJetton).toRawAddress()) {
        expect(params['method'], 'get_wallet_data');
        return _runResult([
          ['num', '0x0f4240'],
          [
            'cell',
            {'bytes': _addressCell(account.address)},
          ],
          [
            'cell',
            {'bytes': _addressCell(_master)},
          ],
          [
            'cell',
            {'bytes': beginCell().endCell().toBase64()},
          ],
        ]);
      }
      if (params['address'] == TonAddress(recipientJetton).toRawAddress()) {
        expect(params['method'], 'get_wallet_data');
        return _runResult([
          ['num', '0x0'],
          [
            'cell',
            {'bytes': _addressCell(recipient.address)},
          ],
          [
            'cell',
            {'bytes': _addressCell(_master)},
          ],
          [
            'cell',
            {'bytes': beginCell().endCell().toBase64()},
          ],
        ]);
      }
      fail('unexpected runGetMethod ${params['address']}');
    });
    final service = TonService(
      network: TonNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    final plan = await service.prepareJettonTransfer(
      from: account,
      token: defaultTonTokens.single,
      to: recipient.address,
      amount: BigInt.from(500000),
    );
    expect(plan.jettonAmount, BigInt.from(500000));
    expect(plan.attachedTon, BigInt.from(100000000));
    expect(plan.forwardTonAmount, BigInt.from(10000000));
    expect(plan.message.seqno, 88);
    expect(plan.message.includeStateInit, isFalse);
    expect(
      Ed25519Verifier.fromKeyBytes(account.publicKey).verify(
        BytesUtils.fromHexString(plan.message.signingHashHex),
        plan.message.signature,
      ),
      isTrue,
    );
    final external = Message.deserialize(
      Cell.fromBase64(plan.bocBase64).beginParse(),
    );
    expect(external.init, isNull);
  });

  test(
    'prepareJettonTransfer refuses an undeployed recipient wallet',
    () async {
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final method = body['method'];
        final params = body['params'] as Map<String, dynamic>;
        if (method == 'getWalletInformation') {
          final address = '${params['address']}';
          if (address == account.address) {
            return _walletInfo(active: true, balance: '10000000000');
          }
          if (address == TonAddress(senderJetton).toRawAddress()) {
            return _walletInfo(active: true, balance: '1000000000');
          }
          if (address == TonAddress(recipientJetton).toRawAddress()) {
            return _walletInfo(active: false, balance: '0');
          }
          fail('unexpected account $address');
        }
        if (params['address'] == account.address) {
          return _runResult([
            ['num', '0x$_publicKeyHex'],
          ]);
        }
        if (params['address'] == _master) {
          final stack = params['stack'] as List;
          final ownerSlice = (stack.first as List)[1];
          if (ownerSlice == _ownerSlice(account)) {
            return _runResult([
              [
                'cell',
                {'bytes': _addressCell(senderJetton)},
              ],
            ]);
          }
          return _runResult([
            [
              'cell',
              {'bytes': _addressCell(recipientJetton)},
            ],
          ]);
        }
        if (params['address'] == TonAddress(senderJetton).toRawAddress()) {
          return _runResult([
            ['num', '0x0f4240'],
            [
              'cell',
              {'bytes': _addressCell(account.address)},
            ],
            [
              'cell',
              {'bytes': _addressCell(_master)},
            ],
            [
              'cell',
              {'bytes': beginCell().endCell().toBase64()},
            ],
          ]);
        }
        fail('unexpected runGetMethod ${params['address']}');
      });
      final service = TonService(
        network: TonNetworks.mainnet,
        client: client,
        killSwitch: () => false,
      );
      addTearDown(service.dispose);
      await expectLater(
        service.prepareJettonTransfer(
          from: account,
          token: defaultTonTokens.single,
          to: recipient.address,
          amount: BigInt.from(500000),
        ),
        throwsA(
          isA<TonServiceException>().having(
            (error) => error.message,
            'message',
            contains('recipient jetton wallet is not deployed'),
          ),
        ),
      );
    },
  );

  test(
    'prepareJettonTransfer refuses an insufficient jetton balance',
    () async {
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final method = body['method'];
        final params = body['params'] as Map<String, dynamic>;
        if (method == 'getWalletInformation') {
          final address = '${params['address']}';
          if (address == account.address) {
            return _walletInfo(active: true, balance: '10000000000');
          }
          if (address == TonAddress(senderJetton).toRawAddress()) {
            return _walletInfo(active: true, balance: '1');
          }
          fail('unexpected account $address');
        }
        if (params['address'] == account.address) {
          return _runResult([
            ['num', '0x$_publicKeyHex'],
          ]);
        }
        if (params['address'] == _master) {
          return _runResult([
            [
              'cell',
              {'bytes': _addressCell(senderJetton)},
            ],
          ]);
        }
        return _runResult([
          ['num', '0x64'],
          [
            'cell',
            {'bytes': _addressCell(account.address)},
          ],
          [
            'cell',
            {'bytes': _addressCell(_master)},
          ],
          [
            'cell',
            {'bytes': beginCell().endCell().toBase64()},
          ],
        ]);
      });
      final service = TonService(
        network: TonNetworks.mainnet,
        client: client,
        killSwitch: () => false,
      );
      addTearDown(service.dispose);
      await expectLater(
        service.prepareJettonTransfer(
          from: account,
          token: defaultTonTokens.single,
          to: recipient.address,
          amount: BigInt.from(500000),
        ),
        throwsA(isA<TonServiceException>()),
      );
    },
  );

  test('jetton metadata rejects missing decimals without a URI', () async {
    final content = JettonOnChainMetadata.snakeFormat(
      name: 'No Decimals',
      symbol: 'ND',
    ).toContent();
    final service = TonService(
      network: TonNetworks.mainnet,
      client: MockClient(
        (request) async => _json({
          'ok': true,
          'result': {
            '@type': 'smc.runResult',
            'gas_used': 1,
            'exit_code': 0,
            'stack': [
              ['num', '0x0'],
              ['num', '-0x1'],
              ['null'],
              [
                'cell',
                {'bytes': content.toBase64()},
              ],
              [
                'cell',
                {'bytes': beginCell().endCell().toBase64()},
              ],
            ],
          },
        }),
      ),
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.jettonMetadata(_master),
      throwsA(isA<TonServiceException>()),
    );
  });

  test('prepareTransfer refuses a non-v4R2 wallet type', () async {
    final service = TonService(
      network: TonNetworks.mainnet,
      client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['method'], 'getWalletInformation');
        return _json({
          'ok': true,
          'result': {
            'wallet': true,
            'balance': '10000000000',
            'account_state': 'active',
            'wallet_type': 'wallet v3 r2',
            'seqno': 1,
            'wallet_id': 698983191,
            'last_transaction_id': {'lt': '1', 'hash': 'AA=='},
          },
        });
      }),
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.prepareTransfer(
        from: account,
        to: recipient.address,
        amountNano: BigInt.from(1000000000),
      ),
      throwsA(
        isA<TonServiceException>().having(
          (error) => error.message,
          'message',
          contains('only supports wallet v4R2'),
        ),
      ),
    );
  });

  test('prepareTransfer refuses a mismatched on-chain public key', () async {
    final service = TonService(
      network: TonNetworks.mainnet,
      client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['method'] == 'getWalletInformation') {
          return _walletInfo(active: true, balance: '10000000000');
        }
        return _runResult([
          ['num', '0x${'00' * 32}'],
        ]);
      }),
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.prepareTransfer(
        from: account,
        to: recipient.address,
        amountNano: BigInt.from(1000000000),
      ),
      throwsA(
        isA<TonServiceException>().having(
          (error) => error.message,
          'message',
          contains('public key does not match'),
        ),
      ),
    );
  });

  test('jetton reads and signing honour the kill switch', () async {
    final service = TonService(
      network: TonNetworks.mainnet,
      client: MockClient((request) async => fail('no request allowed')),
      killSwitch: () => true,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.jettonMetadata(_master),
      throwsA(isA<TonServiceException>()),
    );
    await expectLater(
      service.prepareJettonTransfer(
        from: account,
        token: defaultTonTokens.single,
        to: recipient.address,
        amount: BigInt.one,
      ),
      throwsA(isA<TonServiceException>()),
    );
  });
}

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: const {'content-type': 'application/json'},
);

http.Response _runResult(List<List<dynamic>> stack) => _json({
  'ok': true,
  'result': {
    '@type': 'smc.runResult',
    'gas_used': 1,
    'exit_code': 0,
    'stack': stack,
  },
});

http.Response _walletInfo({required bool active, required String balance}) =>
    _json({
      'ok': true,
      'result': {
        '@type': 'ext.accounts.walletInformation',
        'wallet': true,
        'balance': balance,
        'account_state': active ? 'active' : 'uninitialized',
        'wallet_type': active ? 'wallet v4 r2' : null,
        'seqno': active ? 88 : 0,
        'wallet_id': 698983191,
        'last_transaction_id': {
          '@type': 'internal.transactionId',
          'lt': '1',
          'hash': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
        },
      },
    });

String _ownerSlice(TonAccount account) =>
    beginCell().storeAddress(TonAddress(account.address)).endCell().toBase64();

String _addressCell(String address) =>
    beginCell().storeAddress(TonAddress(address)).endCell().toBase64();
