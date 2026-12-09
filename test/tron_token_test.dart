import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart'
    show BytesUtils, QuickCrypto, TronVerifier;
import 'package:bnb_wallet_gui/tron/tron_service.dart';
import 'package:bnb_wallet_gui/tron/tron_token.dart';
import 'package:bnb_wallet_gui/tron/tron_wallet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _phrase =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const _ownerHex = '41c8599111f29c1e1e061265b4af93ea1f274ad78a';
const _ownerBodyHex = 'c8599111f29c1e1e061265b4af93ea1f274ad78a';
const _usdtHex = '41a614f803b6fd780986a42c78ec9c7f77e6ded13c';
const _zeroOwnerHex = '410000000000000000000000000000000000000000';
const _realTxId =
    'ce2393173e7ac4ac3fa22b76749e2a1cf33f3e3cfcc84de0454503863659b1e8';
// Real TronGrid mainnet triggersmartcontract response for a 1-unit USDT
// self-transfer. It is used only as an offline structural/signature vector.
const _realRawDataHex =
    '0a027c72220851e9aa241a45ec5d40e0bef2c3a5345aae01081f12a9010a31747970'
    '652e676f6f676c65617069732e636f6d2f70726f746f636f6c2e5472696767657253'
    '6d617274436f6e747261637412740a1541c8599111f29c1e1e061265b4af93ea1f27'
    '4ad78a121541a614f803b6fd780986a42c78ec9c7f77e6ded13c2244a9059cbb0000'
    '00000000000000000000c8599111f29c1e1e061265b4af93ea1f274ad78a00000000'
    '0000000000000000000000000000000000000000000000000000000170dcf0eec3a5'
    '34900180c2d72f';
const _nameAbi =
    '0000000000000000000000000000000000000000000000000000000000000020'
    '000000000000000000000000000000000000000000000000000000000000000a'
    '5465746865722055534400000000000000000000000000000000000000000000';
const _symbolAbi =
    '0000000000000000000000000000000000000000000000000000000000000020'
    '0000000000000000000000000000000000000000000000000000000000000004'
    '5553445400000000000000000000000000000000000000000000000000000000';
const _decimalsAbi =
    '0000000000000000000000000000000000000000000000000000000000000006';
const _transferData =
    'a9059cbb000000000000000000000000c8599111f29c1e1e061265b4af93ea1f274'
    'ad78a0000000000000000000000000000000000000000000000000000000000000'
    '001';

