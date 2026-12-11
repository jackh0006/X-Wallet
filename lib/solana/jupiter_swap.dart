import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../net/native_node_log.dart';
import '../net/privacy_client.dart';
import 'solana_wallet.dart';

class JupiterSwapException implements Exception {
  const JupiterSwapException(this.message);
  final String message;
  @override
  String toString() => message;
}

class JupiterRouteHop {
  const JupiterRouteHop({
    required this.label,
    required this.inputMint,
    required this.outputMint,
    required this.inAmount,
    required this.outAmount,
    this.percent,
  });

  final String label;
  final String inputMint;
  final String outputMint;
  final String inAmount;
  final String outAmount;
  final int? percent;

  factory JupiterRouteHop.fromJson(Map<String, dynamic> json) {
    final swapInfo = json['swapInfo'];
    if (swapInfo is! Map) {
      throw const JupiterSwapException(
        'Jupiter route contains a malformed swap hop.',
      );
    }
    final map = Map<String, dynamic>.from(swapInfo);
    return JupiterRouteHop(
      label: '${map['label'] ?? 'Jupiter route'}',
      inputMint: '${map['inputMint'] ?? ''}',
      outputMint: '${map['outputMint'] ?? ''}',
      inAmount: '${map['inAmount'] ?? ''}',
      outAmount: '${map['outAmount'] ?? ''}',
      percent: (json['percent'] as num?)?.toInt(),
    );
  }
}

/// A validated Jupiter quote. The raw response is kept unchanged because the
/// `/swap` endpoint expects the exact quote object returned by `/quote`.
class JupiterQuote {
  const JupiterQuote({
    required this.endpoint,
    required this.raw,
    required this.inputMint,
    required this.outputMint,
    required this.inAmount,
    required this.outAmount,
    required this.otherAmountThreshold,
    required this.slippageBps,
    required this.priceImpactPct,
    required this.priceImpact,
    required this.routePlan,
    this.contextSlot,
  });

  final String endpoint;
  final Map<String, dynamic> raw;
  final String inputMint;
  final String outputMint;
  final BigInt inAmount;
  final BigInt outAmount;
  final BigInt otherAmountThreshold;
  final int slippageBps;
  final String priceImpactPct;
  final double priceImpact;
  final List<JupiterRouteHop> routePlan;
  final int? contextSlot;

  BigInt get minimumReceived => otherAmountThreshold;

  factory JupiterQuote.fromJson(
    Map<String, dynamic> json, {
    required String endpoint,
    required String expectedInputMint,
    required String expectedOutputMint,
    required BigInt requestedAmount,
    required int requestedSlippageBps,
  }) {
    final inputMint = '${json['inputMint'] ?? ''}';
    final outputMint = '${json['outputMint'] ?? ''}';
    if (inputMint != expectedInputMint || outputMint != expectedOutputMint) {
      throw const JupiterSwapException(
        'Jupiter returned a quote for different mints.',
      );
    }
    final inAmount = _positiveBigInt(json['inAmount'], 'inAmount');
    if (inAmount != requestedAmount) {
      throw const JupiterSwapException(
        'Jupiter quote input amount does not match the requested amount.',
      );
    }
    final outAmount = _positiveBigInt(json['outAmount'], 'outAmount');
    final threshold = _positiveBigInt(
      json['otherAmountThreshold'],
      'otherAmountThreshold',
    );
    if (threshold > outAmount) {
      throw const JupiterSwapException(
        'Jupiter minimum received is above the quoted output.',
      );
    }
    final slippageBps = _intValue(json['slippageBps'], 'slippageBps');
    if (slippageBps < 0 || slippageBps > 10000) {
      throw const JupiterSwapException('Jupiter returned invalid slippage.');
    }
    if (slippageBps > requestedSlippageBps) {
      throw const JupiterSwapException(
        'Jupiter returned more slippage than requested.',
      );
    }
    final impactText = '${json['priceImpactPct'] ?? ''}';
    final impact = double.tryParse(impactText);
    if (impact == null || impact.isNaN || impact.isInfinite || impact < 0) {
      throw const JupiterSwapException(
        'Jupiter returned an invalid price impact.',
      );
    }
    final routeRaw = json['routePlan'];
    if (routeRaw is! List || routeRaw.isEmpty) {
      throw const JupiterSwapException('Jupiter returned an empty swap route.');
    }
    final route = <JupiterRouteHop>[];
    for (final item in routeRaw) {
      if (item is! Map) {
        throw const JupiterSwapException(
          'Jupiter returned a malformed route plan.',
        );
      }
      route.add(JupiterRouteHop.fromJson(Map<String, dynamic>.from(item)));
    }
    return JupiterQuote(
      endpoint: endpoint,
      raw: Map<String, dynamic>.from(json),
      inputMint: inputMint,
      outputMint: outputMint,
      inAmount: inAmount,
      outAmount: outAmount,
      otherAmountThreshold: threshold,
      slippageBps: slippageBps,
      priceImpactPct: impactText,
      priceImpact: impact,
      routePlan: route,
      contextSlot: (json['contextSlot'] as num?)?.toInt(),
    );
  }

