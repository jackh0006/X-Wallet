import 'package:flutter/foundation.dart';

/// One metadata-only native request record. It never contains an endpoint,
/// address, key, request body or response body.
@immutable
class NativeNodeLogEntry {
  const NativeNodeLogEntry({
    required this.chain,
    required this.method,
    required this.latencyMs,
    required this.ok,
    required this.timestamp,
  });

  final String chain;
  final String method;
  final int latencyMs;
  final bool ok;
  final DateTime timestamp;
}

/// In-memory ring buffer of the last [maxEntries] native-node requests.
/// Nothing is written to disk and nothing is sent anywhere.
class NativeNodeLog extends ChangeNotifier {
  NativeNodeLog._();

  static final NativeNodeLog instance = NativeNodeLog._();
  static const int maxEntries = 100;

  final List<NativeNodeLogEntry> _entries = [];

  List<NativeNodeLogEntry> get entries => List.unmodifiable(_entries);

  /// Newest first, filtered to one chain key.
  List<NativeNodeLogEntry> forChain(String chain, {int limit = 10}) {
    final filtered = [
      for (final entry in _entries)
        if (entry.chain == chain) entry,
    ];
    if (limit <= 0 || filtered.isEmpty) return const [];
    final start = filtered.length > limit ? filtered.length - limit : 0;
    return filtered.sublist(start).reversed.toList(growable: false);
  }

  void add({
    required String chain,
    required String method,
    required int latencyMs,
    required bool ok,
    DateTime? timestamp,
  }) {
    _entries.add(
      NativeNodeLogEntry(
        chain: chain,
        method: method,
        latencyMs: latencyMs < 0 ? 0 : latencyMs,
        ok: ok,
        timestamp: timestamp ?? DateTime.now(),
      ),
    );
    while (_entries.length > maxEntries) {
      _entries.removeAt(0);
    }
    notifyListeners();
  }

  void clear() {
    if (_entries.isEmpty) return;
    _entries.clear();
    notifyListeners();
  }

  void clearChain(String chain) {
    final before = _entries.length;
    _entries.removeWhere((entry) => entry.chain == chain);
    if (_entries.length != before) notifyListeners();
  }
}

/// Runs one request and records its wall-clock latency and success flag.
/// Callers pass only a fixed method name, never a URL or payload.
Future<T> trackNativeRequest<T>({
  required String chain,
  required String method,
  required Future<T> Function() action,
  bool Function(T value)? success,
}) async {
  final stopwatch = Stopwatch()..start();
  var ok = false;
  try {
    final value = await action();
    ok = success?.call(value) ?? true;
    return value;
  } finally {
    NativeNodeLog.instance.add(
      chain: chain,
      method: method,
      latencyMs: stopwatch.elapsedMilliseconds,
      ok: ok,
    );
  }
}

/// Aggregated result of three sequential speed probes. Averages use only
/// successful samples; a failed probe is counted in [attempts] but never
/// contributes a fake latency.
@immutable
class NativeSpeedTestSummary {
  const NativeSpeedTestSummary({
    required this.attempts,
    required this.successes,
    required this.minMs,
    required this.avgMs,
    required this.maxMs,
  });

  factory NativeSpeedTestSummary.fromLatencies(
    List<int> latencies, {
    required int attempts,
  }) {
    if (attempts < 0) throw ArgumentError.value(attempts, 'attempts');
    if (latencies.length > attempts) {
      throw ArgumentError('More latencies than attempts.');
    }
    if (latencies.isEmpty) {
      return NativeSpeedTestSummary(
        attempts: attempts,
        successes: 0,
        minMs: null,
        avgMs: null,
        maxMs: null,
      );
    }
    var min = latencies.first;
    var max = latencies.first;
    var total = 0;
    for (final value in latencies) {
      if (value < min) min = value;
      if (value > max) max = value;
      total += value;
    }
    return NativeSpeedTestSummary(
      attempts: attempts,
      successes: latencies.length,
      minMs: min,
      avgMs: (total / latencies.length).round(),
      maxMs: max,
    );
  }

  final int attempts;
  final int successes;
  final int? minMs;
  final int? avgMs;
  final int? maxMs;

  bool get allSucceeded => attempts > 0 && successes == attempts;
}