void main() {
  test('only the on-chain verified USDT is a default TRC20', () {
    expect(defaultTronTokens.length, 1);
    final usdt = defaultTronTokens.single;
    expect(usdt.contract, 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t');
    expect(usdt.symbol, 'USDT');
    expect(usdt.name, 'Tether USD');
    expect(usdt.decimals, 6);
    expect(usdt.isDefault, isTrue);
    expect(
      defaultTronTokens.any(
        (token) => token.contract == 'TEkxiTehnzSmSe2XqrBj4w32RUN966rdz8',
      ),
      isFalse,
      reason: 'The supplied USDC contract did not pass on-chain verification.',
    );
  });

  test('balanceOf and transfer calldata are exact', () {
    expect(
      TronTokenAbi.balanceOfData('TUEZSdKsoDHQMeZwihtdoBiN46zxhGWYdH'),
      '70a08231000000000000000000000000$_ownerBodyHex',
    );
    final transfer = TronTokenAbi.transferData(
      'TUEZSdKsoDHQMeZwihtdoBiN46zxhGWYdH',
      BigInt.from(1234567),
    );
    expect(
      transfer,
      'a9059cbb000000000000000000000000$_ownerBodyHex'
      '000000000000000000000000000000000000000000000000000000000012d687',
    );
    expect(
      TronTokenAbi.transferParameter(
        'TUEZSdKsoDHQMeZwihtdoBiN46zxhGWYdH',
        BigInt.from(1234567),
      ),
      transfer.substring(8),
    );
    expect(TronTokenAbi.balanceOfSelector, '70a08231');
    expect(TronTokenAbi.transferSelector, 'a9059cbb');
    expect(TronTokenAbi.nameSelector, '06fdde03');
    expect(TronTokenAbi.symbolSelector, '95d89b41');
    expect(TronTokenAbi.decimalsSelector, '313ce567');
  });

  test('ABI string and uint8 metadata decoding', () {
    expect(TronTokenAbi.decodeString(_nameAbi), 'Tether USD');
    expect(TronTokenAbi.decodeString(_symbolAbi), 'USDT');
    expect(
      TronTokenAbi.decodeString(
        '5553445400000000000000000000000000000000000000000000000000000000',
      ),
      'USDT',
    );
    expect(TronTokenAbi.decodeUint8(_decimalsAbi), 6);
    expect(
      () => TronTokenAbi.decodeUint8(
        '0000000000000000000000000000000000000000000000000000000000000100',
      ),
      throwsA(isA<TronTokenException>()),
    );
    expect(
      () => TronTokenAbi.decodeString('00'),
      throwsA(isA<TronTokenException>()),
    );
  });

  test('accepts and signs the exact node-built TRC20 transaction', () async {
    final account = TronWallet.derive(
      phrase: _phrase,
      network: TronNetworks.mainnet,
    );
    final service = TronService(
      network: TronNetworks.mainnet,
      client: MockClient((request) async {
        expect(request.url.path, '/wallet/triggersmartcontract');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['owner_address'], _ownerHex);
        expect(body['contract_address'], _usdtHex);
        expect(body['function_selector'], 'transfer(address,uint256)');
        expect(body['fee_limit'], 100000000);
        expect(body['call_value'], 0);
        expect(body['visible'], false);
        expect(body['parameter'], _transferData.substring(8));
        return _json(_fakeTriggerResponse());
      }),
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    final plan = await service.buildTokenTransfer(
      from: account,
      token: defaultTronTokens.single,
      to: account.address,
      amount: BigInt.one,
    );
    expect(plan.txId, _realTxId);
    expect(plan.rawDataHex, _realRawDataHex);
    expect(plan.signature.length, 65);
    final digest = QuickCrypto.sha256Hash(
      BytesUtils.fromHexString(_realRawDataHex),
    );
    expect(
      TronVerifier.fromKeyBytes(account.publicKey)
          .verify(digest, plan.signature.sublist(0, 64)),
      isTrue,
    );
    final broadcast = plan.broadcastJson();
    expect(broadcast['txID'], _realTxId);
    expect(broadcast['raw_data_hex'], _realRawDataHex);
    expect((broadcast['signature'] as List).single, plan.signatureHex);
  });

  test('refuses to sign when the session guard fails', () async {
    final account = TronWallet.derive(
      phrase: _phrase,
      network: TronNetworks.mainnet,
    );
    final service = TronService(
      network: TronNetworks.mainnet,
      client: MockClient((request) async => _json(_fakeTriggerResponse())),
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.buildTokenTransfer(
        from: account,
        token: defaultTronTokens.single,
        to: account.address,
        amount: BigInt.one,
        canSign: () => false,
      ),
      throwsA(isA<TronServiceException>()),
    );
  });

  test('rejects a tampered contract, amount or txID before signing', () async {
    final account = TronWallet.derive(
      phrase: _phrase,
      network: TronNetworks.mainnet,
    );
    Future<void> expectRejected(Map<String, dynamic> response) async {
      final service = TronService(
        network: TronNetworks.mainnet,
        client: MockClient((request) async => _json(response)),
        killSwitch: () => false,
      );
      try {
        await expectLater(
          service.buildTokenTransfer(
            from: account,
            token: defaultTronTokens.single,
            to: account.address,
            amount: BigInt.one,
          ),
          throwsA(isA<TronServiceException>()),
        );
      } finally {
        service.dispose();
      }
    }

    final badContract = _fakeTriggerResponse();
    _valueOf(badContract)['contract_address'] = _usdcHex;
    await expectRejected(badContract);

    final badAmount = _fakeTriggerResponse();
    final data = '${_valueOf(badAmount)['data']}';
    _valueOf(badAmount)['data'] = '${data.substring(0, data.length - 1)}2';
    await expectRejected(badAmount);

    final badTxId = _fakeTriggerResponse();
    _transactionOf(badTxId)['txID'] = '0' * 64;
    await expectRejected(badTxId);

    final badHex = _fakeTriggerResponse();
    _transactionOf(badHex)['raw_data_hex'] = _realRawDataHex.replaceFirst(
      _usdtHex,
      _usdcHex,
    );
    await expectRejected(badHex);
  });

  test('reads TRC20 balances and metadata through MockClient', () async {
    final account = TronWallet.derive(
      phrase: _phrase,
      network: TronNetworks.mainnet,
    );
    final client = MockClient((request) async {
      expect(request.url.path, '/wallet/triggerconstantcontract');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (body['function_selector'] == 'balanceOf(address)') {
        expect(body['owner_address'], _ownerHex);
        expect(body['contract_address'], _usdtHex);
        expect(body['parameter'], '000000000000000000000000$_ownerBodyHex');
        return _json({
          'result': {'result': true},
          'constant_result': [
            '000000000000000000000000000000000000000000000000000000000012d687',
          ],
        });
      }
      expect(body['owner_address'], _zeroOwnerHex);
      expect(body['contract_address'], _usdtHex);
      final result = switch (body['function_selector']) {
        'name()' => _nameAbi,
        'symbol()' => _symbolAbi,
        'decimals()' => _decimalsAbi,
        _ => fail('unexpected selector ${body['function_selector']}'),
      };
      return _json({
        'result': {'result': true},
        'constant_result': [result],
      });
    });
    final service = TronService(
      network: TronNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);

    expect(
      await service.tokenBalance(
        account.address,
        defaultTronTokens.single.contract,
      ),
      BigInt.from(1234567),
    );
    final metadata = await service.tokenMetadata(
      defaultTronTokens.single.contract,
    );
    expect(metadata.symbol, 'USDT');
    expect(metadata.name, 'Tether USD');
    expect(metadata.decimals, 6);
    expect(metadata.isDefault, isFalse);
  });

  test('token metadata rejects an empty or failed contract call', () async {
    final service = TronService(
      network: TronNetworks.mainnet,
      client: MockClient(
        (request) async => _json({
          'result': {'result': true},
          'constant_result': <dynamic>[],
        }),
      ),
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.tokenMetadata('TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t'),
      throwsA(isA<TronServiceException>()),
    );
  });

  test('broadcasts and confirms a token transfer', () async {
    final account = TronWallet.derive(
      phrase: _phrase,
      network: TronNetworks.mainnet,
    );
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path == '/wallet/triggersmartcontract') {
        return _json(_fakeTriggerResponse());
      }
      if (path == '/wallet/broadcasttransaction') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['txID'], _realTxId);
        expect(body['raw_data_hex'], _realRawDataHex);
        expect((body['signature'] as List).single.length, 130);
        return _json({'result': true, 'txid': _realTxId});
      }
      if (path == '/walletsolidity/gettransactioninfobyid') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['value'], _realTxId);
        return _json({
          'id': _realTxId,
          'blockNumber': 88700692,
          'fee': 6420000,
          'receipt': {'result': 'SUCCESS'},
        });
      }
      fail('unexpected Tron request: $path');
    });
    final service = TronService(
      network: TronNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    final plan = await service.buildTokenTransfer(
      from: account,
      token: defaultTronTokens.single,
      to: account.address,
      amount: BigInt.one,
    );
    final broadcast = await service.broadcastTokenTransfer(plan);
    expect(broadcast.accepted, isTrue);
    expect(broadcast.txId, _realTxId);
    final confirmation = await service.waitConfirmed(plan.txId);
    expect(confirmation, isNotNull);
    expect(confirmation!.success, isTrue);
    expect(confirmation.blockNumber, 88700692);
    expect(confirmation.feeSun, BigInt.from(6420000));
  });

  test('TRC20 calls honour the kill switch', () async {
    final account = TronWallet.derive(
      phrase: _phrase,
      network: TronNetworks.mainnet,
    );
    final service = TronService(
      network: TronNetworks.mainnet,
      client: MockClient((request) async => fail('no request allowed')),
      killSwitch: () => true,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.tokenBalance(account.address, defaultTronTokens.single.contract),
      throwsA(isA<TronServiceException>()),
    );
    await expectLater(
      service.tokenMetadata(defaultTronTokens.single.contract),
      throwsA(isA<TronServiceException>()),
    );
    await expectLater(
      service.buildTokenTransfer(
        from: account,
        token: defaultTronTokens.single,
        to: account.address,
        amount: BigInt.one,
      ),
      throwsA(isA<TronServiceException>()),
    );
  });
}

