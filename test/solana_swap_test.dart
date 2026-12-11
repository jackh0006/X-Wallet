import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart'
    show BytesUtils, Ed25519Verifier;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:bnb_wallet_gui/net/native_node_log.dart';
import 'package:bnb_wallet_gui/solana/jupiter_swap.dart';
import 'package:bnb_wallet_gui/solana/solana_service.dart';
import 'package:bnb_wallet_gui/solana/solana_token.dart';
import 'package:bnb_wallet_gui/solana/solana_versioned_tx.dart';
import 'package:bnb_wallet_gui/solana/solana_wallet.dart';

const _sol = solanaSolMint;
const _usdc = 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v';
const _usdt = 'Es9vMFrzaCERmJfrF4H2FYD4KCoNkY11McCe8BenwNYB';
const _payer = '9C6hybhQ6Aycep9jaUnP6uL9ZYvDjUp1aSkFWPUFJtpj';
const _tableKey = '7kuT1dfMhUysWcLEV1eYk8ir7RTjszHmsUdrrPQNThcv';
const _blockhash = 'JEJUoGfGEPTZ1XTwN39dYdFxYxDiDaSKVNy5qYWJmZt3';
const _signatureBase58 =
    '59sgTCi2yqiVXQkh2hQ89rTdZatkK8yknZTKxVFCwWVsM6Y7viSEgnqRZiAnhFN1'
    'AGrMSHcu6KkVtebtxaKCTxC8';

const _messageHex =
    '800100020479b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad0496'
    '64000000000000000000000000000000000000000000000000000000000000000006ddf6'
    'e1d765a193d9cbe146ceeb79ac1cb485ed5f5b37913a8cf5857eff00a9c8c7c6c5c4c3c2'
    'c1c0bfbebdbcbbbab9b8b7b6b5b4b3b2b1b0afaeadacabaaa9fffefdfcfbfaf9f8f7f6f5'
    'f4f3f2f1f0efeeedecebeae9e8e7e6e5e4e3e2e1e0010204000304050603010203040501'
    '6465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f8081828302000101'
    '02';

const _unsignedBase64 =
    'AQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAACAAQACBHm1Vi6P5lT5QHixEuipi6eQH4U65pW+1+DjkQut'
    'BJZkAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAG3fbh12Whk9nL4UbO63m'
    'sHLSF7V9bN5E6jPWFfv8AqcjHxsXEw8LBwL++vby7urm4t7a1tLOysbCvrq2sq6qp//79'
    '/Pv6+fj39vX08/Lx8O/u7ezr6uno5+bl5OPi4eABAgQAAwQFBgMBAgMEBQFkZWZnaGlqa2'
    'xtbm9wcXJzdHV2d3h5ent8fX5/gIGCgwIAAQEC';

const _signedBase64 =
    'Ac+4bV8vFLw9aWYsGA05re8ajXKwnyVhYAM1H65yEw0iBUjrsWxNC6OKZ7/2EAPkNp7'
    'zegZkoTdqHQudaZWZlQGAAQACBHm1Vi6P5lT5QHixEuipi6eQH4U65pW+1+DjkQutBJZk'
    'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAG3fbh12Whk9nL4UbO63msHLSF7'
    'V9bN5E6jPWFfv8AqcjHxsXEw8LBwL++vby7urm4t7a1tLOysbCvrq2sq6qp//79/Pv6+f'
    'j39vX08/Lx8O/u7ezr6uno5+bl5OPi4eABAgQAAwQFBgMBAgMEBQFkZWZnaGlqa2xtbm9w'
    'cXJzdHV2d3h5ent8fX5/gIGCgwIAAQEC';

// Real Jupiter v0 transaction returned by the live lite-api swap endpoint.
// It is unsigned, has one address-table lookup, and is only parsed here.
const _jupiterSampleBase64 =
    'AQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
    'AAAAAAAAAAAAAAAAAAACAAQAHCkFXsFgPMcX85EpiWC28+deO51lDoISjk7NQNo0iiZMI'
    'DIo0jvGaYqVgkJqRQnYI/x03vmN6PeniyZPxc/ViJDagBM8V/DQ1tnL1jVtxmyKVxsZgJ'
    'YEKSYqCLgmT7w7l9AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAwZGb+UhFzL'
    '/7K26csOb57yM5bvF9xJrLEObOkAAAAAEedVb8jHAbu50xW7OaBUH/bGy3qP0jlECsc2iVr'
    'wTjwbd9uHXZaGT2cvhRs7reawctIXtX1s3kTqM9YV+/wCpNZtjiLgkUYJsu4O7lCF6+WWG'
    'CGKfgWNPCiRJ3mtQnHaCRl5O14WI3iAqgtVQXuCVNuD9VqJEjxLu1wDbTc/Kl7Q/+if11/Z'
    'KdMCbHylYed5LCas238ndUUsyGqezjOXosUKwl3WLTvNqTAmNoOyTAVd13/gqoaCosvNgRG'
    'QAB9kGBAAFAj80AQAEAAkDKE4AAAAAAAADAgABDAIAAAAA4fUFAAAAAAYBAQERBRkGAAECB'
    'RAFCQUPAAsMCgECBgYNEA4RBQcIJOUXy5d6460qAQAAAM0BZAABAOH1BQAAAAD2Ll8AAAAA'
    'ADIAAAYDAQAAAQkBaqnD6zW9JDo+H+KAaN7anlH5OQXEZKvnbsMiY28t+NkDgIWEBRB/gnGH';