  static BigInt _positiveBigInt(Object? value, String field) {
    final parsed = BigInt.tryParse('$value');
    if (parsed == null || parsed <= BigInt.zero) {
      throw JupiterSwapException('Jupiter $field is invalid.');
    }
    return parsed;
  }

  static int _intValue(Object? value, String field) {
    if (value is num) return value.toInt();
    final parsed = int.tryParse('$value');
    if (parsed == null) {
      throw JupiterSwapException('Jupiter $field is invalid.');
    }
    return parsed;
  }
}

class JupiterSwapPlan {
  const JupiterSwapPlan({
    required this.endpoint,
    required this.base64Transaction,
    required this.raw,
    this.lastValidBlockHeight,
    this.prioritizationFeeLamports,
    this.computeUnitLimit,
    this.transactionVersion,
    this.createAtaTimeTaken,
  });

  final String endpoint;
  final String base64Transaction;
  final Map<String, dynamic> raw;
  final int? lastValidBlockHeight;
  final int? prioritizationFeeLamports;
  final int? computeUnitLimit;
  final int? transactionVersion;
  final double? createAtaTimeTaken;
}

/// Jupiter quote/swap client using the wallet's privacy transport.
///
/// The current public API host can move. Both the v1 "lite" host and the
/// legacy v6 host are attempted at runtime, and the host that answered the
/// quote is reused for the swap; if it fails, the other host is tried.
class JupiterSwapService {
  JupiterSwapService({
    http.Client? client,
    bool Function()? killSwitch,
    Duration? timeout,
  }) : _client = client ?? createRpcClient(),
       _killSwitch = killSwitch ?? (() => false),
       _timeout = timeout ?? const Duration(seconds: 20);

  static const defaultBases = <String>[
    'https://lite-api.jup.ag/swap/v1',
    'https://quote-api.jup.ag/v6',
  ];

  final http.Client _client;
  final bool Function() _killSwitch;
  final Duration _timeout;
  String? _preferredBase;

  void dispose() => _client.close();

  Iterable<String> _orderedBases() sync* {
    final preferred = _preferredBase;
    if (preferred != null && preferred.isNotEmpty) yield preferred;
    for (final base in defaultBases) {
      if (base != preferred) yield base;
    }
  }

  void _checkKillSwitch() {
    if (_killSwitch()) {
      throw const JupiterSwapException(
        'The network kill switch is on: no Jupiter request is allowed.',
      );
    }
  }

  Future<JupiterQuote> quote({
    required String inputMint,
    required String outputMint,
    required BigInt amount,
    required int slippageBps,
  }) async {
    if (!SolanaWallet.isValidAddress(inputMint) ||
        !SolanaWallet.isValidAddress(outputMint)) {
      throw const JupiterSwapException('Invalid Solana mint address.');
    }
    if (inputMint == outputMint) {
      throw const JupiterSwapException(
        'Choose two different Solana assets to swap.',
      );
    }
    if (amount <= BigInt.zero) {
      throw const JupiterSwapException('Swap amount must be above zero.');
    }
    if (slippageBps < 0 || slippageBps > 10000) {
      throw const JupiterSwapException('Slippage must be between 0% and 100%.');
    }
    final errors = <String>[];
    for (final base in _orderedBases()) {
      try {
        final result = await _quoteAt(
          base,
          inputMint: inputMint,
          outputMint: outputMint,
          amount: amount,
          slippageBps: slippageBps,
        );
        _preferredBase = base;
        return result;
      } catch (error) {
        errors.add('$base: $error');
      }
    }
    throw JupiterSwapException(
      'Jupiter quote failed on every configured endpoint. '
      '${errors.join(' | ')}',
    );
  }

