import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart'
    show Base58Encoder, Ed25519Verifier;
import 'package:bnb_wallet_gui/solana/solana_service.dart';
import 'package:bnb_wallet_gui/solana/solana_token.dart';
import 'package:bnb_wallet_gui/solana/solana_wallet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _phrase =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

void main() {
  test('Solana derivation is deterministic and valid', () {
    final a = SolanaWallet.derive(
      phrase: _phrase,
      network: SolanaNetworks.mainnet,
    );
    final b = SolanaWallet.derive(
      phrase: _phrase,
      network: SolanaNetworks.mainnet,
    );
    expect(a.address, b.address);
    expect(a.path, "m/44'/501'/0'/0'");
    expect(SolanaWallet.isValidAddress(a.address), isTrue);
    expect(SolanaWallet.isValidAddress('not-a-solana-address'), isFalse);
  });

  test('a BIP39 passphrase changes the Solana account', () {
    final a = SolanaWallet.derive(
      phrase: _phrase,
      network: SolanaNetworks.mainnet,
    );
    final b = SolanaWallet.derive(
      phrase: _phrase,
      network: SolanaNetworks.mainnet,
      passphrase: 'extra',
    );
    expect(a.address, isNot(b.address));
  });

  test('raw private key reproduces the derived Solana account', () {
    final a = SolanaWallet.derive(
      phrase: _phrase,
      network: SolanaNetworks.mainnet,
    );
    final b = SolanaWallet.fromPrivateKeyBytes(
      privateKey: a.privateKey,
      network: SolanaNetworks.mainnet,
    );
    expect(b.address, a.address);
    expect(b.path, 'imported-private-key');
  });

  test('SOL amount conversion uses nine decimals', () {
    expect(SolanaWallet.parseSol('1.5'), BigInt.from(1500000000));
    expect(SolanaWallet.parseSol('0.000000001'), BigInt.one);
    expect(SolanaWallet.formatSol(BigInt.from(1500000000)), '1.5');
    expect(
      () => SolanaWallet.parseSol('1.0000000001'),
      throwsA(isA<SolanaWalletException>()),
    );
  });

  test('legacy transfer bytes carry one valid signature', () {
    final account = SolanaWallet.derive(
      phrase: _phrase,
      network: SolanaNetworks.mainnet,
    );
    final recipient = SolanaWallet.derive(
      phrase: _phrase,
      network: SolanaNetworks.mainnet,
      account: 1,
    );
    final blockhash = Base58Encoder.encode(List<int>.filled(32, 7));
    final plan = SolanaWallet.buildTransfer(
      from: account,
      to: recipient.address,
      lamports: BigInt.from(12345),
      blockhash: blockhash,
    );
    final raw = base64Decode(plan.base64Transaction);
    expect(raw[0], 1); // one signature
    final signature = raw.sublist(1, 65);
    expect(signature.length, 64);
    final publicKey = account.publicKey.length == 33
        ? account.publicKey.sublist(1)
        : account.publicKey;
    expect(
      Ed25519Verifier.fromKeyBytes(publicKey).verify(plan.message, signature),
      isTrue,
    );
    expect(raw.length, 1 + 64 + plan.message.length);
  });

  test('SPL token transfer bytes carry one valid signature', () {
    final account = SolanaWallet.derive(
      phrase: _phrase,
      network: SolanaNetworks.mainnet,
    );
    final source = Base58Encoder.encode(List<int>.filled(32, 5));
    final destination = Base58Encoder.encode(List<int>.filled(32, 6));
    final blockhash = Base58Encoder.encode(List<int>.filled(32, 7));
    final plan = SolanaWallet.buildTokenTransfer(
      from: account,
      sourceTokenAccount: source,
      destinationTokenAccount: destination,
      amount: BigInt.from(1000000),
      blockhash: blockhash,
    );
    final raw = base64Decode(plan.base64Transaction);
    expect(raw[0], 1);
    final signature = raw.sublist(1, 65);
    final publicKey = account.publicKey.length == 33
        ? account.publicKey.sublist(1)
        : account.publicKey;
    expect(
      Ed25519Verifier.fromKeyBytes(publicKey).verify(plan.message, signature),
      isTrue,
    );
  });

  test('SPL token balances use the mint filter', () async {
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['method'], 'getTokenAccountsByOwner');
      final params = body['params'] as List;
      final filter = params[1] as Map;
      final mint = filter['mint'];
      final value = mint == defaultSolanaTokens.first.mint
          ? [
              {
                'pubkey': Base58Encoder.encode(List<int>.filled(32, 9)),
                'account': {
                  'data': {
                    'parsed': {
                      'info': {
                        'tokenAmount': {'amount': '1234500'},
                      },
                    },
                  },
                },
              },
            ]
          : <dynamic>[];
      return http.Response(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': body['id'],
          'result': {'value': value},
        }),
        200,
      );
    });
    final service = SolanaService(
      network: SolanaNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    final rows = await service.tokenBalances(
      '11111111111111111111111111111111',
      defaultSolanaTokens,
    );
    expect(rows.first.amount, BigInt.from(1234500));
    expect(rows.first.hasAccount, isTrue);
    expect(rows.last.hasAccount, isFalse);
  });

  test('Solana service reads balance, history and health', () async {
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final method = body['method'];
      final result = switch (method) {
        'getHealth' => 'ok',
        'getBalance' => {
          'context': {'slot': 1},
          'value': 2500000000,
        },
        'getSignaturesForAddress' => [
          {
            'signature': '5' * 64,
            'slot': 42,
            'blockTime': 1700000000,
            'err': null,
            'memo': null,
          },
        ],
        _ => null,
      };
      return http.Response(
        jsonEncode({'jsonrpc': '2.0', 'id': body['id'], 'result': result}),
        200,
      );
    });
    final service = SolanaService(
      network: SolanaNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    expect(
      await service.balance('11111111111111111111111111111111'),
      BigInt.from(2500000000),
    );
    final history = await service.history('11111111111111111111111111111111');
    expect(history.single.slot, 42);
    expect((await service.testNode()).latencyMs, greaterThanOrEqualTo(0));
  });

  test('Solana service honours the kill switch', () async {
    final service = SolanaService(
      network: SolanaNetworks.mainnet,
      client: MockClient((request) async => fail('no request allowed')),
      killSwitch: () => true,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.latestBlockhash(),
      throwsA(isA<SolanaServiceException>()),
    );
  });
}