void main() {
  final account = SolanaWallet.fromPrivateKeyBytes(
    privateKey: List<int>.generate(32, (i) => i + 1),
    network: SolanaNetworks.mainnet,
  );

  test('web3.js v0 fixture parses every field and lookup', () {
    final tx = SolanaVersionedTransaction.parse(_unsignedBase64);
    expect(tx.version, 0);
    expect(tx.signatureCount, 1);
    expect(tx.header.requiredSignatures, 1);
    expect(tx.header.readonlySigned, 0);
    expect(tx.header.readonlyUnsigned, 2);
    expect(tx.feePayerAddress, _payer);
    expect(tx.blockhash, _blockhash);
    expect(tx.staticAccountKeys.length, 4);
    expect(tx.instructions.length, 1);
    expect(tx.instructions.single.programIdIndex, 2);
    expect(tx.instructions.single.accountKeyIndexes, [0, 3, 4, 5]);
    expect(tx.instructions.single.data, [3, 1, 2, 3, 4, 5]);
    expect(tx.addressTableLookups.length, 1);
    final lookup = tx.addressTableLookups.single;
    expect(lookup.accountKeyAddress, _tableKey);
    expect(lookup.writableIndexes, [0, 1]);
    expect(lookup.readonlyIndexes, [2]);
    expect(tx.totalAccountKeys, 7);
    expect(BytesUtils.toHexString(tx.messageBytes), _messageHex);
    expect(tx.isUnsigned, isTrue);
  });

  test('web3.js fixture signs the exact fee-payer slot', () {
    final tx = SolanaVersionedTransaction.parse(_unsignedBase64);
    final signed = tx.signForFeePayer(account: account);
    expect(signed.signature, _signatureBase58);
    expect(signed.base64Transaction, _signedBase64);
    expect(
      Ed25519Verifier.fromKeyBytes(_publicKey(account))
          .verify(signed.message, signed.signatureBytes),
      isTrue,
    );
    final reparsed = SolanaVersionedTransaction.parse(signed.base64Transaction);
    expect(reparsed.isUnsigned, isFalse);
    expect(reparsed.signatures.first, signed.signatureBytes);
    expect(reparsed.messageBytes, tx.messageBytes);
    expect(
      reparsed.verifyFeePayerSignature(publicKey: account.publicKey),
      isTrue,
    );
  });

  test('real Jupiter v0 transaction parses its lookups and instructions', () {
    final tx = SolanaVersionedTransaction.parse(_jupiterSampleBase64);
    expect(tx.version, 0);
    expect(tx.signatureCount, 1);
    expect(tx.feePayerAddress, '5Q544fKrFoe6tsEbD7S8EmxGTJYAKtTVhAW5Q5pge4j1');
    expect(tx.staticAccountKeys.length, 10);
    expect(tx.instructions.length, 6);
    expect(tx.addressTableLookups.length, 1);
    expect(tx.addressTableLookups.single.writableIndexes.length, 3);
    expect(tx.addressTableLookups.single.readonlyIndexes.length, 5);
    expect(tx.totalAccountKeys, 18);
    expect(tx.isUnsigned, isTrue);
  });

  test('tampered signed message or signature fails verification', () {
    final signed = SolanaVersionedTransaction.parse(_signedBase64);
    final publicKey = _publicKey(account);
    expect(signed.verifyFeePayerSignature(publicKey: publicKey), isTrue);

    final messageTampered = List<int>.from(base64Decode(_signedBase64));
    messageTampered[signed.messageStart + 10] ^= 0x01;
    final tamperedMessage = SolanaVersionedTransaction.parse(
      base64Encode(messageTampered),
    );
    expect(
      tamperedMessage.verifyFeePayerSignature(publicKey: publicKey),
      isFalse,
    );

    final signatureTampered = List<int>.from(base64Decode(_signedBase64));
    signatureTampered[signed.signatureStart] ^= 0x01;
    final tamperedSignature = SolanaVersionedTransaction.parse(
      base64Encode(signatureTampered),
    );
    expect(
      tamperedSignature.verifyFeePayerSignature(publicKey: publicKey),
      isFalse,
    );
  });

  test('fee-payer mismatch and already-signed transactions are rejected', () {
    final other = SolanaWallet.fromPrivateKeyBytes(
      privateKey: List<int>.filled(32, 9),
      network: SolanaNetworks.mainnet,
    );
    expect(
      () =>
          SolanaVersionedTransaction.parse(_unsignedBase64)
              .signForFeePayer(account: other),
      throwsA(isA<SolanaWalletException>()),
    );
    expect(
      () =>
          SolanaVersionedTransaction.parse(_signedBase64)
              .signForFeePayer(account: account),
      throwsA(isA<SolanaWalletException>()),
    );
  });

  test('unsupported version and trailing bytes are rejected', () {
    final tx = SolanaVersionedTransaction.parse(_unsignedBase64);
    final unsupported = List<int>.from(base64Decode(_unsignedBase64));
    unsupported[tx.messageStart] = 0x81;
    expect(
      () => SolanaVersionedTransaction.parse(base64Encode(unsupported)),
      throwsA(isA<SolanaWalletException>()),
    );

    final trailing = List<int>.from(base64Decode(_unsignedBase64))..add(0);
    expect(
      () => SolanaVersionedTransaction.parse(base64Encode(trailing)),
      throwsA(isA<SolanaWalletException>()),
    );
  });

  test('Jupiter quote validates min received, slippage and route', () {
    final quote = JupiterQuote.fromJson(
      _quoteFixture(),
      endpoint: JupiterSwapService.defaultBases.first,
      expectedInputMint: _sol,
      expectedOutputMint: _usdc,
      requestedAmount: BigInt.from(100000000),
      requestedSlippageBps: 50,
    );
    expect(quote.inAmount, BigInt.from(100000000));
    expect(quote.outAmount, BigInt.from(6238541));
    expect(quote.minimumReceived, BigInt.from(6207349));
    expect(quote.slippageBps, 50);
    expect(quote.routePlan.length, 2);
    expect(quote.routePlan.first.label, 'Meteora DLMM Pro');
    expect(quote.routePlan.last.label, 'Byreal');
    expect(quote.priceImpact, closeTo(0.000163250493155319, 1e-18));
    expect(quote.endpoint, JupiterSwapService.defaultBases.first);

    final badThreshold = _quoteFixture();
    badThreshold['otherAmountThreshold'] = '7000000';
    expect(
      () => JupiterQuote.fromJson(
        badThreshold,
        endpoint: quote.endpoint,
        expectedInputMint: _sol,
        expectedOutputMint: _usdc,
        requestedAmount: BigInt.from(100000000),
        requestedSlippageBps: 50,
      ),
      throwsA(isA<JupiterSwapException>()),
    );

    final badSlippage = _quoteFixture();
    badSlippage['slippageBps'] = 100;
    expect(
      () => JupiterQuote.fromJson(
        badSlippage,
        endpoint: quote.endpoint,
        expectedInputMint: _sol,
        expectedOutputMint: _usdc,
        requestedAmount: BigInt.from(100000000),
        requestedSlippageBps: 50,
      ),
      throwsA(isA<JupiterSwapException>()),
    );
  });

  test('Jupiter uses the current lite v1 quote path', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add(request.url.toString());
      expect(request.url.host, 'lite-api.jup.ag');
      expect(request.url.path, '/swap/v1/quote');
      return http.Response(jsonEncode(_quoteFixture()), 200);
    });
    final service = JupiterSwapService(client: client, killSwitch: () => false);
    addTearDown(service.dispose);
    NativeNodeLog.instance.clear();
    final quote = await service.quote(
      inputMint: _sol,
      outputMint: _usdc,
      amount: BigInt.from(100000000),
      slippageBps: 50,
    );
    expect(quote.endpoint, 'https://lite-api.jup.ag/swap/v1');
    expect(calls.length, 1);
    final log = NativeNodeLog.instance.forChain('solana-mainnet');
    expect(log, hasLength(1));
    expect(log.single.method, 'jupiter quote');
    expect(log.single.ok, isTrue);
  });

  test('Jupiter quote falls back from lite to v6 at runtime', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add(request.url.toString());
      if (request.url.host == 'lite-api.jup.ag') {
        return http.Response('{"error":"unavailable"}', 404);
      }
      expect(request.url.host, 'quote-api.jup.ag');
      expect(request.url.path, '/v6/quote');
      return http.Response(jsonEncode(_quoteFixture()), 200);
    });
    final service = JupiterSwapService(client: client, killSwitch: () => false);
    addTearDown(service.dispose);
    final quote = await service.quote(
      inputMint: _sol,
      outputMint: _usdc,
      amount: BigInt.from(100000000),
      slippageBps: 50,
    );
    expect(quote.endpoint, 'https://quote-api.jup.ag/v6');
    expect(calls.length, 2);
    expect(calls.first, contains('/swap/v1/quote'));
  });

  test('Jupiter swap falls back and parses the unsigned transaction', () async {
    final quote = JupiterQuote.fromJson(
      _quoteFixture(),
      endpoint: JupiterSwapService.defaultBases.first,
      expectedInputMint: _sol,
      expectedOutputMint: _usdc,
      requestedAmount: BigInt.from(100000000),
      requestedSlippageBps: 50,
    );
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url}');
      if (request.url.host == 'lite-api.jup.ag') {
        return http.Response('{"error":"unavailable"}', 500);
      }
      expect(request.method, 'POST');
      expect(request.url.path, '/v6/swap');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['userPublicKey'], _payer);
      expect(body['wrapAndUnwrapSol'], isTrue);
      expect((body['quoteResponse'] as Map)['inputMint'], _sol);
      return http.Response(
        jsonEncode({
          'swapTransaction': _unsignedBase64,
          'lastValidBlockHeight': 457468679,
          'prioritizationFeeLamports': 1578,
          'computeUnitLimit': 78911,
          'transactionVersion': 0,
          'simulationError': null,
          'createAtaTimeTaken': 0.0029,
        }),
        200,
      );
    });
    final service = JupiterSwapService(client: client, killSwitch: () => false);
    addTearDown(service.dispose);
    final plan = await service.swap(quote: quote, userPublicKey: _payer);
    expect(plan.endpoint, 'https://quote-api.jup.ag/v6');
    expect(plan.lastValidBlockHeight, 457468679);
    expect(plan.prioritizationFeeLamports, 1578);
    expect(plan.computeUnitLimit, 78911);
    expect(plan.transactionVersion, 0);
    expect(plan.createAtaTimeTaken, closeTo(0.0029, 1e-12));
    final tx = SolanaVersionedTransaction.parse(plan.base64Transaction);
    expect(tx.feePayerAddress, _payer);
    expect(tx.isUnsigned, isTrue);
    expect(calls.length, 2);
  });

  test('Jupiter kill switch blocks quote requests', () async {
    final service = JupiterSwapService(
      client: MockClient((_) async => fail('no request allowed')),
      killSwitch: () => true,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.quote(
        inputMint: _sol,
        outputMint: _usdc,
        amount: BigInt.from(100000000),
        slippageBps: 50,
      ),
      throwsA(isA<JupiterSwapException>()),
    );
  });

  test('SolanaService sends signed bytes and confirms the signature', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final method = '${body['method']}';
      calls.add(method);
      if (method == 'sendTransaction') {
        final params = body['params'] as List;
        expect(params.first, _signedBase64);
        expect((params[1] as Map)['encoding'], 'base64');
        return http.Response(
          jsonEncode({
            'jsonrpc': '2.0',
            'id': body['id'],
            'result': _signatureBase58,
          }),
          200,
        );
      }
      if (method == 'getSignatureStatuses') {
        return http.Response(
          jsonEncode({
            'jsonrpc': '2.0',
            'id': body['id'],
            'result': {
              'value': [
                {
                  'err': null,
                  'confirmationStatus': 'confirmed',
                  'confirmations': 1,
                },
              ],
            },
          }),
          200,
        );
      }
      throw StateError('unexpected method $method');
    });
    final service = SolanaService(
      network: SolanaNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    final signature = await service.sendRawTransaction(_signedBase64);
    expect(signature, _signatureBase58);
    expect(await service.waitConfirmed(signature), isTrue);
    expect(calls, ['sendTransaction', 'getSignatureStatuses']);
  });
}

List<int> _publicKey(SolanaAccount account) => account.publicKey.length == 33
    ? account.publicKey.sublist(1)
    : account.publicKey;

Map<String, dynamic> _quoteFixture() => {
  'inputMint': _sol,
  'inAmount': '100000000',
  'outputMint': _usdc,
  'outAmount': '6238541',
  'otherAmountThreshold': '6207349',
  'swapMode': 'ExactIn',
  'slippageBps': 50,
  'priceImpactPct': '0.000163250493155319010030975',
  'routePlan': [
    {
      'swapInfo': {
        'label': 'Meteora DLMM Pro',
        'inputMint': _sol,
        'outputMint': _usdt,
        'inAmount': '100000000',
        'outAmount': '6241131',
      },
      'percent': 100,
    },
    {
      'swapInfo': {
        'label': 'Byreal',
        'inputMint': _usdt,
        'outputMint': _usdc,
        'inAmount': '6241131',
        'outAmount': '6238541',
      },
      'percent': 100,
    },
  ],
  'contextSlot': 479460181,
};
