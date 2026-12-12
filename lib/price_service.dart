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

  /// Providers that need no account or API key. Auto mode queries all of them
  /// concurrently and merges only the symbols that are still missing.
  static const List<String> providers = [
    'auto',
    'coinmarketcap',
    'coingecko',
    'binance',
    'coinbase',
    'cryptocompare',
    'okx',
    'bybit',
    'kucoin',
    'gate',
    'mexc',
    'coinpaprika',
    'coinlore',
  ];

  static String providerLabel(String provider) {
    switch (provider) {
      case 'coinmarketcap':
        return 'CoinMarketCap';
      case 'coingecko':
        return 'CoinGecko';
      case 'binance':
        return 'Binance';
      case 'coinbase':
        return 'Coinbase';
      case 'cryptocompare':
        return 'CryptoCompare';
      case 'okx':
        return 'OKX';
      case 'bybit':
        return 'Bybit';
      case 'kucoin':
        return 'KuCoin';
      case 'gate':
        return 'Gate.io';
      case 'mexc':
        return 'MEXC';
      case 'coinpaprika':
        return 'CoinPaprika';
      case 'coinlore':
        return 'CoinLore';
      default:
        return 'Automatic (all public providers)';
    }
  }

  static const Duration _providerTimeout = Duration(seconds: 7);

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

  /// Restores the last successful snapshot from the encrypted secure store.
  /// It is deliberately usable before the first network request so a fresh
  /// launch never shows an unexplained dash while an RPC connection is slow.
  Future<void> loadCache() async {
    if (_usd.isNotEmpty) return;
    try {
      final raw = await AppStorage.getPriceCacheJson();
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final values = decoded['usd'];
      if (values is! Map) return;
      final loaded = <String, double>{};
      for (final entry in values.entries) {
        final price = entry.value;
        if (price is num && price.isFinite && price > 0) {
          loaded['${entry.key}'.toUpperCase()] = price.toDouble();
        }
      }
      if (loaded.isEmpty) return;
      _usd
        ..clear()
        ..addAll(loaded);
      _fetchedAt = DateTime.tryParse('${decoded['fetchedAt'] ?? ''}');
      _sourceLabel = 'cached';
      notifyListeners();
    } catch (_) {
      // A locked keyring or a corrupt cache is not a reason to break startup.
    }
  }

  Future<void> _saveCache() async {
    if (_usd.isEmpty) return;
    try {
      await AppStorage.setPriceCacheJson(
        jsonEncode({
          'fetchedAt': (_fetchedAt ?? DateTime.now()).toUtc().toIso8601String(),
          'usd': _usd,
        }),
      );
    } catch (_) {
      // Price display is best-effort; never block a refresh on cache I/O.
    }
  }

  /// Fetches only when a requested fixed symbol is missing. Callers should
  /// treat this as best-effort and keep showing whatever is already cached.
  Future<void> ensurePrices(Iterable<String> symbols) async {
    final missing = symbols
        .map((symbol) => symbol.toUpperCase())
        .where((symbol) => !_usd.containsKey(symbol))
        .toSet();
    if (missing.isEmpty) return;
    await refresh(force: true);
  }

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
    final hadState =
        _usd.isNotEmpty || _lastError != null || _sourceLabel != 'offline';
    _usd.clear();
    _fetchedAt = null;
    _lastError = null;
    _sourceLabel = 'offline';
    if (hadState) notifyListeners();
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
    // Clear the previous error too: a stale "provider did not answer" must
    // never be shown as if it were a cold-mode failure.
    if (AppStorage.walletModeIndex == 1) {
      final hadState =
          _usd.isNotEmpty || _lastError != null || _sourceLabel != 'offline';
      _usd.clear();
      _fetchedAt = null;
      _lastError = null;
      _sourceLabel = 'offline';
      if (hadState) notifyListeners();
      return;
    }
    if (!AppStorage.showUsd) {
      final hadState =
          _usd.isNotEmpty || _lastError != null || _sourceLabel != 'hidden';
      _usd.clear();
      _lastError = null;
      _sourceLabel = 'hidden';
      if (hadState) notifyListeners();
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
    try {
      if (_keys.isEmpty) await reloadKeys();
      if (!allowed()) return;
      final activeClient = debugClient ?? createRpcClient();
      client = activeClient;
      final fetchers =
          <
            String,
            ({String label, Future<bool> Function(Map<String, double>) fetch})
          >{
            'coinmarketcap': (
              label: 'CoinMarketCap',
              fetch: (v) => _loadCoinMarketCap(activeClient, v),
            ),
            'coingecko': (
              label: 'CoinGecko',
              fetch: (v) => _loadCoinGecko(activeClient, v),
            ),
            'binance': (
              label: 'Binance',
              fetch: (v) => _loadBinance(activeClient, v, allowed),
            ),
            'coinbase': (
              label: 'Coinbase',
              fetch: (v) => _loadCoinbase(activeClient, v),
            ),
            'cryptocompare': (
              label: 'CryptoCompare',
              fetch: (v) => _loadCryptoCompare(activeClient, v),
            ),
            'okx': (label: 'OKX', fetch: (v) => _loadOkx(activeClient, v)),
            'bybit': (
              label: 'Bybit',
              fetch: (v) => _loadBybit(activeClient, v),
            ),
            'kucoin': (
              label: 'KuCoin',
              fetch: (v) => _loadKucoin(activeClient, v),
            ),
            'gate': (
              label: 'Gate.io',
              fetch: (v) => _loadGate(activeClient, v),
            ),
            'mexc': (label: 'MEXC', fetch: (v) => _loadMexc(activeClient, v)),
            'coinpaprika': (
              label: 'CoinPaprika',
              fetch: (v) => _loadCoinPaprika(activeClient, v),
            ),
            'coinlore': (
              label: 'CoinLore',
              fetch: (v) => _loadCoinLore(activeClient, v),
            ),
          };
      final ids = provider == 'auto'
          ? fetchers.keys.toList(growable: false)
          : <String>[provider];
      final selected = <String>[];
      for (final id in ids) {
        if (!fetchers.containsKey(id)) {
          _lastError = 'Unknown price provider: $id';
          return;
        }
        selected.add(id);
      }
      // Auto mode starts every public provider at once. A blocked or slow
      // provider can only consume its own timeout; the others still fill the
      // table. The source label keeps the documented order, not arrival order.
      final results = await Future.wait([
        for (final id in selected)
          () async {
            final local = <String, double>{};
            if (!allowed()) return (false, local);
            try {
              final ok = await fetchers[id]!.fetch(local);
              return (ok, local);
            } catch (_) {
              return (false, local);
            }
          }(),
      ]);
      if (!allowed()) return;
      // Merge in documented provider order, not network-arrival order. The
      // first listed provider wins for a symbol; later ones only fill gaps.
      for (var i = 0; i < selected.length; i++) {
        final (ok, local) = results[i];
        if (!ok) continue;
        var added = false;
        for (final entry in local.entries) {
          if (!values.containsKey(entry.key)) {
            values[entry.key] = entry.value;
            added = true;
          }
        }
        if (added) sources.add(fetchers[selected[i]]!.label);
      }
      // BTCB/BUSD are BEP-20 wrappers priced by their underlying asset.
      if (!values.containsKey('BTCB') && values['BTC'] != null) {
        values['BTCB'] = values['BTC']!;
      }
      if (!values.containsKey('BUSD') && values['USDC'] != null) {
        values['BUSD'] = values['USDC']!;
      }
      if (values.isEmpty) {
        if (_usd.isEmpty) {
          _lastError = provider == 'auto'
              ? 'No price provider answered. Check the connection or choose '
                    'a provider in Settings.'
              : 'The selected price provider did not answer.';
        } else {
          _lastError = null;
          _sourceLabel = 'cached';
        }
      } else {
        // Keep the last known value for a symbol that this refresh did not
        // return. A partial provider answer must never blank the whole page.
        final merged = <String, double>{..._usd, ...values};
        _usd
          ..clear()
          ..addAll(merged);
        _sourceLabel = sources.join(' / ');
        _fetchedAt = DateTime.now();
        unawaited(_saveCache());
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
        .timeout(const Duration(seconds: 8));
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
        .timeout(const Duration(seconds: 8));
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
    if (!allowed()) return false;
    try {
      // One request for all tickers. The previous implementation made up to
      // ten sequential requests with 10 s timeouts each; a blocked Binance
      // endpoint could stall the whole auto fallback for over a minute.
      final response = await client
          .get(Uri.parse('https://api.binance.com/api/v3/ticker/price'))
          .timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return false;
      final found = applyBinance(
        jsonDecode(response.body),
        values,
        _binancePairs,
      );
      return found > 0;
    } catch (_) {
      return false;
    }
  }

  Set<String> _wanted(Map<String, double> values) =>
      _geckoIds.keys.where((symbol) => !values.containsKey(symbol)).toSet();

  Future<dynamic> _getJson(
    http.Client client,
    String url, {
    Map<String, String>? headers,
  }) async {
    final response = await client
        .get(Uri.parse(url), headers: headers)
        .timeout(_providerTimeout);
    if (response.statusCode != 200) return null;
    try {
      return jsonDecode(response.body);
    } catch (_) {
      return null;
    }
  }

  Future<bool> _loadCoinbase(
    http.Client client,
    Map<String, double> values,
  ) async {
    final decoded = await _getJson(
      client,
      'https://api.coinbase.com/v2/exchange-rates?currency=USD',
    );
    if (decoded is! Map) return false;
    return applyCoinbase(decoded, values, _wanted(values)) > 0;
  }

  Future<bool> _loadCryptoCompare(
    http.Client client,
    Map<String, double> values,
  ) async {
    final wanted = _wanted(values);
    if (wanted.isEmpty) return false;
    final decoded = await _getJson(
      client,
      'https://min-api.cryptocompare.com/data/pricemulti'
      '?fsyms=${wanted.join(',')}&tsyms=USD',
    );
    if (decoded is! Map) return false;
    return applyCryptoCompare(decoded, values, wanted) > 0;
  }

  Future<bool> _loadOkx(http.Client client, Map<String, double> values) async {
    final decoded = await _getJson(
      client,
      'https://www.okx.com/api/v5/market/tickers?instType=SPOT',
    );
    if (decoded is! Map) return false;
    return applyOkx(decoded, values, _wanted(values)) > 0;
  }

  Future<bool> _loadBybit(
    http.Client client,
    Map<String, double> values,
  ) async {
    final decoded = await _getJson(
      client,
      'https://api.bybit.com/v5/market/tickers?category=spot',
    );
    if (decoded is! Map) return false;
    return applyBybit(decoded, values, _wanted(values)) > 0;
  }

  Future<bool> _loadKucoin(
    http.Client client,
    Map<String, double> values,
  ) async {
    final decoded = await _getJson(
      client,
      'https://api.kucoin.com/api/v1/market/allTickers',
    );
    if (decoded is! Map) return false;
    return applyKucoin(decoded, values, _wanted(values)) > 0;
  }

  Future<bool> _loadGate(http.Client client, Map<String, double> values) async {
    final decoded = await _getJson(
      client,
      'https://api.gateio.ws/api/v4/spot/tickers',
    );
    if (decoded is! List) return false;
    return applyGate(decoded, values, _wanted(values)) > 0;
  }

  Future<bool> _loadMexc(http.Client client, Map<String, double> values) async {
    final decoded = await _getJson(
      client,
      'https://api.mexc.com/api/v3/ticker/price',
    );
    if (decoded is! List) return false;
    return applyMexc(decoded, values, _wanted(values)) > 0;
  }

  Future<bool> _loadCoinPaprika(
    http.Client client,
    Map<String, double> values,
  ) async {
    final decoded = await _getJson(
      client,
      'https://api.coinpaprika.com/v1/tickers?quotes=USD',
    );
    if (decoded is! List) return false;
    return applyCoinPaprika(decoded, values, _wanted(values)) > 0;
  }

  Future<bool> _loadCoinLore(
    http.Client client,
    Map<String, double> values,
  ) async {
    final decoded = await _getJson(
      client,
      'https://api.coinlore.net/api/tickers/?start=0&limit=250',
    );
    if (decoded is! Map) return false;
    return applyCoinLore(decoded, values, _wanted(values)) > 0;
  }

  /// Parses the public Coinbase USD exchange-rate table. Coinbase returns
  /// units per USD, so the dollar price is the reciprocal.
  @visibleForTesting
  static int applyCoinbase(
    Map<dynamic, dynamic> decoded,
    Map<String, double> out,
    Set<String> wanted,
  ) {
    final data = decoded['data'];
    if (data is! Map) return 0;
    final rates = data['rates'];
    if (rates is! Map) return 0;
    var found = 0;
    for (final symbol in wanted) {
      final raw = rates[symbol] ?? rates[symbol.toLowerCase()];
      final rate = raw is num ? raw.toDouble() : double.tryParse('$raw');
      if (rate != null && rate.isFinite && rate > 0) {
        out[symbol] = 1 / rate;
        found++;
      }
    }
    return found;
  }

  /// Parses CryptoCompare `pricemulti` rows.
  @visibleForTesting
  static int applyCryptoCompare(
    Map<dynamic, dynamic> decoded,
    Map<String, double> out,
    Set<String> wanted,
  ) {
    var found = 0;
    for (final entry in decoded.entries) {
      final symbol = '${entry.key}'.toUpperCase();
      if (!wanted.contains(symbol)) continue;
      final row = entry.value;
      if (row is! Map) continue;
      final price = row['USD'];
      if (price is num && price.isFinite && price > 0) {
        out[symbol] = price.toDouble();
        found++;
      }
    }
    return found;
  }

  static String? _tickerBase(String raw) {
    var symbol = raw.toUpperCase().replaceAll('_', '-');
    if (symbol.endsWith('-USDT')) {
      symbol = symbol.substring(0, symbol.length - 5);
    } else if (symbol.endsWith('USDT')) {
      symbol = symbol.substring(0, symbol.length - 4);
    } else {
      return null;
    }
    return symbol;
  }

  static int _putTicker(
    Map<String, double> out,
    Set<String> wanted,
    String symbol,
    dynamic rawPrice,
  ) {
    final base = _tickerBase(symbol);
    if (base == null || !wanted.contains(base) || out.containsKey(base)) {
      return 0;
    }
    final price = rawPrice is num
        ? rawPrice.toDouble()
        : double.tryParse('$rawPrice');
    if (price == null || !price.isFinite || price <= 0) return 0;
    out[base] = price;
    return 1;
  }

  @visibleForTesting
  static int applyOkx(
    Map<dynamic, dynamic> decoded,
    Map<String, double> out,
    Set<String> wanted,
  ) {
    final data = decoded['data'];
    if (data is! List) return 0;
    var found = 0;
    for (final row in data) {
      if (row is! Map) continue;
      found += _putTicker(out, wanted, '${row['instId'] ?? ''}', row['last']);
    }
    return found;
  }

  @visibleForTesting
  static int applyBybit(
    Map<dynamic, dynamic> decoded,
    Map<String, double> out,
    Set<String> wanted,
  ) {
    final result = decoded['result'];
    if (result is! Map) return 0;
    final list = result['list'];
    if (list is! List) return 0;
    var found = 0;
    for (final row in list) {
      if (row is! Map) continue;
      found += _putTicker(
        out,
        wanted,
        '${row['symbol'] ?? ''}',
        row['lastPrice'],
      );
    }
    return found;
  }

  @visibleForTesting
  static int applyKucoin(
    Map<dynamic, dynamic> decoded,
    Map<String, double> out,
    Set<String> wanted,
  ) {
    final data = decoded['data'];
    if (data is! Map) return 0;
    final list = data['ticker'];
    if (list is! List) return 0;
    var found = 0;
    for (final row in list) {
      if (row is! Map) continue;
      found += _putTicker(out, wanted, '${row['symbol'] ?? ''}', row['last']);
    }
    return found;
  }

  @visibleForTesting
  static int applyGate(
    List<dynamic> decoded,
    Map<String, double> out,
    Set<String> wanted,
  ) {
    var found = 0;
    for (final row in decoded) {
      if (row is! Map) continue;
      found += _putTicker(
        out,
        wanted,
        '${row['currency_pair'] ?? ''}',
        row['last'],
      );
    }
    return found;
  }

  @visibleForTesting
  static int applyMexc(
    List<dynamic> decoded,
    Map<String, double> out,
    Set<String> wanted,
  ) {
    var found = 0;
    for (final row in decoded) {
      if (row is! Map) continue;
      found += _putTicker(out, wanted, '${row['symbol'] ?? ''}', row['price']);
    }
    return found;
  }

  @visibleForTesting
  static int applyCoinPaprika(
    List<dynamic> decoded,
    Map<String, double> out,
    Set<String> wanted,
  ) {
    var found = 0;
    for (final row in decoded) {
      if (row is! Map) continue;
      final symbol = '${row['symbol'] ?? ''}'.toUpperCase();
      if (!wanted.contains(symbol) || out.containsKey(symbol)) continue;
      final quotes = row['quotes'];
      if (quotes is! Map) continue;
      final usd = quotes['USD'];
      if (usd is! Map) continue;
      final price = usd['price'];
      if (price is num && price.isFinite && price > 0) {
        out[symbol] = price.toDouble();
        found++;
      }
    }
    return found;
  }

  @visibleForTesting
  static int applyCoinLore(
    Map<dynamic, dynamic> decoded,
    Map<String, double> out,
    Set<String> wanted,
  ) {
    final data = decoded['data'];
    if (data is! List) return 0;
    var found = 0;
    for (final row in data) {
      if (row is! Map) continue;
      final symbol = '${row['symbol'] ?? ''}'.toUpperCase();
      if (!wanted.contains(symbol) || out.containsKey(symbol)) continue;
      final raw = row['price_usd'];
      final price = raw is num ? raw.toDouble() : double.tryParse('$raw');
      if (price != null && price.isFinite && price > 0) {
        out[symbol] = price;
        found++;
      }
    }
    return found;
  }

  /// Parses Binance `ticker/price` rows for the fixed symbol pairs only.
  @visibleForTesting
  static int applyBinance(
    dynamic decoded,
    Map<String, double> out,
    Map<String, String> pairs,
  ) {
    if (decoded is! List) return 0;
    final wanted = {for (final entry in pairs.entries) entry.value: entry.key};
    var found = 0;
    for (final item in decoded) {
      if (item is! Map) continue;
      final symbol = '${item['symbol'] ?? ''}';
      final key = wanted[symbol];
      if (key == null || out.containsKey(key)) continue;
      final price = double.tryParse('${item['price'] ?? ''}');
      if (price != null && price.isFinite && price > 0) {
        out[key] = price;
        found++;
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
