import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart'
    show
        Base58Encoder,
        BigintUtils,
        BytesUtils,
        Curves,
        ECDSASignature,
        QuickCrypto,
        Secp256k1PublicKey;
import 'package:bnb_wallet_gui/app_state.dart';
import 'package:bnb_wallet_gui/screens/tron_page.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:bnb_wallet_gui/tron/tron_service.dart';
import 'package:bnb_wallet_gui/tron/tron_wallet.dart';
import 'package:flutter/material.dart' show MaterialApp;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _phrase =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

const _blockId =
    '0000000005497713fad23bbe02a564d2c45d8a45e5c94ddbc94e6602ad55e22d';

void main() {
  testWidgets('Tron page explains when no wallet is unlocked', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppStorage.resetPreferencesForTest();
    await AppStorage.init();
    appState.lockForTest();
    await tester.pumpWidget(const MaterialApp(home: TronPage()));
    await tester.pump();
    expect(find.textContaining('Unlock a wallet'), findsOneWidget);
    expect(find.text('Send TRX'), findsOneWidget);
  });

  test('Tron BIP44 derivation is deterministic and uses coin type 195', () {
    final a = TronWallet.derive(phrase: _phrase, network: TronNetworks.mainnet);
    final b = TronWallet.derive(phrase: _phrase, network: TronNetworks.testnet);
    expect(a.address, 'TUEZSdKsoDHQMeZwihtdoBiN46zxhGWYdH');
    expect(a.addressHex, '41c8599111f29c1e1e061265b4af93ea1f274ad78a');
    expect(a.path, "m/44'/195'/0'/0/0");
    expect(b.address, a.address);
    expect(b.path, a.path);
    expect(a.address.startsWith('T'), isTrue);
    expect(TronWallet.isValidAddress(a.address), isTrue);
    expect(TronWallet.isValidAddress('not-a-tron-address'), isFalse);
  });

  test('a BIP39 passphrase changes the Tron account', () {
    final plain = TronWallet.derive(
      phrase: _phrase,
      network: TronNetworks.mainnet,
    );
    final withPass = TronWallet.derive(
      phrase: _phrase,
      network: TronNetworks.mainnet,
      passphrase: 'extra',
    );
    expect(withPass.address, isNot(plain.address));
  });

  test('a raw secp256k1 key reproduces the derived Tron account', () {
    final derived = TronWallet.derive(
      phrase: _phrase,
      network: TronNetworks.mainnet,
    );
    final imported = TronWallet.fromPrivateKeyHex(
      privateKeyHex: '0x${BytesUtils.toHexString(derived.privateKey)}',
      network: TronNetworks.mainnet,
    );
    expect(imported.address, derived.address);
    expect(imported.addressHex, derived.addressHex);
    expect(imported.path, 'imported-private-key');
  });

  test('Tron address validation rejects bad checksums and prefixes', () {
    final account = TronWallet.derive(
      phrase: _phrase,
      network: TronNetworks.mainnet,
    );
    expect(TronWallet.isValidAddress(account.address), isTrue);
    expect(
      TronWallet.isValidAddress('TUEZSdKsoDHQMeZwihtdoBiN46zxhGWYdI'),
      isFalse,
    );
    expect(
      TronWallet.isValidAddress('0xC8599111F29c1e1E061265b4AF93eA1F274aD78A'),
      isFalse,
    );
    final wrongPrefix = Base58Encoder.checkEncode([
      0x42,
      ...List<int>.filled(20, 1),
    ]);
    expect(TronWallet.isValidAddress(wrongPrefix), isFalse);
  });

  test('TRX amount conversion uses exactly six decimals', () {
    expect(TronWallet.parseTrx('1'), BigInt.from(1000000));
    expect(TronWallet.parseTrx('0.000001'), BigInt.one);
    expect(TronWallet.parseTrx('12.345678'), BigInt.from(12345678));
    expect(TronWallet.formatTrx(BigInt.from(12345678)), '12.345678');
    expect(TronWallet.formatTrx(BigInt.from(1000000)), '1');
    expect(
      () => TronWallet.parseTrx('1.0000001'),
      throwsA(isA<TronWalletException>()),
    );
    expect(
      () => TronWallet.parseTrx('-1'),
      throwsA(isA<TronWalletException>()),
    );
  });

  test(
    'a real mainnet TransferContract matches the manual protobuf layout',
    () {
      const rawHex =
          '0a0276ff220858e6ac5242fd7ff240b887f3c1a5345a69080112650a2d747970652e'
          '676f6f676c65617069732e636f6d2f70726f746f636f6c2e5472616e73666572436f'
          '6e747261637412340a1541212054f6a2d46a2aaff769743e24146afad1a8c3121541'
          '2c1541b0719d0c51b3e96ea4c8c1d3afcc3f06a518c1d3ce9d0370dcc7efc1a534';
      final raw = BytesUtils.fromHexString(rawHex);
      final fields = _parseProto(raw);
      expect(_bytes(fields, 1), BytesUtils.fromHexString('76ff'));
      expect(_bytes(fields, 4), BytesUtils.fromHexString('58e6ac5242fd7ff2'));
      expect(_varint(fields, 8), 1796776707000);
      expect(_varint(fields, 14), 1796776649692);
      final contract = _parseProto(_bytes(fields, 11));
      expect(_varint(contract, 1), 1);
      final any = _parseProto(_bytes(contract, 2));
      expect(
        utf8.decode(_bytes(any, 1)),
        'type.googleapis.com/protocol.TransferContract',
      );
      final transfer = _parseProto(_bytes(any, 2));
      expect(
        BytesUtils.toHexString(_bytes(transfer, 1)),
        '41212054f6a2d46a2aaff769743e24146afad1a8c3',
      );
      expect(
        BytesUtils.toHexString(_bytes(transfer, 2)),
        '412c1541b0719d0c51b3e96ea4c8c1d3afcc3f06a5',
      );
      expect(_varint(transfer, 3), 867412417);
      expect(
        BytesUtils.toHexString(QuickCrypto.sha256Hash(raw)),
        '2198b6e9b5c2b7912c40aee658c2cd5f444912e2dfd3e5acb01ab289d0fd1938',
      );
    },
  );

  test('TransferContract protobuf and 65-byte signature verify offline', () {
    final account = TronWallet.derive(
      phrase: _phrase,
      network: TronNetworks.mainnet,
    );
    final recipient = TronWallet.derive(
      phrase: _phrase,
      network: TronNetworks.mainnet,
      account: 1,
    );
    final amount = BigInt.from(1234567);
    final plan = TronWallet.buildTransfer(
      from: account,
      to: recipient.address,
      amountSun: amount,
      refBlockBytesHex: '7713',
      refBlockHashHex: 'fad23bbe02a564d2',
      expiration: 1796776713000,
      timestamp: 1796776653000,
    );

    final rawFields = _parseProto(plan.rawData);
    expect(_bytes(rawFields, 1), BytesUtils.fromHexString('7713'));
    expect(_bytes(rawFields, 4), BytesUtils.fromHexString('fad23bbe02a564d2'));
    expect(_varint(rawFields, 8), 1796776713000);
    expect(_varint(rawFields, 14), 1796776653000);

    final contractFields = _parseProto(_bytes(rawFields, 11));
    expect(_varint(contractFields, 1), 1); // TransferContract
    final anyFields = _parseProto(_bytes(contractFields, 2));
    expect(
      utf8.decode(_bytes(anyFields, 1)),
      'type.googleapis.com/protocol.TransferContract',
    );
    final transferFields = _parseProto(_bytes(anyFields, 2));
    expect(
      _bytes(transferFields, 1),
      BytesUtils.fromHexString(account.addressHex),
    );
    expect(
      _bytes(transferFields, 2),
      BytesUtils.fromHexString(recipient.addressHex),
    );
    expect(_varint(transferFields, 3), amount.toInt());

    final digest = QuickCrypto.sha256Hash(plan.rawData);
    expect(plan.txId, BytesUtils.toHexString(digest));
    expect(plan.signature.length, 65);
    expect(plan.signature[64], anyOf(0, 1));
    final signature = ECDSASignature.fromBytes(
      plan.signature.sublist(0, 64),
      Curves.generatorSecp256k1,
    );
    final publicKey = Secp256k1PublicKey.fromBytes(account.publicKey);
    expect(
      publicKey.publicKey.verifies(BigintUtils.fromBytes(digest), signature),
      isTrue,
    );
    final recovered = signature.recoverPublicKey(
      digest,
      Curves.generatorSecp256k1,
      plan.signature[64],
    );
    expect(recovered.point, publicKey.point);

    final transactionFields = _parseProto(plan.transactionBytes);
    expect(_bytes(transactionFields, 1), plan.rawData);
    expect(_bytes(transactionFields, 2), plan.signature);

    final broadcast = plan.broadcastJson();
    expect(broadcast['txID'], plan.txId);
    expect(broadcast['raw_data_hex'], plan.rawDataHex);
    expect((broadcast['signature'] as List).single, plan.signatureHex);
    final rawData = broadcast['raw_data'] as Map<String, dynamic>;
    expect(rawData['ref_block_bytes'], '7713');
    expect(rawData['ref_block_hash'], 'fad23bbe02a564d2');
    final contract = (rawData['contract'] as List).single as Map;
    expect(contract['type'], 'TransferContract');
    final parameter = contract['parameter'] as Map;
    expect(
      parameter['type_url'],
      'type.googleapis.com/protocol.TransferContract',
    );
    final value = parameter['value'] as Map;
    expect(value['owner_address'], account.addressHex);
    expect(value['to_address'], recipient.addressHex);
    expect(value['amount'], amount.toInt());
  });

  test('Tron service reads account, block, history and confirms', () async {
    final account = TronWallet.derive(
      phrase: _phrase,
      network: TronNetworks.mainnet,
    );
    final recipient = TronWallet.derive(
      phrase: _phrase,
      network: TronNetworks.mainnet,
      account: 1,
    );
    final plan = TronWallet.buildTransfer(
      from: account,
      to: recipient.address,
      amountSun: BigInt.from(1000000),
      refBlockBytesHex: '7713',
      refBlockHashHex: 'fad23bbe02a564d2',
      expiration: 1796776713000,
      timestamp: 1796776653000,
    );
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path == '/wallet/getaccount') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['address'], account.addressHex);
        return _json({'address': account.addressHex, 'balance': 2500000});
      }
      if (path == '/wallet/getnowblock') {
        return _json({
          'blockID': _blockId,
          'block_header': {
            'raw_data': {'number': 88700691, 'timestamp': 1796776653000},
          },
        });
      }
      if (path == '/v1/accounts/${account.addressHex}/transactions') {
        expect(request.url.queryParameters['only_confirmed'], 'true');
        return _json({
          'success': true,
          'data': [
            {
              'txID': 'a' * 64,
              'blockNumber': 100,
              'block_timestamp': 1700000000000,
              'raw_data': {
                'contract': [
                  {
                    'type': 'TransferContract',
                    'parameter': {
                      'value': {
                        'owner_address': account.addressHex,
                        'to_address': recipient.addressHex,
                        'amount': 1500000,
                      },
                    },
                  },
                ],
              },
              'ret': [
                {'contractRet': 'SUCCESS'},
              ],
            },
            {
              'txID': 'b' * 64,
              'blockNumber': 101,
              'block_timestamp': 1700000100000,
              'raw_data': {
                'contract': [
                  {
                    'type': 'TransferContract',
                    'parameter': {
                      'value': {
                        'owner_address': recipient.addressHex,
                        'to_address': account.addressHex,
                        'amount': 2000000,
                      },
                    },
                  },
                ],
              },
              'ret': [
                {'contractRet': 'SUCCESS'},
              ],
            },
          ],
        });
      }
      if (path == '/wallet/broadcasttransaction') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['txID'], plan.txId);
        expect(body['raw_data_hex'], plan.rawDataHex);
        expect((body['signature'] as List).single, plan.signatureHex);
        return _json({'result': true, 'txid': plan.txId});
      }
      if (path == '/walletsolidity/gettransactioninfobyid') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['value'], plan.txId);
        return _json({'id': plan.txId, 'blockNumber': 88700692, 'fee': 267000});
      }
      fail('unexpected Tron request: $path');
    });
    final service = TronService(
      network: TronNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);

    final info = await service.accountInfo(account.address);
    expect(info.balanceSun, BigInt.from(2500000));
    expect(info.exists, isTrue);
    expect(info.sequence, 0);

    final block = await service.nowBlock();
    expect(block.blockNumber, 88700691);
    expect(block.refBlockBytesHex, '7713');
    expect(block.refBlockHashHex, 'fad23bbe02a564d2');

    final history = await service.history(account.address);
    expect(history.length, 2);
    expect(history.first.direction, 'out');
    expect(history.first.amountSun, BigInt.from(1500000));
    expect(history.first.counterparty, recipient.address);
    expect(history.last.direction, 'in');
    expect(history.last.amountSun, BigInt.from(2000000));
    expect(history.last.success, isTrue);

    final broadcast = await service.broadcastTransaction(plan);
    expect(broadcast.accepted, isTrue);
    expect(broadcast.txId, plan.txId);

    final confirmation = await service.waitConfirmed(plan.txId);
    expect(confirmation, isNotNull);
    expect(confirmation!.success, isTrue);
    expect(confirmation.blockNumber, 88700692);
    expect(confirmation.feeSun, BigInt.from(267000));

    final probe = await service.testNode();
    expect(probe.blockNumber, 88700691);
    expect(probe.endpoint, TronNetworks.mainnet.rpcUrl);
  });

  test('Tron broadcast rejection decodes the node message', () async {
    final account = TronWallet.derive(
      phrase: _phrase,
      network: TronNetworks.mainnet,
    );
    final plan = TronWallet.buildTransfer(
      from: account,
      to: account.address,
      amountSun: BigInt.one,
      refBlockBytesHex: '7713',
      refBlockHashHex: 'fad23bbe02a564d2',
      expiration: 1796776713000,
      timestamp: 1796776653000,
    );
    final message = BytesUtils.toHexString(utf8.encode('bad contract'));
    final client = MockClient(
      (request) async =>
          _json({'code': 'CONTRACT_VALIDATE_ERROR', 'message': message}),
    );
    final service = TronService(
      network: TronNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.broadcastTransaction(plan),
      throwsA(
        isA<TronServiceException>().having(
          (error) => error.message,
          'message',
          allOf(contains('CONTRACT_VALIDATE_ERROR'), contains('bad contract')),
        ),
      ),
    );
  });

  test('Tron service honours the kill switch', () async {
    final service = TronService(
      network: TronNetworks.mainnet,
      client: MockClient((request) async => fail('no request allowed')),
      killSwitch: () => true,
    );
    addTearDown(service.dispose);
    await expectLater(service.testNode(), throwsA(isA<TronServiceException>()));
    await expectLater(
      service.accountInfo('TUEZSdKsoDHQMeZwihtdoBiN46zxhGWYdH'),
      throwsA(isA<TronServiceException>()),
    );
  });
}

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: const {'content-type': 'application/json'},
);