const _usdcHex = '413487b63d30b5b2c87fb7ffa8bcfade38eaac1a';

Map<String, dynamic> _fakeTriggerResponse() => {
  'transaction': {
    'raw_data': {
      'ref_block_bytes': '7c72',
      'ref_block_hash': '51e9aa241a45ec5d',
      'expiration': 1796780892000,
      'contract': [
        {
          'parameter': {
            'value': {
              'owner_address': _ownerHex,
              'contract_address': _usdtHex,
              'data':
                  'a9059cbb000000000000000000000000$_ownerBodyHex'
                  '0000000000000000000000000000000000000000000000000000000000000001',
            },
            'type_url': 'type.googleapis.com/protocol.TriggerSmartContract',
          },
          'type': 'TriggerSmartContract',
        },
      ],
      'timestamp': 1796780832860,
      'fee_limit': 100000000,
    },
    'raw_data_hex': _realRawDataHex,
    'txID': _realTxId,
    'visible': false,
  },
  'result': {'result': true},
};

Map<String, dynamic> _transactionOf(Map<String, dynamic> response) =>
    response['transaction'] as Map<String, dynamic>;

Map<String, dynamic> _valueOf(Map<String, dynamic> response) {
  final transaction = _transactionOf(response);
  final rawData = transaction['raw_data'] as Map<String, dynamic>;
  final contract = (rawData['contract'] as List).first as Map<String, dynamic>;
  final parameter = contract['parameter'] as Map<String, dynamic>;
  return parameter['value'] as Map<String, dynamic>;
}

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: const {'content-type': 'application/json'},
);
