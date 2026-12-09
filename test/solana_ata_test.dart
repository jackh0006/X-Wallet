import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart'
    show Base58Decoder, BytesUtils, Ed25519Verifier;
import 'package:bnb_wallet_gui/solana/solana_service.dart';
import 'package:bnb_wallet_gui/solana/solana_wallet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _owner1 = '4vJ9JU1bJJE96FWSJKvHsmmFADCg4gpZQff4P3bkLKi';
const _owner2 = '9hSR6S7WPtxmTojgo6GG3k4yDPecgJY292j7xrsUGWBu';
const _usdc = 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v';
const _usdt = 'Es9vMFrzaCERmJfrF4H2FYD4KCoNkY11McCe8BenwNYB';
const _mint3 = 'CktRuQ2mttgRGkXJtyksdKHjUdc2C4TgDzyB98oEzy8';
const _accountAddress = 'EdmxWPmx2WH6WgFfTdu9xfkYf3k1g5wD1zccTVySEEh1';
const _sourceAta = 'FHPASu6WrzXmbm5NbAQy9BxwX5naUHKn5z8ycurGoSX';
const _destinationAta = 'ASZ2TDDNJG2n42TxAezqNNzwWipykHrENDKMCoLKgzup';
const _blockhash = 'US517G5965aydkZ46HS38QLi7UQiSojurfbQfKCELFx';
// Generated independently with @solana/spl-token 0.4.15 / @solana/web3.js
// 1.99.0 for createAssociatedTokenAccountIdempotentInstruction + transfer.
const _messageHex =
    '01000508ca93ac1705187071d67b83c7ff0efe8108e8ec4530575d7726879333dbdabe'
    '7c8c44e9d38b41f92aa43304403b102445b7dc8f89cb7d910c2d354b4ffe7a7e1303a8'
    'a796f9bc0b1e8f53a8e3be0750a852b729e4b88267422379d6d885431ee88c97258f4e'
    '2489f1bb3d1029148e0d830b5a1399daff1084048e7bd8dbe9f8598139770ea87d175f'
    '56a35466c34c7ecccb8d8a91b4ee37a25df60f5b8fc9b394c6fa7af3bedbad3a3d65f3'
    '6aabc97431b1bbe4c2d2f6e0e47ca60203452f5d610000000000000000000000000000'
    '00000000000000000000000000000000000006ddf6e1d765a193d9cbe146ceeb79ac1c'
    'b485ed5f5b37913a8cf5857eff00a90707070707070707070707070707070707070707'
    '07070707070707070707070702030600010405060701010703020100090387d6120000'
    '000000';