class _ProtoField {
  const _ProtoField(this.number, this.wireType, this.varint, this.bytes);
  final int number;
  final int wireType;
  final int? varint;
  final List<int>? bytes;
}

List<_ProtoField> _parseProto(List<int> data) {
  final fields = <_ProtoField>[];
  var index = 0;
  while (index < data.length) {
    final (tag, afterTag) = _readVarint(data, index);
    index = afterTag;
    final number = tag >> 3;
    final wireType = tag & 7;
    if (wireType == 0) {
      final (value, afterValue) = _readVarint(data, index);
      fields.add(_ProtoField(number, wireType, value, null));
      index = afterValue;
    } else if (wireType == 2) {
      final (length, afterLength) = _readVarint(data, index);
      final start = afterLength;
      final end = start + length;
      expect(end <= data.length, isTrue);
      fields.add(_ProtoField(number, wireType, null, data.sublist(start, end)));
      index = end;
    } else {
      fail('unexpected protobuf wire type $wireType');
    }
  }
  return fields;
}

(int, int) _readVarint(List<int> data, int offset) {
  var result = 0;
  var shift = 0;
  var index = offset;
  while (true) {
    expect(index < data.length, isTrue);
    final byte = data[index++];
    result |= (byte & 0x7f) << shift;
    if (byte & 0x80 == 0) return (result, index);
    shift += 7;
    expect(shift <= 63, isTrue);
  }
}

_ProtoField _field(List<_ProtoField> fields, int number) =>
    fields.firstWhere((field) => field.number == number);

int _varint(List<_ProtoField> fields, int number) =>
    _field(fields, number).varint!;

List<int> _bytes(List<_ProtoField> fields, int number) =>
    _field(fields, number).bytes!;
