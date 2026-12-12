import 'package:flutter_test/flutter_test.dart';

import 'package:bnb_wallet_gui/price_service.dart';
import 'package:bnb_wallet_gui/solana/solana_token.dart';
import 'package:bnb_wallet_gui/tron/tron_token.dart';
import 'package:bnb_wallet_gui/ton/ton_token.dart';

void main() {
  test('native token prices require a known identity and decimals', () {
    expect(knownSolanaPriceSymbol(defaultSolanaTokens.first), 'USDT');
    expect(knownSolanaPriceSymbol(defaultSolanaTokens.last), 'USDC');
    expect(
      knownSolanaPriceSymbol(
        const SolanaToken(
          mint: 'fake',
          symbol: 'USDT',
          name: 'fake',
          decimals: 6,
        ),
      ),
      isNull,
    );
    expect(
      knownSolanaPriceSymbol(
        SolanaToken(
          mint: defaultSolanaTokens.first.mint,
          symbol: 'USDT',
          name: 'fake',
          decimals: 9,
        ),
      ),
      isNull,
    );
    expect(knownTronPriceSymbol(defaultTronTokens.first), 'USDT');
    expect(
      knownTronPriceSymbol(
        const TronToken(
          contract: 'fake',
          symbol: 'USDT',
          name: 'fake',
          decimals: 6,
        ),
      ),
      isNull,
    );
    expect(knownTonPriceSymbol(defaultTonTokens.first), 'USDT');
    expect(
      knownTonPriceSymbol(
        const TonToken(
          master: 'fake',
          symbol: 'USDT',
          name: 'fake',
          decimals: 6,
        ),
      ),
      isNull,
    );
  });

  test('usdValue converts raw units with token decimals', () {
    final service = PriceService.instance;
    final oneAndHalf = BigInt.parse('1500000000000000000');
    expect(service.usdValue(oneAndHalf, 18, 600), closeTo(900, 0.0001));
    final twentyFive = BigInt.from(25000000);
    expect(service.usdValue(twentyFive, 6, 1), closeTo(25, 0.0001));
  });

  test('usdValue returns null when no price is known', () {
    expect(PriceService.instance.usdValue(BigInt.one, 18, null), isNull);
  });

  test('every native symbol has a fixed CoinGecko id', () {
    const required = {
      'BTC',
      'LTC',
      'DOGE',
      'XRP',
      'SOL',
      'TRX',
      'TON',
      'USDT',
      'USDC',
      'XAUT',
    };
    for (final symbol in required) {
      expect(
        PriceService.geckoIds[symbol],
        isNotNull,
        reason: '$symbol must have a CoinGecko id',
      );
      expect(PriceService.geckoIds[symbol], isNotEmpty);
    }
    expect(PriceService.geckoIds['XAUT'], 'tether-gold');
  });

  test('native spot pairs cover the non-stable symbols', () {
    for (final symbol in const [
      'BTC',
      'LTC',
      'DOGE',
      'XRP',
      'SOL',
      'TRX',
      'TON',
      'XAUT',
    ]) {
      expect(
        PriceService.binancePairs[symbol],
        isNotNull,
        reason: '$symbol must have a Binance pair',
      );
    }
    expect(PriceService.binancePairs['XAUT'], 'XAUTUSDT');
  });

  test('missing prices format as an explicit dash, not zero', () {
    final raw = BigInt.parse('1500000000000000000');
    final missing = PriceService.instance.usdValue(raw, 18, null);
    expect(missing, isNull);
    expect(usdLabel(missing), '—');
  });

  test('usdLabel uses short, readable dollar amounts', () {
    expect(usdLabel(null), '—');
    expect(usdLabel(0), r'$0.00');
    expect(usdLabel(1234.56), r'$1235');
    expect(usdLabel(12.345), r'$12.35');
    expect(usdLabel(0.123456), r'$0.1235');
  });

  test('CoinMarketCap listing parsing keeps wanted symbols only', () {
    final out = <String, double>{};
    final found = PriceService.applyCoinMarketCap(
      {
        'data': {
          'cryptoCurrencyList': [
            {
              'symbol': 'BNB',
              'quotes': [
                {'price': 680.25},
              ],
            },
            {
              'symbol': 'USDT',
              'quotes': [
                {'price': 0.999},
              ],
            },
            {
              'symbol': 'NOTWANTED',
              'quotes': [
                {'price': 12},
              ],
            },
          ],
        },
      },
      out,
      {'BNB', 'USDT', 'USDC'},
    );
    expect(found, 2);
    expect(out['BNB'], closeTo(680.25, 0.0001));
    expect(out['USDT'], closeTo(0.999, 0.0001));
    expect(out.containsKey('NOTWANTED'), isFalse);
  });

  test('CoinGecko simple/price parsing maps ids to symbols', () {
    final out = <String, double>{};
    final found = PriceService.applyCoinGecko(
      {
        'binancecoin': {'usd': 681.5},
        'tether': {'usd': 1.0},
      },
      out,
      {'BNB': 'binancecoin', 'USDT': 'tether', 'USDC': 'usd-coin'},
    );
    expect(found, 2);
    expect(out['BNB'], closeTo(681.5, 0.0001));
    expect(out['USDT'], closeTo(1.0, 0.0001));
  });

  test('Coinbase rates invert units-per-dollar', () {
    final out = <String, double>{};
    final found = PriceService.applyCoinbase(
      {
        'data': {
          'rates': {'ETH': 0.0005, 'USDT': 1.0, 'BNB': 0.0015},
        },
      },
      out,
      {'ETH', 'USDT', 'BNB'},
    );
    expect(found, 3);
    expect(out['ETH'], closeTo(2000, 0.001));
    expect(out['USDT'], closeTo(1, 0.001));
    expect(out['BNB'], closeTo(666.666, 0.01));
  });

  test('CryptoCompare pricemulti parsing keeps wanted symbols', () {
    final out = <String, double>{};
    final found = PriceService.applyCryptoCompare(
      {
        'BNB': {'USD': 700.0},
        'USDT': {'USD': 1.0},
        'NOPE': {'USD': 3.0},
      },
      out,
      {'BNB', 'USDT', 'ETH'},
    );
    expect(found, 2);
    expect(out['BNB'], 700);
    expect(out.containsKey('NOPE'), isFalse);
  });

  test('USDT-quoted exchange parsers map spot symbols', () {
    final okx = <String, double>{};
    expect(
      PriceService.applyOkx(
        {
          'data': [
            {'instId': 'BNB-USDT', 'last': '701.5'},
            {'instId': 'ETH-USDT', 'last': '2001'},
          ],
        },
        okx,
        {'BNB', 'ETH'},
      ),
      2,
    );
    expect(okx['BNB'], 701.5);

    final bybit = <String, double>{};
    expect(
      PriceService.applyBybit(
        {
          'result': {
            'list': [
              {'symbol': 'BNBUSDT', 'lastPrice': '702.5'},
            ],
          },
        },
        bybit,
        {'BNB'},
      ),
      1,
    );
    expect(bybit['BNB'], 702.5);

    final kucoin = <String, double>{};
    expect(
      PriceService.applyKucoin(
        {
          'data': {
            'ticker': [
              {'symbol': 'BNB-USDT', 'last': '703.5'},
            ],
          },
        },
        kucoin,
        {'BNB'},
      ),
      1,
    );
    expect(kucoin['BNB'], 703.5);

    final gate = <String, double>{};
    expect(
      PriceService.applyGate(
        [
          {'currency_pair': 'BNB_USDT', 'last': '704.5'},
        ],
        gate,
        {'BNB'},
      ),
      1,
    );
    expect(gate['BNB'], 704.5);

    final mexc = <String, double>{};
    expect(
      PriceService.applyMexc(
        [
          {'symbol': 'BNBUSDT', 'price': '705.5'},
        ],
        mexc,
        {'BNB'},
      ),
      1,
    );
    expect(mexc['BNB'], 705.5);
  });

  test('CoinPaprika and CoinLore parsing map direct symbols', () {
    final paprika = <String, double>{};
    expect(
      PriceService.applyCoinPaprika(
        [
          {
            'symbol': 'BNB',
            'quotes': {
              'USD': {'price': 706.5},
            },
          },
        ],
        paprika,
        {'BNB'},
      ),
      1,
    );
    expect(paprika['BNB'], 706.5);

    final lore = <String, double>{};
    expect(
      PriceService.applyCoinLore(
        {
          'data': [
            {'symbol': 'BNB', 'price_usd': '707.5'},
          ],
        },
        lore,
        {'BNB'},
      ),
      1,
    );
    expect(lore['BNB'], 707.5);
  });
}