void main() {
  test('ATA derivation matches @solana/spl-token vectors', () {
    final vectors = <(String, String, String, int)>[
      (_owner1, _usdc, 'Gs6NxmndAL3PULGZeYUHCknpMdDVbL46eFCBh856p5z6', 255),
      (_owner1, _usdt, 'GTEpgDjN2GXo8UHxi5hiQS8u1EDDw5a6YPs3BiGH6vXp', 249),
      (_owner1, _mint3, 'HwD4QpS4bsutLbWZWhbmFUZfkXC5Au1DbkzYEzjDgps8', 254),
      (_owner2, _usdc, _destinationAta, 255),
      (_owner2, _usdt, 'd6vx69n6GgKN5VzSUhsT7KTa1whdVfgp777DVGyYD62', 255),
      (_owner2, _mint3, 'Hdzo2pKx5a3XznXyR3xDiBrpEwybpKLcYYd81BrkcTZq', 254),
    ];
    for (final vector in vectors) {
      final ata = SolanaWallet.associatedTokenAddress(
        owner: vector.$1,
        mint: vector.$2,
      );
      expect(ata.address, vector.$3);
      expect(ata.bump, vector.$4);
      expect(SolanaWallet.isOnCurve(ata.hash), isFalse);
    }
  });

  test('ed25519 on-curve check matches @solana/web3.js', () {
    final vectors = <String, (String, bool)>{
      'basepoint': (
        '5866666666666666666666666666666666666666666666666666666666666666',
        true,
      ),
      'zero': ('00' * 32, true),
      'identity': ('01${'00' * 31}', true),
      'noncanonical': ('ed${'ff' * 30}7f', false),
      'negativezero': ('${'00' * 31}80', true),
      'random0': (
        '0ac877d548f888c9b0eacab31c9fa5ad384a70bb1e80b1d42a5974033908b01c',
        false,
      ),
      'random1': (
        'd74899a84ad077e42b5afc684c3dc66f867e0d18c7d74ecf48fffdabfb3f936b',
        true,
      ),
      'random2': (
        'bb4a83dd6cdc5374bbeb119fa70aec623a59ec2f1063cbb8928a37ac46ed302d',
        false,
      ),
      'random3': (
        'd80384f285a2735982efbca8c38b06f3db7ac3189cdd4ffb4f1bca507b9e720e',
        true,
      ),
      'random4': (
        '09634b78666c808506f3b25d52c5ed4e3e4320d0c962c12315686cc7c7b6f733',
        false,
      ),
      'random5': (
        '4876386feac9cba3845c4cdb7d70817174d473147454c5eea72830c9a03c71d8',
        true,
      ),
      'random6': (
        '731edfbb1ba1eb9a509e0235a7fc62f716cbfc62aba70ce3d9b56f7575dd9e97',
        true,
      ),
      'random7': (
        '3c71581eca689f69ff0b190e67fb9bb0d92b4fa34c8569c74ba77c5bce07ea0f',
        true,
      ),
    };
    for (final entry in vectors.entries) {
      expect(
        SolanaWallet.isOnCurve(BytesUtils.fromHexString(entry.value.$1)),
        entry.value.$2,
        reason: entry.key,
      );
    }
    expect(
      SolanaWallet.isOnCurve(Base58Decoder.decode(_destinationAta)),
      isFalse,
      reason: 'ATA must be off-curve',
    );
  });

  test('create ATA + transfer message matches @solana/spl-token vector', () {
    final account = SolanaWallet.fromPrivateKeyBytes(
      privateKey: List<int>.filled(32, 4),
      network: SolanaNetworks.mainnet,
    );
    expect(account.address, _accountAddress);
    final plan = SolanaWallet.buildTokenTransfer(
      from: account,
      sourceTokenAccount: _sourceAta,
      destinationTokenAccount: _destinationAta,
      destinationOwner: _owner2,
      mint: _usdc,
      amount: BigInt.from(1234567),
      blockhash: _blockhash,
      createDestinationAta: true,
    );
    expect(BytesUtils.toHexString(plan.message), _messageHex);
    expect(plan.createdAta, isTrue);
    final publicKey = account.publicKey.length == 33
        ? account.publicKey.sublist(1)
        : account.publicKey;
    expect(
      Ed25519Verifier.fromKeyBytes(publicKey)
          .verify(plan.message, Base58Decoder.decode(plan.signature)),
      isTrue,
    );
  });

  test('ATA creation refuses a destination that is not the derived ATA', () {
    final account = SolanaWallet.fromPrivateKeyBytes(
      privateKey: List<int>.filled(32, 4),
      network: SolanaNetworks.mainnet,
    );
    expect(
      () => SolanaWallet.buildTokenTransfer(
        from: account,
        sourceTokenAccount: _sourceAta,
        destinationTokenAccount: _sourceAta,
        destinationOwner: _owner2,
        mint: _usdc,
        amount: BigInt.one,
        blockhash: _blockhash,
        createDestinationAta: true,
      ),
      throwsA(isA<SolanaWalletException>()),
    );
  });

  test('token send SOL cost includes fee and optional ATA rent', () {
    final rent = BigInt.from(1488440);
    expect(
      SolanaWallet.tokenSendSolCost(rentLamports: rent, createAta: true),
      BigInt.from(1493440),
    );
    expect(
      SolanaWallet.tokenSendSolCost(rentLamports: rent, createAta: false),
      BigInt.from(5000),
    );
    expect(
      SolanaWallet.canPayTokenSend(
        solBalance: BigInt.from(1493440),
        rentLamports: rent,
        createAta: true,
      ),
      isTrue,
    );
    expect(
      SolanaWallet.canPayTokenSend(
        solBalance: BigInt.from(1493439),
        rentLamports: rent,
        createAta: true,
      ),
      isFalse,
    );
    expect(
      SolanaWallet.canPayTokenSend(
        solBalance: BigInt.from(5000),
        rentLamports: rent,
        createAta: false,
      ),
      isTrue,
    );
  });

  test('Solana service checks ATA existence and rent', () async {
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (body['method'] == 'getAccountInfo') {
        expect(body['params'], [
          _destinationAta,
          {'encoding': 'base64'},
        ]);
        return _json({
          'result': {
            'value': {
              'data': ['', 'base64'],
            },
          },
        });
      }
      expect(body['method'], 'getMinimumBalanceForRentExemption');
      expect(body['params'], [165]);
      return _json({'result': 1488440});
    });
    final service = SolanaService(
      network: SolanaNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    expect(await service.accountExists(_destinationAta), isTrue);
    expect(
      await service.minimumBalanceForRentExemption(165),
      BigInt.from(1488440),
    );
  });

  test('Solana service returns false for a missing account', () async {
    final service = SolanaService(
      network: SolanaNetworks.mainnet,
      client: MockClient(
        (request) async => _json({
          'result': {'value': null},
        }),
      ),
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    expect(await service.accountExists(_destinationAta), isFalse);
  });

  test('ATA lookup honours the kill switch', () async {
    final service = SolanaService(
      network: SolanaNetworks.mainnet,
      client: MockClient((request) async => fail('no request allowed')),
      killSwitch: () => true,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.accountExists(_destinationAta),
      throwsA(isA<SolanaServiceException>()),
    );
    await expectLater(
      service.minimumBalanceForRentExemption(165),
      throwsA(isA<SolanaServiceException>()),
    );
  });
}

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: const {'content-type': 'application/json'},
);