  Future<JupiterQuote> _quoteAt(
    String base, {
    required String inputMint,
    required String outputMint,
    required BigInt amount,
    required int slippageBps,
  }) async {
    _checkKillSwitch();
    final baseUri = Uri.parse(base);
    final uri = baseUri.replace(
      path: '${baseUri.path}/quote',
      queryParameters: {
        'inputMint': inputMint,
        'outputMint': outputMint,
        'amount': amount.toString(),
        'slippageBps': '$slippageBps',
        'swapMode': 'ExactIn',
      },
    );
    final response = await trackNativeRequest(
      chain: 'solana-mainnet',
      method: 'jupiter quote',
      action: () async {
        final response = await _client
            .get(uri, headers: const {'Accept': 'application/json'})
            .timeout(_timeout);
        if (response.statusCode != 200) {
          throw JupiterSwapException(
            'Jupiter quote endpoint returned HTTP ${response.statusCode}: '
            '${_bodySnippet(response.body)}',
          );
        }
        return response;
      },
      success: (response) => response.statusCode == 200,
    );
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const JupiterSwapException('Jupiter quote returned invalid JSON.');
    }
    final json = Map<String, dynamic>.from(decoded);
    if (json['error'] != null) {
      throw JupiterSwapException(
        'Jupiter quote error: ${json['error'] ?? json['errorMessage']}',
      );
    }
    return JupiterQuote.fromJson(
      json,
      endpoint: base,
      expectedInputMint: inputMint,
      expectedOutputMint: outputMint,
      requestedAmount: amount,
      requestedSlippageBps: slippageBps,
    );
  }

  Future<JupiterSwapPlan> swap({
    required JupiterQuote quote,
    required String userPublicKey,
  }) async {
    if (!SolanaWallet.isValidAddress(userPublicKey)) {
      throw const JupiterSwapException('Invalid Solana wallet address.');
    }
    final errors = <String>[];
    final bases = <String>[
      quote.endpoint,
      for (final base in defaultBases)
        if (base != quote.endpoint) base,
    ];
    for (final base in bases) {
      try {
        final result = await _swapAt(
          base,
          quote: quote,
          userPublicKey: userPublicKey,
        );
        _preferredBase = base;
        return result;
      } catch (error) {
        errors.add('$base: $error');
      }
    }
    throw JupiterSwapException(
      'Jupiter swap failed on every configured endpoint. '
      '${errors.join(' | ')}',
    );
  }

  Future<JupiterSwapPlan> _swapAt(
    String base, {
    required JupiterQuote quote,
    required String userPublicKey,
  }) async {
    _checkKillSwitch();
    final response = await trackNativeRequest(
      chain: 'solana-mainnet',
      method: 'jupiter swap',
      action: () async {
        final response = await _client
            .post(
              Uri.parse('$base/swap'),
              headers: const {
                'Accept': 'application/json',
                'Content-Type': 'application/json',
              },
              body: jsonEncode({
                'quoteResponse': quote.raw,
                'userPublicKey': userPublicKey,
                'wrapAndUnwrapSol': true,
                'dynamicComputeUnitLimit': true,
              }),
            )
            .timeout(_timeout);
        if (response.statusCode != 200) {
          throw JupiterSwapException(
            'Jupiter swap endpoint returned HTTP ${response.statusCode}: '
            '${_bodySnippet(response.body)}',
          );
        }
        return response;
      },
      success: (response) => response.statusCode == 200,
    );
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const JupiterSwapException('Jupiter swap returned invalid JSON.');
    }
    final json = Map<String, dynamic>.from(decoded);
    if (json['error'] != null) {
      throw JupiterSwapException(
        'Jupiter swap error: ${json['error'] ?? json['errorMessage']}',
      );
    }
    final simulationError = json['simulationError'];
    if (simulationError != null && '$simulationError'.isNotEmpty) {
      final text = simulationError is Map
          ? jsonEncode(simulationError)
          : '$simulationError';
      throw JupiterSwapException('Jupiter simulation failed: $text');
    }
    final transaction = '${json['swapTransaction'] ?? ''}'.trim();
    if (transaction.isEmpty) {
      throw const JupiterSwapException(
        'Jupiter did not return a swap transaction.',
      );
    }
    return JupiterSwapPlan(
      endpoint: base,
      base64Transaction: transaction,
      raw: json,
      lastValidBlockHeight: _intOrNull(json['lastValidBlockHeight']),
      prioritizationFeeLamports: _priorityFee(
        json['prioritizationFeeLamports'],
      ),
      computeUnitLimit: _intOrNull(json['computeUnitLimit']),
      transactionVersion: _intOrNull(json['transactionVersion']),
      createAtaTimeTaken: _doubleOrNull(json['createAtaTimeTaken']),
    );
  }

  static int? _intOrNull(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse('$value');
  }

  static int? _priorityFee(Object? value) {
    if (value is num) return value.toInt();
    if (value is Map) {
      return _intOrNull(
        value['maxLamports'] ??
            value['prioritizationFeeLamports'] ??
            value['lamports'],
      );
    }
    return _intOrNull(value);
  }

  static double? _doubleOrNull(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value');
  }

  static String _bodySnippet(String body) {
    final text = body.trim();
    return text.length <= 300 ? text : '${text.substring(0, 300)}…';
  }
}
