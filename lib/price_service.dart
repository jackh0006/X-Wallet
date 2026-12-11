import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'net/privacy_client.dart';
import 'storage.dart';

/// Public USD price lookup. It sends only fixed coin symbols/IDs — never an
/// address, wallet, balance, vault, or user identifier.
///
/// Sources are tried in order:
///   1. CoinMarketCap public listing data
///   2. CoinGecko simple/price
///   3. Binance spot tickers for supported pairs
///
/// Missing market prices remain unavailable, including for stablecoins.
class PriceService extends ChangeNotifier {
  PriceService._();
  static final PriceService instance = PriceService._();

  static const Map<String, String> _geckoIds = {
    'BNB': 'binancecoin',
    'BTC': 'bitcoin',
    'BTCB': 'bitcoin',
    'LTC': 'litecoin',
    'DOGE': 'dogecoin',
    'XRP': 'ripple',
    'SOL': 'solana',
    'TRX': 'tron',
    'TON': 'the-open-network',
    'USDT': 'tether',
    'USDC': 'usd-coin',
    'BUSD': 'binance-usd',
    'CAKE': 'pancakeswap-token',
    'ETH': 'ethereum',
    'XAUT': 'tether-gold',
    'ADA': 'cardano',
  };

  /// Fixed symbol → CoinGecko id mapping. Visible so a test can verify every
  /// native symbol has a real provider id.
  @visibleForTesting
  static Map<String, String> get geckoIds => Map.unmodifiable(_geckoIds);

  static const Map<String, String> _binancePairs = {
    'BNB': 'BNBUSDT',
    'BTC': 'BTCUSDT',
    'LTC': 'LTCUSDT',
    'DOGE': 'DOGEUSDT',
    'XRP': 'XRPUSDT',
    'SOL': 'SOLUSDT',
    'TRX': 'TRXUSDT',
    'TON': 'TONUSDT',
    'XAUT': 'XAUTUSDT',
    'ETH': 'ETHUSDT',
  };

  /// Fixed symbol → Binance spot pair. No address or balance is ever added.
  @visibleForTesting
  static Map<String, String> get binancePairs =>
      Map.unmodifiable(_binancePairs);

  static const List<String> providers = [
    'auto',
    'coinmarketcap',
    'coingecko',
    'binance',
  ];

  static String providerLabel(String provider) {
    switch (provider) {
      case 'coinmarketcap':
        return 'CoinMarketCap';
      case 'coingecko':
        return 'CoinGecko';
      case 'binance':
        return 'Binance';
      default:
        return 'Automatic (CMC → CoinGecko → Binance)';
    }
  }

  final Map<String, double> _usd = {};
  final Map<String, String?> _keys = {};
  DateTime? _fetchedAt;
  bool _loading = false;
  bool _refreshPending = false;
  int _generation = 0;
  String _sourceLabel = 'market';
  String? _lastError;

  Map<String, double> get usd => Map.unmodifiable(_usd);
  bool get loading => _loading;
  DateTime? get fetchedAt => _fetchedAt;
  String get sourceLabel => _sourceLabel;
  String? get lastError => _lastError;
  String get selectedProvider => AppStorage.priceProvider;

  /// Test seam: a mock client keeps provider-selection tests offline.
  @visibleForTesting
  http.Client? debugClient;

  @visibleForTesting
  void resetForTest() {
    _generation++;
    _refreshPending = false;
    _usd.clear();
    _keys.clear();
    _fetchedAt = null;
    _lastError = null;
    _sourceLabel = 'market';
    _loading = false;
    debugClient = null;
  }

  bool get stale =>
      _fetchedAt == null ||
      DateTime.now().difference(_fetchedAt!) > const Duration(minutes: 15);

  /// Drops prices immediately when the user turns on the network kill switch.
  Future<void> clearForKillSwitch() async {
    _generation++;
    final had = _usd.isNotEmpty;
    _usd.clear();
    _fetchedAt = null;
    _lastError = null;
    if (had) notifyListeners();
  }

