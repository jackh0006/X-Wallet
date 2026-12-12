import 'dart:async';
import 'dart:convert';

import 'package:bnb_wallet_gui/price_service.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    PriceService.instance.resetForTest();
    SharedPreferences.setMockInitialValues({
      'show_usd': true,
      'price_provider': 'coingecko',
    });
    AppStorage.resetPreferencesForTest();
    await AppStorage.init();
  });

  tearDown(() => PriceService.instance.resetForTest());

  test('a pinned provider is the only one contacted', () async {
    final calls = <Uri>[];
    PriceService.instance.debugClient = MockClient((request) async {
      calls.add(request.url);
      if (request.url.host == 'api.coingecko.com') {
        return http.Response(
          jsonEncode({
            'ethereum': {'usd': 2000.0},
            'tether': {'usd': 1.0},
          }),
          200,
        );
      }
      return http.Response('{}', 500);
    });

    await PriceService.instance.refresh(force: true);

    expect(calls, hasLength(1));
    expect(calls.single.host, 'api.coingecko.com');
    expect(PriceService.instance.sourceLabel, 'CoinGecko');
    expect(PriceService.instance.price('ETH'), closeTo(2000, 0.001));
    expect(PriceService.instance.lastError, isNull);
  });

  test('a pinned provider never silently falls back', () async {
    SharedPreferences.setMockInitialValues({
      'show_usd': true,
      'price_provider': 'coinmarketcap',
    });
    AppStorage.resetPreferencesForTest();
    await AppStorage.init();

    final calls = <Uri>[];
    PriceService.instance.debugClient = MockClient((request) async {
      calls.add(request.url);
      return http.Response('{}', 503);
    });

    await PriceService.instance.refresh(force: true);

    expect(calls, hasLength(1));
    expect(calls.single.host, 'api.coinmarketcap.com');
    expect(PriceService.instance.lastError, isNotNull);
    expect(PriceService.instance.price('ETH'), isNull);
  });

  test('automatic mode keeps the documented fallback order', () async {
    SharedPreferences.setMockInitialValues({
      'show_usd': true,
      'price_provider': 'auto',
    });
    AppStorage.resetPreferencesForTest();
    await AppStorage.init();

    final calls = <Uri>[];
    PriceService.instance.debugClient = MockClient((request) async {
      calls.add(request.url);
      if (request.url.host == 'api.coinmarketcap.com') {
        return http.Response(
          jsonEncode({
            'data': {
              'cryptoCurrencyList': [
                {
                  'symbol': 'ETH',
                  'quotes': [
                    {'price': 2100.0},
                  ],
                },
              ],
            },
          }),
          200,
        );
      }
      return http.Response('{}', 500);
    });

    await PriceService.instance.refresh(force: true);

    expect(calls.first.host, 'api.coinmarketcap.com');
    expect(calls.any((uri) => uri.host == 'api.coingecko.com'), isTrue);
    expect(PriceService.instance.sourceLabel, 'CoinMarketCap');
    expect(PriceService.instance.price('ETH'), closeTo(2100, 0.001));
  });

  test(
    'automatic mode fills missing prices without replacing first source',
    () async {
      SharedPreferences.setMockInitialValues({
        'show_usd': true,
        'price_provider': 'auto',
      });
      AppStorage.resetPreferencesForTest();
      await AppStorage.init();
      PriceService.instance.debugClient = MockClient((request) async {
        if (request.url.host == 'api.coinmarketcap.com') {
          return http.Response(
            jsonEncode({
              'data': {
                'cryptoCurrencyList': [
                  {
                    'symbol': 'ETH',
                    'quotes': [
                      {'price': 2100},
                    ],
                  },
                ],
              },
            }),
            200,
          );
        }
        if (request.url.host == 'api.coingecko.com') {
          return http.Response(
            jsonEncode({
              'ethereum': {'usd': 1900},
              'bitcoin': {'usd': 50000},
            }),
            200,
          );
        }
        return http.Response('{}', 503);
      });
      await PriceService.instance.refresh(force: true);
      expect(PriceService.instance.price('ETH'), 2100);
      expect(PriceService.instance.price('BTC'), 50000);
      expect(PriceService.instance.sourceLabel, 'CoinMarketCap / CoinGecko');
    },
  );

  test('automatic mode falls back after a network exception', () async {
    SharedPreferences.setMockInitialValues({
      'show_usd': true,
      'price_provider': 'auto',
    });
    AppStorage.resetPreferencesForTest();
    await AppStorage.init();
    PriceService.instance.debugClient = MockClient((request) async {
      if (request.url.host == 'api.coinmarketcap.com') {
        throw Exception('network unavailable');
      }
      if (request.url.host == 'api.coingecko.com') {
        return http.Response(
          jsonEncode({
            'bitcoin': {'usd': 50000},
          }),
          200,
        );
      }
      return http.Response('{}', 503);
    });
    await PriceService.instance.refresh(force: true);
    expect(PriceService.instance.price('BTC'), 50000);
    expect(PriceService.instance.price('USDT'), isNull);
  });

  test('kill switch prevents an in-flight response restoring prices', () async {
    final pending = Completer<http.Response>();
    final requested = Completer<void>();
    PriceService.instance.debugClient = MockClient((request) {
      requested.complete();
      return pending.future;
    });
    final refresh = PriceService.instance.refresh(force: true);
    await requested.future;
    await AppStorage.setNetworkKillSwitch(true);
    await PriceService.instance.clearForKillSwitch();
    pending.complete(
      http.Response(
        jsonEncode({
          'bitcoin': {'usd': 50000},
        }),
        200,
      ),
    );
    await refresh;
    expect(PriceService.instance.price('BTC'), isNull);
  });

  test('a forced refresh during an in-flight request is retried', () async {
    final pending = Completer<http.Response>();
    final requested = Completer<void>();
    final retried = Completer<void>();
    var calls = 0;
    PriceService.instance.debugClient = MockClient((request) async {
      calls++;
      if (calls == 1) {
        requested.complete();
        return pending.future;
      }
      retried.complete();
      return http.Response(
        jsonEncode({
          'bitcoin': {'usd': 60000},
        }),
        200,
      );
    });
    final first = PriceService.instance.refresh(force: true);
    await requested.future;
    await AppStorage.setShowUsd(false);
    await PriceService.instance.clearForKillSwitch();
    await AppStorage.setShowUsd(true);
    await PriceService.instance.refresh(force: true);
    pending.complete(
      http.Response(
        jsonEncode({
          'bitcoin': {'usd': 50000},
        }),
        200,
      ),
    );
    await first;
    await retried.future;
    // Let the response propagate through the refresh continuation.
    await Future<void>.delayed(Duration.zero);
    expect(PriceService.instance.price('BTC'), 60000);
  });

  test('provider labels are stable and explicit', () {
    expect(PriceService.providerLabel('auto'), contains('Automatic'));
    expect(PriceService.providerLabel('coinmarketcap'), 'CoinMarketCap');
    expect(PriceService.providerLabel('coingecko'), 'CoinGecko');
    expect(PriceService.providerLabel('binance'), 'Binance');
    expect(PriceService.providerLabel('coinbase'), 'Coinbase');
    expect(PriceService.providerLabel('cryptocompare'), 'CryptoCompare');
    expect(PriceService.providerLabel('okx'), 'OKX');
    expect(PriceService.providerLabel('bybit'), 'Bybit');
    expect(PriceService.providerLabel('kucoin'), 'KuCoin');
    expect(PriceService.providerLabel('gate'), 'Gate.io');
    expect(PriceService.providerLabel('mexc'), 'MEXC');
    expect(PriceService.providerLabel('coinpaprika'), 'CoinPaprika');
    expect(PriceService.providerLabel('coinlore'), 'CoinLore');
  });
}
