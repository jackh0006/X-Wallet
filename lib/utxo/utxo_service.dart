// ignore_for_file: prefer_initializing_formals
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../net/native_node_log.dart';
import '../net/privacy_client.dart';
import 'utxo_network.dart';
import 'utxo_transaction.dart';

class UtxoServiceException implements Exception {
  const UtxoServiceException(this.message);
  final String message;
  @override
  String toString() => message;
}

class UtxoTransactionStatus {
  const UtxoTransactionStatus({
    required this.confirmed,
    required this.blockHeight,
    required this.confirmations,
  });
  final bool confirmed;
  final int blockHeight;
  final int confirmations;
}

class UtxoNodeProbe {
  const UtxoNodeProbe({
    required this.latencyMs,
    required this.height,
    required this.endpoint,
  });

  final int latencyMs;
  final int? height;
  final String endpoint;
}

class UtxoHistoryRow {
  const UtxoHistoryRow({
    required this.txid,
    required this.deltaSatoshi,
    required this.confirmed,
    required this.blockHeight,
    this.time,
  });

  final String txid;
  final BigInt deltaSatoshi;
  final bool confirmed;
  final int blockHeight;
  final DateTime? time;

  bool get received => deltaSatoshi >= BigInt.zero;
}

class UtxoFeeQuote {
  const UtxoFeeQuote({
    required this.satPerVbyte,
    required this.source,
    required this.confirmedOnly,
  });
  final int satPerVbyte;
  final String source;
  final bool confirmedOnly;
}

/// Network access for UTXO chains. It is deliberately separate from the EVM
/// RpcService so the kill switch can be applied to both without pretending the
/// protocols are the same.
class UtxoService {
  // The public name is `client`; the field is private by design.
  UtxoService({
    http.Client? client,
    bool Function()? killSwitch,
    http.Client Function()? clientFactory,
  }) : _client = client,
       _killSwitch = killSwitch ?? (() => false),
       _clientFactory = clientFactory ?? createRpcClient;

  http.Client? _client;
  final bool Function() _killSwitch;
  final http.Client Function() _clientFactory;

  http.Client get _transport => _client ??= _clientFactory();

  void _guard() {
    if (_killSwitch()) {
      throw const UtxoServiceException(
        'The network kill switch is on: no UTXO request is allowed.',
      );
    }
  }

  Future<http.Response> _get(
    UtxoNetworkSpec network,
    String method,
    Uri uri, {
    Duration timeout = const Duration(seconds: 20),
  }) => trackNativeRequest(
    chain: network.key,
    method: method,
    action: () => _transport.get(uri).timeout(timeout),
    success: (response) =>
        response.statusCode >= 200 && response.statusCode < 300,
  );

  Future<http.Response> _post(
    UtxoNetworkSpec network,
    String method,
    Uri uri, {
    Map<String, String>? headers,
    Object? body,
    Duration timeout = const Duration(seconds: 30),
  }) => trackNativeRequest(
    chain: network.key,
    method: method,
    action: () =>
        _transport.post(uri, headers: headers, body: body).timeout(timeout),
    success: (response) =>
        response.statusCode >= 200 && response.statusCode < 300,
  );

  /// One real request to the configured indexer, used by Settings -> Nodes.
  /// It proves DNS/TLS/proxy reachability without touching any address.
  Future<UtxoNodeProbe> testNode(UtxoNetworkSpec network) async {
    _guard();
    final stopwatch = Stopwatch()..start();
    switch (network.indexerKind) {
      case UtxoIndexerKind.esplora:
        final response = await _get(
          network,
          'tip height',
          Uri.parse('${network.indexerBase}/blocks/tip/height'),
          timeout: const Duration(seconds: 15),
        );
        if (response.statusCode != 200) {
          throw UtxoServiceException(
            'Indexer test failed (HTTP ${response.statusCode}).',
          );
        }
        final height = int.tryParse(response.body.trim());
        if (height == null) {
          throw const UtxoServiceException(
            'Indexer answered, but not with a block height.',
          );
        }
        return UtxoNodeProbe(
          latencyMs: stopwatch.elapsedMilliseconds,
          height: height,
          endpoint: network.indexerBase,
        );
      case UtxoIndexerKind.blockCypher:
        final response = await _get(
          network,
          'height',
          Uri.parse(network.indexerBase),
          timeout: const Duration(seconds: 15),
        );
        if (response.statusCode != 200) {
          throw UtxoServiceException(
            'Indexer test failed (HTTP ${response.statusCode}).',
          );
        }
        final decoded = jsonDecode(response.body);
        final height = decoded is Map
            ? (decoded['height'] as num?)?.toInt()
            : null;
        return UtxoNodeProbe(
          latencyMs: stopwatch.elapsedMilliseconds,
          height: height,
          endpoint: network.indexerBase,
        );
    }
  }