  Future<void> reloadKeys() async {
    try {
      _keys['coinmarketcap'] = await AppStorage.getPriceApiKey('coinmarketcap');
      _keys['coingecko'] = await AppStorage.getPriceApiKey('coingecko');
    } catch (_) {
      // A keyring-less test or desktop session must not break price display.
      _keys['coinmarketcap'] = null;
      _keys['coingecko'] = null;
    }
  }

  double? price(String symbol) => _usd[symbol.toUpperCase()];

  double? usdValue(BigInt raw, int decimals, double? unitPrice) {
    if (unitPrice == null || decimals < 0 || decimals > 36) return null;
    final divisor = BigInt.from(10).pow(decimals);
    final whole = raw ~/ divisor;
    final fraction = raw.remainder(divisor);
    final value = whole.toDouble() + fraction.toDouble() / divisor.toDouble();
    return value * unitPrice;
  }

  Future<void> refresh({bool force = false}) async {
    // A global kill switch is absolute: no price lookup may leave the device.
    if (AppStorage.networkKillSwitch) {
      await clearForKillSwitch();
      return;
    }
    // Cold-signer mode is absolute: no price lookup may leave the device,
    // even at startup or on resume. This used to bypass `RpcService.offline`.
    if (AppStorage.walletModeIndex == 1) {
      if (_usd.isNotEmpty) {
        _usd.clear();
        notifyListeners();
      }
      return;
    }
    if (!AppStorage.showUsd) {
      if (_usd.isNotEmpty) {
        _usd.clear();
        notifyListeners();
      }
      return;
    }
    if (_loading) {
      if (force) _refreshPending = true;
      return;
    }
    if (!force &&
        _fetchedAt != null &&
        DateTime.now().difference(_fetchedAt!) < const Duration(minutes: 5)) {
      return;
    }
    _loading = true;
    _lastError = null;
    notifyListeners();
    final generation = _generation;
    final provider = AppStorage.priceProvider;
    http.Client? client;
    final values = <String, double>{};
    final sources = <String>[];
    bool allowed() =>
        generation == _generation &&
        !AppStorage.networkKillSwitch &&
        AppStorage.walletModeIndex != 1 &&
        AppStorage.showUsd &&
        AppStorage.priceProvider == provider;
    Future<void> load(String name, Future<bool> Function() fetch) async {
      if (!allowed()) return;
      try {
        if (await fetch()) sources.add(name);
      } catch (_) {
        // A failed provider must not prevent the next automatic fallback.
      }
    }

    try {
      if (_keys.isEmpty) await reloadKeys();
      if (!allowed()) return;
      final activeClient = debugClient ?? createRpcClient();
      client = activeClient;
      if (provider == 'auto' || provider == 'coinmarketcap') {
        await load(
          'CoinMarketCap',
          () => _loadCoinMarketCap(activeClient, values),
        );
      }
      if (provider == 'coingecko' ||
          (provider == 'auto' && values.length < _geckoIds.length)) {
        await load('CoinGecko', () => _loadCoinGecko(activeClient, values));
      }
      if (provider == 'binance' ||
          (provider == 'auto' && values.length < _geckoIds.length)) {
        await load(
          'Binance',
          () => _loadBinance(activeClient, values, allowed),
        );
      }
      if (!allowed()) return;
      if (values.isEmpty) {
        _lastError = 'The selected price provider did not answer.';
      } else {
        _usd
          ..clear()
          ..addAll(values);
        _sourceLabel = sources.join(' / ');
        _fetchedAt = DateTime.now();
      }
    } catch (_) {
      if (allowed()) _lastError = 'Unable to start the price request.';
    } finally {
      if (debugClient == null) client?.close();
      _loading = false;
      notifyListeners();
      if (_refreshPending) {
        _refreshPending = false;
        unawaited(refresh(force: true));
      }
    }
  }

