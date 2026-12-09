import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart'
    show BigRational, BytesUtils;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xrpl_dart/xrpl_dart.dart';

import 'package:bnb_wallet_gui/storage.dart';
import 'package:bnb_wallet_gui/xrp/xrp_issued_asset.dart';
import 'package:bnb_wallet_gui/xrp/xrp_service.dart';
import 'package:bnb_wallet_gui/xrp/xrp_wallet.dart';

const _phrase =
    'spawn have inflict celery market settle expand foil scrub august valid cactus';
const _issuer = 'rvYAfWj5gh67oV6fW32ZzP3Aw4Eubs59B';
const _issuerOther = 'rHb9CJAWyB4rj91VRWn96DkukG4bwdtyTh';

void main() {
  final account = XrpWallet.derive(
    phrase: _phrase,
    network: XrpNetworks.mainnet,
  );
  final asset = XrpIssuedAsset.parse(
    issuer: _issuer,
    currency: 'USD',
    limit: '1000',
    label: 'US Dollar',
  );

  test('issued asset codes, issuers and limits are validated', () {
    expect(
      XrpIssuedAsset.parse(
        issuer: _issuer,
        currency: '524c555344000000000000000000000000000000',
        limit: '250.500',
      ).currency,
      '524C555344000000000000000000000000000000',
    );
    expect(
      XrpIssuedAsset.parse(
        issuer: _issuer,
        currency: 'USD',
        limit: '250.500',
      ).limit,
      '250.5',
    );
    expect(
      () => XrpIssuedAsset.parse(issuer: _issuer, currency: 'XRP', limit: '1'),
      throwsA(isA<XrpAssetException>()),
    );
    expect(
      () => XrpIssuedAsset.parse(issuer: _issuer, currency: 'usd', limit: '1'),
      throwsA(isA<XrpAssetException>()),
    );
    expect(
      () => XrpIssuedAsset.parse(
        issuer: 'X72W51px1i7iPTf4EwKFY2Nygdh5tGGNkvBFfbiuXKPxEPY',
        currency: 'USD',
        limit: '1',
      ),
      throwsA(isA<XrpAssetException>()),
    );
    expect(
      () => XrpIssuedAsset.parse(
        issuer: _issuer,
        currency: '0000000000000000000000000000000000000000',
        limit: '1',
      ),
      throwsA(isA<XrpAssetException>()),
    );
    final roundTrip = XrpIssuedAsset.fromJson(asset.toJson());
    expect(roundTrip.issuer, asset.issuer);
    expect(roundTrip.currency, asset.currency);
    expect(roundTrip.limit, asset.limit);
    expect(roundTrip.label, asset.label);
    expect(XrpAmounts.formatDrops(BigInt.from(1488440)), '1.48844');
    expect(
      XrpAmounts.formatIssued(BigRational.parseDecimal('1.234567890123456789')),
      '1.23456789012345',
    );
  });

  test('TrustSet encodes the exact LimitAmount and verifies locally', () {
    final tx =
        TrustSet(
            account: account.address,
            limitAmount: asset.amount('1000'),
            signer: XRPLSignature.signer(account.publicKeyHex),
          )
          ..setFee(BigInt.from(10))
          ..setSequence(42)
          ..setLastLedgerSequence(100);
    final json = tx.toJson();
    expect(json['transaction_type'], 'TrustSet');
    expect(json['limit_amount'], {
      'currency': 'USD',
      'issuer': _issuer,
      'value': '1000',
    });
    expect(json['flags'], isNull);
    final blob = tx.toSigningBlobBytes(account.signingAddress);
    final signature = account.privateKey.sign(blob);
    expect(
      account.privateKey.getPublic().verifySignature(
        BytesUtils.toHexString(blob),
        signature.signature!,
      ),
      isTrue,
    );
    tx.setSignature(signature);
    final encoded = tx.toTransactionBlob();
    expect(encoded, startsWith('120014'));
    final decoded = SubmittableTransaction.fromBlob(encoded);
    expect(decoded, isA<TrustSet>());
    expect((decoded as TrustSet).limitAmount.value, '1000');
    expect(decoded.limitAmount.issuer, _issuer);
  });

  test('OfferCreate encodes tfSell and exact source/minimum amounts', () {
    final xrpToIssued =
        OfferCreate(
            account: account.address,
            takerGets: XRPAmount(BigInt.from(2000000)),
            takerPays: asset.amount('1.5'),
            flags: [OfferCreateFlag.tfSell.id],
            signer: XRPLSignature.signer(account.publicKeyHex),
          )
          ..setFee(BigInt.from(10))
          ..setSequence(43)
          ..setLastLedgerSequence(100);
    final json = xrpToIssued.toJson();
    expect(json['transaction_type'], 'OfferCreate');
    expect(json['taker_gets'], '2000000');
    expect(json['taker_pays'], {
      'currency': 'USD',
      'issuer': _issuer,
      'value': '1.5',
    });
    expect(json['flags'], OfferCreateFlag.tfSell.id);
    expect(xrpToIssued.toTransactionBlob(), startsWith('120007'));
    final blob = xrpToIssued.toSigningBlobBytes(account.signingAddress);
    final signature = account.privateKey.sign(blob);
    expect(
      account.privateKey.getPublic().verifySignature(
        BytesUtils.toHexString(blob),
        signature.signature!,
      ),
      isTrue,
    );

    final issuedToXrp =
        OfferCreate(
            account: account.address,
            takerGets: asset.amount('2'),
            takerPays: XRPAmount(BigInt.from(1500000)),
            flags: [OfferCreateFlag.tfSell.id],
            signer: XRPLSignature.signer(account.publicKeyHex),
          )
          ..setFee(BigInt.from(10))
          ..setSequence(44)
          ..setLastLedgerSequence(100);
    expect(issuedToXrp.toJson()['taker_gets'], {
      'currency': 'USD',
      'issuer': _issuer,
      'value': '2',
    });
    expect(issuedToXrp.toJson()['taker_pays'], '1500000');
    final encoded = issuedToXrp.toTransactionBlob();
    final decoded = SubmittableTransaction.fromBlob(encoded);
    expect(decoded, isA<OfferCreate>());
    expect((decoded as OfferCreate).flags, [OfferCreateFlag.tfSell.id]);
  });

  test('OfferCancel encodes the exact offer sequence', () {
    final tx =
        OfferCancel(
            account: account.address,
            offerSequence: 77,
            signer: XRPLSignature.signer(account.publicKeyHex),
          )
          ..setFee(BigInt.from(10))
          ..setSequence(45)
          ..setLastLedgerSequence(100);
    expect(tx.toJson()['offer_sequence'], 77);
    expect(tx.toJson()['transaction_type'], 'OfferCancel');
    expect(tx.toTransactionBlob(), startsWith('120008'));
    final decoded = SubmittableTransaction.fromBlob(tx.toTransactionBlob());
    expect(decoded, isA<OfferCancel>());
    expect((decoded as OfferCancel).offerSequence, 77);
  });

  test('direct book quote walks offers, rate and slippage', () {
    final offers = [
      XrpBookOffer(
        account: _issuer,
        sequence: 1,
        takerGets: asset.amount('2550'),
        takerPays: XRPAmount(BigInt.from(3000000000)),
      ),
      XrpBookOffer(
        account: _issuerOther,
        sequence: 2,
        takerGets: asset.amount('840'),
        takerPays: XRPAmount(BigInt.from(1000000000)),
      ),
    ];
    final quote = XrpDex.quote(
      direction: XrpTradeDirection.xrpToIssued,
      asset: asset,
      sourceAmount: BigRational(BigInt.from(3500000000)),
      offers: offers,
      slippageTolerance: BigRational.parseDecimal('0.01'),
    );
    expect(quote.fullyFillable, isTrue);
    expect(quote.destinationQuoted, BigRational.parseDecimal('2970'));
    expect(quote.sourceFilled, BigRational(BigInt.from(3500000000)));
    expect(quote.sourceAvailable, BigRational(BigInt.from(4000000000)));
    expect(quote.bestRate, BigRational.parseDecimal('0.85'));
    expect(
      XrpAmounts.formatRate(quote.effectiveRate),
      XrpAmounts.formatRate(
        BigRational.parseDecimal('2970') / BigRational.from(3500),
      ),
    );
    expect(quote.priceImpact > BigRational.zero, isTrue);
    expect(quote.minimumDestination, BigRational.parseDecimal('2940.3'));
    expect(quote.minimumRate.toDouble(), closeTo(0.840085714285714, 1e-12));
    final (gets, pays) = XrpDex.transactionAmounts(quote);
    expect((gets as XRPAmount).value, BigInt.from(3500000000));
    expect((pays as IssuedCurrencyAmount).value, '2940.3');
    expect(XrpAmounts.formatPercent(quote.priceImpact), isNot('0%'));

    final partial = XrpDex.quote(
      direction: XrpTradeDirection.xrpToIssued,
      asset: asset,
      sourceAmount: BigRational(BigInt.from(5000000000)),
      offers: offers,
      slippageTolerance: BigRational.parseDecimal('0.01'),
    );
    expect(partial.fullyFillable, isFalse);
    expect(partial.mayRest, isTrue);
    expect(partial.destinationQuoted, BigRational.parseDecimal('3390'));
    expect(partial.sourceFilled, BigRational(BigInt.from(4000000000)));
    expect(partial.minimumDestination > partial.destinationQuoted, isTrue);
    expect(partial.minimumRate.toDouble(), closeTo(0.8316, 1e-12));
  });

  test('service parses direct book, trust lines and open offers', () async {
    final requests = <String, Map<String, dynamic>>{};
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final method = '${body['method']}';
      final params = (body['params'] as List).isEmpty
          ? <String, dynamic>{}
          : Map<String, dynamic>.from((body['params'] as List).first as Map);
      requests[method] = params;
      final result = switch (method) {
        'book_offers' => {
          'offers': [_bookOfferJson()],
          'ledger_index': 123,
          'validated': true,
        },
        'account_lines' => {
          'account': account.address,
          'lines': [
            {
              'account': _issuer,
              'balance': '100',
              'currency': 'USD',
              'limit': '1000',
              'limit_peer': '0',
              'quality_in': 0,
              'quality_out': 0,
            },
          ],
          'ledger_index': 123,
          'validated': true,
        },
        'account_offers' => {
          'account': account.address,
          'offers': [
            {
              'flags': 0,
              'seq': 7,
              'taker_gets': {
                'currency': 'USD',
                'issuer': _issuer,
                'value': '10',
              },
              'taker_pays': '1000000',
              'quality': '100000',
            },
          ],
          'ledger_index': 123,
          'validated': true,
        },
        _ => throw StateError('unexpected method $method'),
      };
      return http.Response(jsonEncode({'result': result}), 200);
    });
    final service = XrpService(
      network: XrpNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);

    final quote = await service.quoteSwap(
      asset: asset,
      direction: XrpTradeDirection.xrpToIssued,
      sourceAmount: BigRational(BigInt.from(3500000000)),
      slippageTolerance: BigRational.parseDecimal('0.01'),
    );
    expect(quote.destinationQuoted, BigRational.parseDecimal('2550'));
    expect(quote.ledgerIndex, 123);
    expect(requests['book_offers']!['taker_gets'], {
      'currency': 'USD',
      'issuer': _issuer,
    });
    expect(requests['book_offers']!['taker_pays'], {'currency': 'XRP'});
    expect(requests['book_offers']!.containsKey('taker'), isFalse);

    final lines = await service.trustLines(account.address);
    expect(lines.single.issuer, _issuer);
    expect(lines.single.balanceRational, BigRational.from(100));
    expect(requests['account_lines']!.containsKey('peer'), isFalse);
    expect(requests['account_lines']!.containsKey('marker'), isFalse);

    final offers = await service.openOffers(account.address);
    expect(offers.single.sequence, 7);
    expect(requests['account_offers']!.containsKey('marker'), isFalse);
  });

  test('service builds TrustSet, OfferCreate and OfferCancel', () async {
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final method = '${body['method']}';
      final result = switch (method) {
        'server_info' => {
          'info': {
            'complete_ledgers': '1-200',
            'server_state': 'full',
            'network_id': 0,
          },
        },
        'fee' => _feeJson(),
        'server_state' => _serverStateJson(),
        'ledger_current' => {'ledger_current_index': 200},
        'account_info' => _accountInfoJson(account.address),
        'account_lines' => {
          'account': account.address,
          'lines': [
            {
              'account': _issuer,
              'balance': '100',
              'currency': 'USD',
              'limit': '1000',
              'limit_peer': '0',
              'quality_in': 0,
              'quality_out': 0,
            },
          ],
          'ledger_index': 200,
        },
        'account_offers' => {
          'account': account.address,
          'offers': [
            {
              'flags': 0,
              'seq': 7,
              'taker_gets': {
                'currency': 'USD',
                'issuer': _issuer,
                'value': '10',
              },
              'taker_pays': '1000000',
              'quality': '100000',
            },
          ],
          'ledger_index': 200,
        },
        _ => throw StateError('unexpected method $method'),
      };
      return http.Response(jsonEncode({'result': result}), 200);
    });
    final service = XrpService(
      network: XrpNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);

    final trust = await service.prepareTrustSet(
      account: account,
      asset: asset,
      limit: '250.5',
    );
    expect(trust.transaction, isA<TrustSet>());
    expect(trust.transaction.limitAmount.value, '250.5');
    expect(trust.feeDrops, BigInt.from(10));
    expect(trust.sequence, 42);
    expect(trust.lastLedgerSequence, 220);
    trust.transaction.toSigningBlobBytes(account.signingAddress);
    await expectLater(
      service.prepareTrustSet(account: account, asset: asset, limit: '0'),
      throwsA(isA<XrpAssetException>()),
    );

    final offer = await service.prepareOfferCreate(
      account: account,
      asset: asset,
      direction: XrpTradeDirection.xrpToIssued,
      sourceAmount: '2000000',
      minimumDestination: '1.5',
    );
    expect(offer.transaction, isA<OfferCreate>());
    final offerJson = offer.transaction.toJson();
    expect(offerJson['taker_gets'], '2000000');
    expect(offerJson['taker_pays'], {
      'currency': 'USD',
      'issuer': _issuer,
      'value': '1.5',
    });
    expect(offerJson['flags'], OfferCreateFlag.tfSell.id);

    final cancel = await service.prepareOfferCancel(
      account: account,
      offerSequence: 7,
    );
    expect(cancel.transaction, isA<OfferCancel>());
    expect(cancel.transaction.offerSequence, 7);
  });

  test('service refuses a book with the wrong asset orientation', () async {
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (body['method'] != 'book_offers') {
        throw StateError('unexpected method ${body['method']}');
      }
      return http.Response(
        jsonEncode({
          'result': {
            'offers': [
              {
                'Account': _issuer,
                'BookDirectory': '0' * 64,
                'BookNode': '0',
                'Flags': 0,
                'LedgerEntryType': 'Offer',
                'OwnerNode': '0',
                'PreviousTxnID': '0' * 64,
                'PreviousTxnLgrSeq': 1,
                'Sequence': 1,
                'TakerGets': '3000000000',
                'TakerPays': {
                  'currency': 'USD',
                  'issuer': _issuer,
                  'value': '2550',
                },
                'index': '0' * 64,
              },
            ],
            'ledger_index': 123,
            'validated': true,
          },
        }),
        200,
      );
    });
    final service = XrpService(
      network: XrpNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.quoteSwap(
        asset: asset,
        direction: XrpTradeDirection.xrpToIssued,
        sourceAmount: BigRational.from(100000000),
        slippageTolerance: BigRational.parseDecimal('0.01'),
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('swap guard refuses missing lines, balances and reserves', () {
    final quote = XrpDex.quote(
      direction: XrpTradeDirection.issuedToXrp,
      asset: asset,
      sourceAmount: BigRational.from(2),
      offers: [
        XrpBookOffer(
          account: _issuer,
          sequence: 1,
          takerGets: XRPAmount(BigInt.from(2000000)),
          takerPays: asset.amount('2'),
        ),
      ],
      slippageTolerance: BigRational.parseDecimal('0.01'),
    );
    final line = XrpTrustLine(
      issuer: _issuer,
      currency: 'USD',
      balance: '10',
      limit: '1000',
    );
    final healthy = XrpSwapGuard.check(
      quote: quote,
      trustLine: line,
      xrpBalanceDrops: BigInt.from(2000000),
      ownerCount: 0,
      baseReserveDrops: BigInt.from(1000000),
      ownerReserveDrops: BigInt.from(200000),
      feeDrops: BigInt.from(10),
    );
    expect(healthy.ok, isTrue);
    expect(healthy.warnings, isNotEmpty);

    expect(
      XrpSwapGuard.check(
        quote: quote,
        trustLine: null,
        xrpBalanceDrops: BigInt.from(2000000),
        ownerCount: 0,
        baseReserveDrops: BigInt.from(1000000),
        ownerReserveDrops: BigInt.from(200000),
        feeDrops: BigInt.from(10),
      ).ok,
      isFalse,
    );
    expect(
      XrpSwapGuard.check(
        quote: quote,
        trustLine: XrpTrustLine(
          issuer: _issuer,
          currency: 'USD',
          balance: '1',
          limit: '1000',
        ),
        xrpBalanceDrops: BigInt.from(2000000),
        ownerCount: 0,
        baseReserveDrops: BigInt.from(1000000),
        ownerReserveDrops: BigInt.from(200000),
        feeDrops: BigInt.from(10),
      ).ok,
      isFalse,
    );
    expect(
      XrpSwapGuard.check(
        quote: quote,
        trustLine: XrpTrustLine(
          issuer: _issuer,
          currency: 'USD',
          balance: '10',
          limit: '1000',
          freeze: true,
        ),
        xrpBalanceDrops: BigInt.from(2000000),
        ownerCount: 0,
        baseReserveDrops: BigInt.from(1000000),
        ownerReserveDrops: BigInt.from(200000),
        feeDrops: BigInt.from(10),
      ).ok,
      isFalse,
    );
    expect(
      XrpSwapGuard.check(
        quote: quote,
        trustLine: XrpTrustLine(
          issuer: _issuer,
          currency: 'USD',
          balance: '10',
          limit: '1000',
          authorized: false,
        ),
        xrpBalanceDrops: BigInt.from(2000000),
        ownerCount: 0,
        baseReserveDrops: BigInt.from(1000000),
        ownerReserveDrops: BigInt.from(200000),
        feeDrops: BigInt.from(10),
      ).ok,
      isFalse,
    );
    expect(
      XrpSwapGuard.check(
        quote: quote,
        trustLine: line,
        xrpBalanceDrops: BigInt.from(1000000),
        ownerCount: 0,
        baseReserveDrops: BigInt.from(1000000),
        ownerReserveDrops: BigInt.from(200000),
        feeDrops: BigInt.from(10),
      ).ok,
      isFalse,
    );
  });

  test('kill switch refuses every direct book/trust-line request', () async {
    final client = MockClient((_) async {
      fail('the kill switch must prevent the request');
    });
    final service = XrpService(
      network: XrpNetworks.mainnet,
      client: client,
      killSwitch: () => true,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.quoteSwap(
        asset: asset,
        direction: XrpTradeDirection.xrpToIssued,
        sourceAmount: BigRational.from(1000000),
        slippageTolerance: BigRational.parseDecimal('0.01'),
      ),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      service.trustLines(account.address),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      service.openOffers(account.address),
      throwsA(isA<StateError>()),
    );
  });

  test('issued assets persist without any default issuer', () async {
    SharedPreferences.setMockInitialValues({});
    AppStorage.resetPreferencesForTest();
    await AppStorage.init();
    expect(AppStorage.xrpIssuedAssets, isEmpty);
    await AppStorage.setXrpIssuedAssets([asset.toJson()]);
    expect(AppStorage.xrpIssuedAssets.single['issuer'], _issuer);
    expect(AppStorage.xrpIssuedAssets.single['currency'], 'USD');
    expect(AppStorage.xrpIssuedAssets.single['limit'], '1000');
    expect(AppStorage.xrpIssuedAssets.single['label'], 'US Dollar');
  });
}

Map<String, dynamic> _bookOfferJson() => {
  'Account': _issuer,
  'BookDirectory': '0' * 64,
  'BookNode': '0',
  'Flags': 0,
  'LedgerEntryType': 'Offer',
  'OwnerNode': '0',
  'PreviousTxnID': '0' * 64,
  'PreviousTxnLgrSeq': 1,
  'Sequence': 1,
  'TakerGets': {'currency': 'USD', 'issuer': _issuer, 'value': '2550'},
  'TakerPays': '3000000000',
  'index': '0' * 64,
  'quality': '0.00000085',
};

Map<String, dynamic> _accountInfoJson(String address) => {
  'account_data': {
    'Account': address,
    'Balance': '10000000',
    'Flags': 0,
    'OwnerCount': 0,
    'Sequence': 42,
    'LedgerEntryType': 'AccountRoot',
    'PreviousTxnID': '0' * 64,
    'PreviousTxnLgrSeq': 1,
    'index': '0' * 64,
  },
  'ledger_index': 200,
  'validated': true,
};

Map<String, dynamic> _feeJson() => {
  'current_ledger_size': '0',
  'current_queue_size': '0',
  'drops': {
    'base_fee': 10,
    'median_fee': 10000,
    'minimum_fee': 10,
    'open_ledger_fee': 10,
  },
  'expected_ledger_size': '0',
  'ledger_current_index': 200,
  'levels': {
    'median_level': '0',
    'minimum_level': '0',
    'open_ledger_level': '0',
    'reference_level': '0',
  },
  'max_queue_size': '0',
};

Map<String, dynamic> _serverStateJson() => {
  'state': {
    'build_version': 'test',
    'complete_ledgers': '1-200',
    'io_latency_ms': 0,
    'jq_trans_overflow': 0,
    'load_factor': 1,
    'network_id': 0,
    'peers': 1,
    'pubkey_node': 'n9test',
    'server_state': 'full',
    'server_state_duration_us': '1',
    'state_accounting': <String, dynamic>{},
    'time': '2026-12-09T00:00:00Z',
    'uptime': 1,
    'validated_ledger': {
      'age': 1,
      'base_fee': 10,
      'close_time': 1,
      'hash': '0' * 64,
      'reserve_base': 1000000,
      'reserve_inc': 200000,
      'seq': 200,
    },
    'validation_quorum': 1,
    'load_base': 1,
  },
};