  Future<List<Utxo>> fetchUtxos(UtxoNetworkSpec network, String address) async {
    _guard();
    if (!address.trim().isNotEmpty) {
      throw const UtxoServiceException('Address is empty.');
    }
    return switch (network.indexerKind) {
      UtxoIndexerKind.esplora => _fetchEsplora(network, address),
      UtxoIndexerKind.blockCypher => _fetchBlockCypher(network, address),
    };
  }

  Future<List<Utxo>> _fetchEsplora(
    UtxoNetworkSpec network,
    String address,
  ) async {
    final uri = Uri.parse('${network.indexerBase}/address/$address/utxo');
    final response = await _get(network, 'utxos', uri);
    if (response.statusCode != 200) {
      throw UtxoServiceException(
        'UTXO lookup failed (HTTP ${response.statusCode}).',
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! List) {
      throw const UtxoServiceException('UTXO response is not a list.');
    }
    final out = <Utxo>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final txid = '${item['txid'] ?? ''}';
      final vout = (item['vout'] as num?)?.toInt();
      final value = (item['value'] as num?)?.toInt();
      if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(txid) ||
          vout == null ||
          vout < 0 ||
          value == null ||
          value <= 0) {
        throw const UtxoServiceException('Malformed UTXO entry.');
      }
      final status = item['status'];
      final confirmed = status is Map && status['confirmed'] == true;
      final blockHeight = status is Map
          ? (status['block_height'] as num?)?.toInt() ?? 0
          : 0;
      out.add(
        Utxo(
          txid: txid,
          vout: vout,
          valueSatoshi: value,
          confirmed: confirmed,
          blockHeight: blockHeight,
        ),
      );
    }
    return out;
  }

  Future<List<Utxo>> _fetchBlockCypher(
    UtxoNetworkSpec network,
    String address,
  ) async {
    final uri = Uri.parse(
      '${network.indexerBase}/addrs/$address'
      '?unspentOnly=true&includeScript=false',
    );
    final response = await _get(network, 'utxos', uri);
    if (response.statusCode != 200) {
      throw UtxoServiceException(
        'UTXO lookup failed (HTTP ${response.statusCode}).',
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const UtxoServiceException('UTXO response is not an object.');
    }
    final refs = decoded['txrefs'];
    if (refs == null) return const [];
    if (refs is! List) {
      throw const UtxoServiceException('UTXO txrefs is not a list.');
    }
    final out = <Utxo>[];
    for (final item in refs) {
      if (item is! Map) continue;
      final txid = '${item['tx_hash'] ?? ''}';
      final vout = (item['tx_output_n'] as num?)?.toInt();
      final value = (item['value'] as num?)?.toInt();
      if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(txid) ||
          vout == null ||
          vout < 0 ||
          value == null ||
          value <= 0) {
        throw const UtxoServiceException('Malformed UTXO entry.');
      }
      final confirmations = (item['confirmations'] as num?)?.toInt() ?? 0;
      out.add(
        Utxo(
          txid: txid,
          vout: vout,
          valueSatoshi: value,
          confirmed: confirmations > 0,
          blockHeight: (item['block_height'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    return out;
  }

  Future<UtxoFeeQuote> feeQuote(UtxoNetworkSpec network) async {
    _guard();
    if (network.indexerKind == UtxoIndexerKind.blockCypher) {
      // Dogecoin relay policy is expressed per 1000 bytes. 0.001 DOGE/kB is
      // 100 sat/vB; use the relay floor rather than inventing a market rate.
      return const UtxoFeeQuote(
        satPerVbyte: 100,
        source: 'Dogecoin relay floor',
        confirmedOnly: true,
      );
    }
    final uri = Uri.parse('${network.indexerBase}/fee-estimates');
    final response = await _get(network, 'fee estimate', uri);
    if (response.statusCode != 200) {
      throw UtxoServiceException(
        'Fee lookup failed (HTTP ${response.statusCode}).',
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const UtxoServiceException('Fee response is not an object.');
    }
    for (final key in const ['2', '3', '1', '6']) {
      final value = decoded[key];
      if (value is num && value > 0) {
        return UtxoFeeQuote(
          satPerVbyte: value.ceil(),
          source: '${network.shortName} mempool.space $key-block estimate',
          confirmedOnly: true,
        );
      }
    }
    throw const UtxoServiceException('No usable fee estimate returned.');
  }

  /// Recent address history from the same indexer used for UTXOs. Esplora
  /// returns spent outputs with `prevout`, BlockCypher returns the address's
  /// txrefs; both are reduced to the net satoshi delta for this address.
  Future<List<UtxoHistoryRow>> fetchHistory(
    UtxoNetworkSpec network,
    String address,
  ) async {
    _guard();
    if (address.trim().isEmpty) {
      throw const UtxoServiceException('Address is empty.');
    }
    return switch (network.indexerKind) {
      UtxoIndexerKind.esplora => _historyEsplora(network, address),
      UtxoIndexerKind.blockCypher => _historyBlockCypher(network, address),
    };
  }

  Future<List<UtxoHistoryRow>> _historyEsplora(
    UtxoNetworkSpec network,
    String address,
  ) async {
    final response = await _get(
      network,
      'history',
      Uri.parse('${network.indexerBase}/address/$address/txs'),
    );
    if (response.statusCode != 200) {
      throw UtxoServiceException(
        'History lookup failed (HTTP ${response.statusCode}).',
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! List) {
      throw const UtxoServiceException('Indexer returned invalid history.');
    }
    final rows = <UtxoHistoryRow>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final txid = '${item['txid'] ?? ''}';
      if (txid.isEmpty) continue;
      var delta = BigInt.zero;
      final vouts = item['vout'];
      if (vouts is List) {
        for (final out in vouts) {
          if (out is Map && out['scriptpubkey_address'] == address) {
            delta += BigInt.from((out['value'] as num?)?.toInt() ?? 0);
          }
        }
      }
      final vins = item['vin'];
      if (vins is List) {
        for (final input in vins) {
          if (input is! Map) continue;
          final prev = input['prevout'];
          if (prev is Map && prev['scriptpubkey_address'] == address) {
            delta -= BigInt.from((prev['value'] as num?)?.toInt() ?? 0);
          }
        }
      }
      final status = item['status'];
      final confirmed = status is Map && status['confirmed'] == true;
      final height = status is Map
          ? (status['block_height'] as num?)?.toInt() ?? 0
          : 0;
      final blockTime = status is Map
          ? (status['block_time'] as num?)?.toInt()
          : null;
      rows.add(
        UtxoHistoryRow(
          txid: txid,
          deltaSatoshi: delta,
          confirmed: confirmed,
          blockHeight: height,
          time: blockTime == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(blockTime * 1000),
        ),
      );
    }
    return rows;
  }

  Future<List<UtxoHistoryRow>> _historyBlockCypher(
    UtxoNetworkSpec network,
    String address,
  ) async {
    final response = await _get(
      network,
      'history',
      Uri.parse('${network.indexerBase}/addrs/$address?limit=30'),
    );
    if (response.statusCode != 200) {
      throw UtxoServiceException(
        'History lookup failed (HTTP ${response.statusCode}).',
      );
    }
    final decoded = jsonDecode(response.body);
    final refs = decoded is Map ? decoded['txrefs'] : null;
    if (refs is! List) {
      throw const UtxoServiceException('Indexer returned invalid history.');
    }
    final rows = <UtxoHistoryRow>[];
    for (final item in refs) {
      if (item is! Map) continue;
      final txid = '${item['tx_hash'] ?? ''}';
      if (txid.isEmpty) continue;
      final value = BigInt.from((item['value'] as num?)?.toInt() ?? 0);
      final isOutput = (item['tx_input_n'] as num?)?.toInt() == -1;
      final height = (item['block_height'] as num?)?.toInt() ?? 0;
      final timeText = item['confirmed'] is String
          ? DateTime.tryParse('${item['confirmed']}')
          : null;
      rows.add(
        UtxoHistoryRow(
          txid: txid,
          deltaSatoshi: isOutput ? value : -value,
          confirmed:
              (item['confirmations'] as num?)?.toInt() != null &&
              ((item['confirmations'] as num).toInt() > 0),
          blockHeight: height,
          time: timeText,
        ),
      );
    }
    return rows;
  }

  Future<UtxoTransactionStatus> transactionStatus(
    UtxoNetworkSpec network,
    String txid,
  ) async {
    _guard();
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(txid)) {
      throw const UtxoServiceException('Invalid transaction ID.');
    }
    if (network.indexerKind == UtxoIndexerKind.esplora) {
      final response = await _get(
        network,
        'tx status',
        Uri.parse('${network.indexerBase}/tx/$txid/status'),
      );
      if (response.statusCode == 404) {
        return const UtxoTransactionStatus(
          confirmed: false,
          blockHeight: 0,
          confirmations: 0,
        );
      }
      if (response.statusCode != 200) {
        throw UtxoServiceException(
          'Status lookup failed (HTTP ${response.statusCode}).',
        );
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) {
        throw const UtxoServiceException('Status response is not an object.');
      }
      final confirmed = decoded['confirmed'] == true;
      return UtxoTransactionStatus(
        confirmed: confirmed,
        blockHeight: (decoded['block_height'] as num?)?.toInt() ?? 0,
        confirmations: confirmed ? 1 : 0,
      );
    }
    final response = await _get(
      network,
      'tx status',
      Uri.parse('${network.indexerBase}/txs/$txid'),
    );
    if (response.statusCode != 200) {
      throw UtxoServiceException(
        'Status lookup failed (HTTP ${response.statusCode}).',
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const UtxoServiceException('Status response is not an object.');
    }
    final confirmations = (decoded['confirmations'] as num?)?.toInt() ?? 0;
    return UtxoTransactionStatus(
      confirmed: confirmations > 0,
      blockHeight: (decoded['block_height'] as num?)?.toInt() ?? 0,
      confirmations: confirmations,
    );
  }

  Future<String> broadcast(UtxoNetworkSpec network, String rawHex) async {
    _guard();
    final raw = rawHex.startsWith('0x') ? rawHex.substring(2) : rawHex;
    if (raw.isEmpty ||
        raw.length.isOdd ||
        !RegExp(r'^[0-9a-fA-F]+$').hasMatch(raw)) {
      throw const UtxoServiceException('Raw transaction is not valid hex.');
    }
    return switch (network.indexerKind) {
      UtxoIndexerKind.esplora => _broadcastEsplora(network, raw),
      UtxoIndexerKind.blockCypher => _broadcastBlockCypher(network, raw),
    };
  }

  Future<String> _broadcastEsplora(UtxoNetworkSpec network, String raw) async {
    final response = await _post(
      network,
      'broadcast',
      Uri.parse('${network.indexerBase}/tx'),
      headers: const {'Content-Type': 'text/plain'},
      body: raw,
    );
    if (response.statusCode != 200) {
      throw UtxoServiceException(
        'Broadcast failed (HTTP ${response.statusCode}): ${response.body}',
      );
    }
    final txid = response.body.trim();
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(txid)) {
      throw const UtxoServiceException(
        'Node returned an invalid transaction ID.',
      );
    }
    return txid.toLowerCase();
  }

  Future<String> _broadcastBlockCypher(
    UtxoNetworkSpec network,
    String raw,
  ) async {
    final response = await _post(
      network,
      'broadcast',
      Uri.parse('${network.indexerBase}/txs/push'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({'tx': raw}),
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw UtxoServiceException(
        'Broadcast failed (HTTP ${response.statusCode}): ${response.body}',
      );
    }
    final decoded = jsonDecode(response.body);
    final txid = decoded is Map ? '${decoded['tx']?['hash'] ?? ''}' : '';
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(txid)) {
      throw const UtxoServiceException(
        'Node returned an invalid transaction ID.',
      );
    }
    return txid.toLowerCase();
  }
}