  Future<bool> _loadCoinMarketCap(
    http.Client client,
    Map<String, double> values,
  ) async {
    final key = _keys['coinmarketcap'];
    final response = await client
        .get(
          Uri.parse(
            'https://api.coinmarketcap.com/data-api/v3/cryptocurrency/listing'
            '?start=1&limit=500&sortBy=market_cap&sortType=desc&convert=USD',
          ),
          headers: {
            if (key != null && key.isNotEmpty) 'X-CMC_PRO_API_KEY': key,
          },
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) return false;
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) return false;
    final data = decoded['data'];
    if (data is! Map) return false;
    final found = applyCoinMarketCap(
      decoded,
      values,
      _geckoIds.keys.toSet().difference(values.keys.toSet()),
    );
    if (found == 0) return false;
    return true;
  }

  Future<bool> _loadCoinGecko(
    http.Client client,
    Map<String, double> values,
  ) async {
    final key = _keys['coingecko'];
    final response = await client
        .get(
          Uri.parse(
            'https://api.coingecko.com/api/v3/simple/price'
            '?ids=${_geckoIds.values.join(',')}&vs_currencies=usd',
          ),
          headers: {
            if (key != null && key.isNotEmpty) 'x-cg-demo-api-key': key,
          },
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) return false;
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) return false;
    final found = applyCoinGecko(
      decoded,
      values,
      Map.fromEntries(
        _geckoIds.entries.where((e) => !values.containsKey(e.key)),
      ),
    );
    if (found == 0) return false;
    return true;
  }

  Future<bool> _loadBinance(
    http.Client client,
    Map<String, double> values,
    bool Function() allowed,
  ) async {
    var found = false;
    for (final pair in _binancePairs.entries) {
      if (!allowed()) break;
      if (values.containsKey(pair.key)) continue;
      try {
        final response = await client
            .get(
              Uri.parse(
                'https://api.binance.com/api/v3/ticker/price'
                '?symbol=${pair.value}',
              ),
            )
            .timeout(const Duration(seconds: 10));
        if (response.statusCode != 200) continue;
        final decoded = jsonDecode(response.body);
        if (decoded is! Map) continue;
        final price = double.tryParse('${decoded['price'] ?? ''}');
        if (price != null && price > 0) {
          values[pair.key] = price;
          found = true;
        }
      } catch (_) {
        // Try the next pair/source.
      }
    }
    return found;
  }

  /// Parses the public CoinMarketCap listing response. Visible for tests.
  @visibleForTesting
  static int applyCoinMarketCap(
    Map<dynamic, dynamic> decoded,
    Map<String, double> out,
    Set<String> wanted,
  ) {
    final data = decoded['data'];
    if (data is! Map) return 0;
    final list = data['cryptoCurrencyList'];
    if (list is! List) return 0;
    var found = 0;
    for (final item in list) {
      if (item is! Map) continue;
      final symbol = '${item['symbol'] ?? ''}'.toUpperCase();
      if (!wanted.contains(symbol)) continue;
      final quotes = item['quotes'];
      if (quotes is! List) continue;
      for (final quote in quotes) {
        if (quote is! Map) continue;
        final price = quote['price'];
        if (price is num && price > 0) {
          out[symbol] = price.toDouble();
          found++;
          break;
        }
      }
    }
    return found;
  }

  /// Parses the public CoinGecko simple/price response. Visible for tests.
  @visibleForTesting
  static int applyCoinGecko(
    Map<dynamic, dynamic> decoded,
    Map<String, double> out,
    Map<String, String> ids,
  ) {
    var found = 0;
    for (final entry in ids.entries) {
      final row = decoded[entry.value];
      if (row is Map) {
        final usd = row['usd'];
        if (usd is num && usd > 0) {
          out[entry.key] = usd.toDouble();
          found++;
        }
      }
    }
    return found;
  }
}

String usdLabel(double? value) {
  if (value == null || !value.isFinite || value < 0) return '—';
  if (value == 0) return r'$0.00';
  if (value >= 1000) {
    return '\$${value.toStringAsFixed(0)}';
  }
  if (value >= 1) return '\$${value.toStringAsFixed(2)}';
  return '\$${value.toStringAsFixed(4)}';
}
