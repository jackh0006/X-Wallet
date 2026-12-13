import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:wallet/wallet.dart';
import 'package:web3dart/web3dart.dart';

import '../app_state.dart';
import '../widgets/swap_network_menu.dart';
import '../dex_venues.dart';
import '../price_service.dart';
import '../fee_engine.dart';
import '../models.dart';
import '../send_intent.dart';
import '../swap.dart';
import '../token_logos.dart';
import '../token_registry.dart';
import '../tx_lifecycle.dart';
import '../wallet_core.dart';
import '../widgets/hold_to_confirm.dart';
import '../widgets/network_badge.dart';
import 'common.dart';

/// Safe, exact-input swaps through the compiled V2 routers.
///
/// The quote comes from the router itself, never from a remote aggregator
/// API. Token approvals are exact-amount, the router is checked against the
/// compiled venue, and the swap is simulated before the user is asked to sign.
class SwapPage extends StatefulWidget {
  const SwapPage({super.key});

  @override
  State<SwapPage> createState() => _SwapPageState();
}

class _SwapPageState extends State<SwapPage> {
  final _amount = TextEditingController();
  final _amountFocus = FocusNode();
  Timer? _quoteDebounce;
  int _quoteSequence = 0;

  TokenInfo? _tokenIn;
  TokenInfo? _tokenOut;
  SwapQuote? _quote;
  DexVenue? _venue;
  BigInt? _balanceIn;
  BigInt? _balanceOut;
  bool _quoting = false;
  bool _busy = false;
  bool _exactOutput = false;
  String? _error;
  int _slippageBps = 50;

  @override
  void initState() {
    super.initState();
    final tokens = _availableTokens();
    _tokenIn = tokens.isNotEmpty ? tokens.first : null;
    _tokenOut = _defaultOutput(tokens);
    _amount.addListener(_onAmountChanged);
    appState.addListener(_onAppStateChanged);
    PriceService.instance.addListener(_onPricesChanged);
    _refreshBalances();
  }

  @override
  void dispose() {
    _quoteDebounce?.cancel();
    _amount.removeListener(_onAmountChanged);
    appState.removeListener(_onAppStateChanged);
    PriceService.instance.removeListener(_onPricesChanged);
    _amount.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  void _onAppStateChanged() {
    if (mounted) setState(() {});
  }

  void _onPricesChanged() {
    if (mounted) setState(() {});
  }

  List<TokenInfo> _availableTokens() {
    if (!appState.initialised) return const [];
    final native = SwapQuoter.nativeToken(appState.rpc.chain);
    return [
      native,
      ...appState.tokensForNetwork.where(
        (token) => !token.native && !appState.isTokenHidden(token),
      ),
    ];
  }

  TokenInfo? _defaultOutput(List<TokenInfo> tokens) {
    for (final token in tokens) {
      if (!token.native && token.symbol.toUpperCase() == 'USDT') return token;
    }
    for (final token in tokens) {
      if (!token.native) return token;
    }
    return null;
  }

  bool get _canUseSwap {
    if (!appState.unlocked || appState.privateKey == null) return false;
    if (appState.watchOnly || appState.onlineMode || appState.coldMode) {
      return false;
    }
    return DexVenues.supportsChain(appState.rpc.chainId);
  }

  void _onAmountChanged() {
    _quoteDebounce?.cancel();
    _quoteSequence++;
    if (_amount.text.trim().isEmpty) {
      setState(() {
        _quote = null;
        _error = null;
        _quoting = false;
      });
      return;
    }
    _quoteDebounce = Timer(const Duration(milliseconds: 550), _requestQuote);
    setState(() {
      // Do not leave an old quote usable while the user is typing a new
      // amount. The Review button must not be able to sign the previous size.
      _quote = null;
      _error = null;
    });
  }

  Future<void> _refreshBalances() async {
    final address = appState.address;
    if (!_canUseSwap) {
      if (mounted) {
        setState(() {
          _balanceIn = null;
          _balanceOut = null;
        });
      }
      return;
    }
    final tokenIn = _tokenIn;
    final tokenOut = _tokenOut;
    if (address == null || tokenIn == null || tokenOut == null) {
      if (mounted) {
        setState(() {
          _balanceIn = null;
          _balanceOut = null;
        });
      }
      return;
    }
    try {
      final balances = await Future.wait([
        _balanceOf(tokenIn, address),
        _balanceOf(tokenOut, address),
      ]);
      if (!mounted) return;
      setState(() {
        _balanceIn = balances[0];
        _balanceOut = balances[1];
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _balanceIn = null;
        _balanceOut = null;
      });
    }
  }

  Future<BigInt> _balanceOf(TokenInfo token, String address) {
    final rpc = appState.rpc;
    return token.native
        ? rpc.getNativeBalance(address)
        : rpc.getTokenBalance(token.address, address);
  }

  Future<void> _requestQuote() async {
    if (_venue != null && _venue!.chainId != appState.rpc.chainId) {
      _venue = null;
    }
    if (!_canUseSwap) return;
    final tokenIn = _tokenIn;
    final tokenOut = _tokenOut;
    if (tokenIn == null || tokenOut == null) return;
    final exactToken = _exactOutput ? tokenOut : tokenIn;
    BigInt amount;
    try {
      amount = WalletCore.parseAmount(_amount.text, exactToken.decimals);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _quote = null;
        _quoting = false;
      });
      return;
    }
    if (amount <= BigInt.zero) {
      if (!mounted) return;
      setState(() {
        _quote = null;
        _quoting = false;
      });
      return;
    }
    final sequence = ++_quoteSequence;
    setState(() {
      _quoting = true;
      _error = null;
    });
    try {
      final quote = _exactOutput
          ? await SwapQuoter.quoteExactOut(
              rpc: appState.rpc,
              tokenIn: tokenIn,
              tokenOut: tokenOut,
              amountOut: amount,
              slippageBps: _slippageBps,
              onlyVenue: _venue,
            )
          : await SwapQuoter.quote(
              rpc: appState.rpc,
              tokenIn: tokenIn,
              tokenOut: tokenOut,
              amountIn: amount,
              slippageBps: _slippageBps,
              onlyVenue: _venue,
            );
      if (!mounted || sequence != _quoteSequence) return;
      if (!_quoteValueSane(quote)) {
        setState(() {
          _quote = null;
          _quoting = false;
          _error =
              'No safe live route: the quoted output is worth less than half '
              'the input. The reviewed V2 pool is too thin for this amount. '
              'Reduce the size, choose another pair, or use a deeper venue.';
        });
        return;
      }
      setState(() {
        _quote = quote;
        _quoting = false;
      });
    } catch (error) {
      if (!mounted || sequence != _quoteSequence) return;
      setState(() {
        _quote = null;
        _quoting = false;
        _error = error
            .toString()
            .replaceFirst('Exception: ', '')
            .replaceFirst('StateError: ', '');
      });
    }
  }

  bool _quoteValueSane(SwapQuote quote) {
    final inPrice = PriceService.instance.price(
      TokenRegistry.of(quote.tokenIn).symbol,
    );
    final outPrice = PriceService.instance.price(
      TokenRegistry.of(quote.tokenOut).symbol,
    );
    if (inPrice == null || outPrice == null) return true;
    final inUsd = PriceService.instance.usdValue(
      quote.amountIn,
      quote.tokenIn.decimals,
      inPrice,
    );
    final outUsd = PriceService.instance.usdValue(
      quote.amountOut,
      quote.tokenOut.decimals,
      outPrice,
    );
    if (inUsd == null || outUsd == null || inUsd <= 0 || outUsd <= 0) {
      return true;
    }
    // A legitimate swap may pay fees and impact; it must not lose more than
    // half of the reviewed value to a thin/misconfigured pool.
    return outUsd >= inUsd * 0.5;
  }

  void _swapTokens() {
    final oldIn = _tokenIn;
    final oldOut = _tokenOut;
    if (oldIn == null || oldOut == null) return;
    _quoteSequence++;
    setState(() {
      _tokenIn = oldOut;
      _tokenOut = oldIn;
      _quote = null;
      _error = null;
      _amount.clear();
    });
    _refreshBalances();
  }

  void _setExactOutput(bool value) {
    if (_exactOutput == value) return;
    _quoteDebounce?.cancel();
    _quoteSequence++;
    setState(() {
      _exactOutput = value;
      _quote = null;
      _error = null;
      _quoting = false;
      _amount.clear();
    });
    _amountFocus.requestFocus();
  }

  Future<TokenInfo?> _pickToken({required bool input}) async {
    final all = _availableTokens();
    final other = input ? _tokenOut : _tokenIn;
    final current = input ? _tokenIn : _tokenOut;
    final choices = [
      for (final token in all)
        if (other == null ||
            token.native != other.native ||
            token.address.toLowerCase() != other.address.toLowerCase())
          token,
    ];
    if (choices.isEmpty) return null;
    return showDialog<TokenInfo>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(input ? 'You pay' : 'You receive'),
        children: [
          for (final token in choices)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, token),
              child: Row(
                children: [
                  TokenLogo(token: token, size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          token.symbol,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          token.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  if (current != null &&
                      token.native == current.native &&
                      token.address.toLowerCase() ==
                          current.address.toLowerCase())
                    _tokenBalanceLabel(token, input ? _balanceIn : _balanceOut)
                  else
                    const Text('—', style: TextStyle(fontSize: 12)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _tokenBalanceLabel(TokenInfo token, BigInt? balance) => Text(
    balance == null || balance < BigInt.zero
        ? '—'
        : WalletCore.formatUnits(balance, token.decimals),
    style: const TextStyle(fontSize: 12),
  );

  String _balanceLine(TokenInfo token, BigInt? balance) {
    if (balance == null || balance < BigInt.zero) return 'Balance unavailable';
    return 'Balance: ${WalletCore.formatUnits(balance, token.decimals)} '
        '${token.symbol}';
  }

  Future<void> _review() async {
    if (_busy) return;
    if (!_canUseSwap) {
      showError(
        context,
        appState.watchOnly || appState.onlineMode
            ? 'A watch-only wallet cannot sign a swap. Open a wallet with its '
                  'private key.'
            : appState.coldMode
            ? 'The cold signer cannot swap online.'
            : 'Unlock a wallet to swap.',
      );
      return;
    }
    final tokenIn = _tokenIn;
    final tokenOut = _tokenOut;
    if (tokenIn == null || tokenOut == null) return;
    final exactToken = _exactOutput ? tokenOut : tokenIn;
    BigInt amount;
    try {
      amount = WalletCore.parseAmount(_amount.text, exactToken.decimals);
    } catch (error) {
      showError(context, error);
      return;
    }
    if (amount <= BigInt.zero) {
      showError(
        context,
        _exactOutput
            ? 'Enter the amount you want to receive.'
            : 'Enter the amount you want to pay.',
      );
      return;
    }
    var quote = _quote;
    final quoteMatches =
        quote != null &&
        !quote.stale &&
        quote.exactOutput == _exactOutput &&
        (_exactOutput ? quote.amountOut == amount : quote.amountIn == amount) &&
        quote.tokenIn.address.toLowerCase() == tokenIn.address.toLowerCase() &&
        quote.tokenOut.address.toLowerCase() == tokenOut.address.toLowerCase();
    if (!quoteMatches) {
      await _requestQuote();
      if (!mounted) return;
      quote = _quote;
    }
    if (quote == null) {
      showError(context, _error ?? 'No usable quote yet.');
      return;
    }
    if (quote.extremeImpact) {
      showError(
        context,
        'Price impact is ${_percent(quote.priceImpactBps)}. This swap would '
        'move the pool too far; use a smaller amount or a different pair.',
      );
      return;
    }
    final from = appState.address;
    if (from == null) return;
    if (appState.hasUnresolvedBroadcast(from)) {
      showError(
        context,
        'A previous transaction from this wallet has an unknown broadcast '
        'result. Resolve it in Activity before swapping.',
      );
      return;
    }
    if (appState.pendingTxs.any(
      (tx) => tx.from.toLowerCase() == from.toLowerCase(),
    )) {
      showError(
        context,
        'You already have a pending transaction from this wallet. Wait for it '
        'to confirm or resolve it in Activity before swapping.',
      );
      return;
    }
    final feePreset = await _pickFee();
    if (feePreset == null || !mounted) return;

    for (final token in [tokenIn, tokenOut]) {
      if (token.native) continue;
      final meta = await appState.rpc.tokenMeta(token.address);
      if (meta.decimals != token.decimals ||
          meta.symbol.toUpperCase() != token.symbol.toUpperCase()) {
        if (!mounted) return;
        showError(
          context,
          'The token contract now reports ${meta.symbol} with '
          '${meta.decimals} decimals, while this wallet has ${token.symbol} '
          'with ${token.decimals}. Remove and re-add the token before '
          'swapping.',
        );
        return;
      }
    }

    final requiredIn = quote.exactOutput ? quote.amountInMax : amount;
    final balance = await _balanceOf(tokenIn, from);
    if (!mounted) return;
    if (balance < requiredIn) {
      showError(
        context,
        quote.exactOutput
            ? 'Insufficient ${tokenIn.symbol}. The maximum this swap can take '
                  'is ${WalletCore.formatUnits(requiredIn, tokenIn.decimals)}; '
                  'you have ${WalletCore.formatUnits(balance, tokenIn.decimals)}.'
            : 'Insufficient ${tokenIn.symbol}. You have '
                  '${WalletCore.formatUnits(balance, tokenIn.decimals)}.',
      );
      return;
    }

    if (!tokenIn.native) {
      final venue = quote.venue;
      BigInt allowance;
      try {
        allowance = await SwapQuoter.allowance(
          rpc: appState.rpc,
          token: tokenIn.address,
          owner: from,
          spender: venue.router,
        );
      } catch (error) {
        if (!mounted) return;
        showError(context, 'Could not read the current allowance: $error');
        return;
      }
      if (allowance < requiredIn) {
        final approved = await _runApproval(
          venue: venue,
          tokenIn: tokenIn,
          amountIn: requiredIn,
          allowance: allowance,
          feePreset: feePreset,
          exactOutput: quote.exactOutput,
        );
        if (!approved || !mounted) return;
        // The pool may have moved while the approval confirmed. Re-quote and
        // refuse to continue if the new input cap or output moved against the
        // user. The approval itself stays exact.
        await _requestQuote();
        if (!mounted) return;
        final refreshed = _quote;
        if (refreshed == null) {
          showError(context, _error ?? 'The quote changed; review again.');
          return;
        }
        if (refreshed.venue.key != venue.key) {
          setState(() {
            _quote = refreshed;
            _error =
                'The best route moved to ${refreshed.venue.label} after the '
                'approval. Review the new quote; a new exact approval is '
                'required for that router.';
          });
          showError(
            context,
            'The best route moved to ${refreshed.venue.label}. Nothing was '
            'swapped. Review the new quote.',
          );
          return;
        }
        if (quote.exactOutput && refreshed.amountInMax > requiredIn) {
          setState(() {
            _quote = refreshed;
            _error =
                'The required input moved above the amount you approved. '
                'Review the new quote; a new approval is required.';
          });
          showError(
            context,
            'The required input moved above the amount you approved. Nothing '
            'was swapped. Review the refreshed quote.',
          );
          return;
        }
        if (!quote.exactOutput && refreshed.amountOut < quote.amountOutMin) {
          setState(() {
            _quote = refreshed;
            _error =
                'The price moved below the minimum you reviewed. Review the '
                'new quote before swapping.';
          });
          showError(
            context,
            'Price moved below the minimum you reviewed. Nothing was swapped. '
            'Review the refreshed quote.',
          );
          return;
        }
        quote = refreshed;
      }
    }

    final balanceAfter = await _balanceOf(tokenIn, from);
    if (!mounted) return;
    final requiredAfter = quote.exactOutput
        ? quote.amountInMax
        : quote.amountIn;
    if (balanceAfter < requiredAfter) {
      showError(context, 'Insufficient ${tokenIn.symbol} after the approval.');
      return;
    }
    await _sendSwap(quote: quote, feePreset: feePreset);
  }

  Future<void> _showVenueComparison() async {
    final tokenIn = _tokenIn;
    final tokenOut = _tokenOut;
    if (tokenIn == null || tokenOut == null) return;
    final exactToken = _exactOutput ? tokenOut : tokenIn;
    BigInt amount;
    try {
      amount = WalletCore.parseAmount(_amount.text, exactToken.decimals);
    } catch (_) {
      showError(context, 'Enter an amount first.');
      return;
    }
    if (amount <= BigInt.zero) {
      showError(context, 'Enter an amount first.');
      return;
    }
    final venues = DexVenues.forChainIdAll(appState.rpc.chainId);
    if (venues.isEmpty) return;
    final future = Future.wait([
      for (final venue in venues)
        SwapQuoter.quoteVenue(
          rpc: appState.rpc,
          tokenIn: tokenIn,
          tokenOut: tokenOut,
          amountIn: _exactOutput ? null : amount,
          amountOut: _exactOutput ? amount : null,
          slippageBps: _slippageBps,
          exactOutput: _exactOutput,
          venue: venue,
        ),
    ]);
    if (!mounted) return;
    final choice = await showDialog<_VenueChoice>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Compare exchanges'),
        content: SizedBox(
          width: 480,
          child: FutureBuilder<List<SwapVenueQuote>>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 22),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 10),
                      Text('Reading live routes from each venue…'),
                    ],
                  ),
                );
              }
              final results = snapshot.data ?? const <SwapVenueQuote>[];
              final available = [
                for (final result in results)
                  if (result.available) result,
              ];
              SwapVenueQuote? best;
              for (final result in available) {
                if (best == null) {
                  best = result;
                  continue;
                }
                if (_exactOutput) {
                  if (result.quote!.amountIn < best.quote!.amountIn) {
                    best = result;
                  }
                } else if (result.quote!.amountOut > best.quote!.amountOut) {
                  best = result;
                }
              }
              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _exactOutput
                          ? 'You receive exactly ${WalletCore.formatUnits(amount, tokenOut.decimals)} ${tokenOut.symbol}. The best live input is highlighted.'
                          : 'You pay ${WalletCore.formatUnits(amount, tokenIn.decimals)} ${tokenIn.symbol}. The best live output is highlighted.',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final result in results)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        enabled: result.available,
                        leading: Icon(
                          identical(result, best)
                              ? Icons.star
                              : Icons.swap_horiz,
                          color: identical(result, best)
                              ? const Color(0xFFF0B90B)
                              : null,
                        ),
                        title: Text(result.venue.label),
                        subtitle: result.available
                            ? Text(
                                _exactOutput
                                    ? 'Pay ≈ ${WalletCore.formatUnits(result.quote!.amountIn, tokenIn.decimals)} '
                                          '${tokenIn.symbol} · max ${WalletCore.formatUnits(result.quote!.amountInMax, tokenIn.decimals)} ${tokenIn.symbol}'
                                    : 'Receive ≈ ${WalletCore.formatUnits(result.quote!.amountOut, tokenOut.decimals)} '
                                          '${tokenOut.symbol} · min ${WalletCore.formatUnits(result.quote!.amountOutMin, tokenOut.decimals)} ${tokenOut.symbol}',
                                style: const TextStyle(fontSize: 12),
                              )
                            : Text(
                                'No live route right now. ${result.error ?? ''}',
                                style: const TextStyle(fontSize: 12),
                              ),
                        trailing: identical(result, best)
                            ? const Chip(label: Text('BEST'))
                            : result.available
                            ? const Icon(Icons.chevron_right)
                            : null,
                        onTap: result.available
                            ? () => Navigator.pop(
                                dialogContext,
                                _VenueChoice(result.venue),
                              )
                            : null,
                      ),
                    const SizedBox(height: 4),
                    Text(
                      'These are live eth_call quotes. Nothing is signed or sent. '
                      'The best venue can move before you confirm.',
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton.tonal(
            onPressed: () =>
                Navigator.pop(dialogContext, const _VenueChoice(null)),
            child: const Text('Use best route'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    setState(() {
      _venue = choice.venue;
      _quote = null;
      _error = null;
    });
    _requestQuote();
  }

  Future<FeePreset?> _pickFee() async {
    final rpc = appState.rpc;
    FeeQuote quote;
    try {
      quote = await rpc.feeQuote();
    } catch (error) {
      if (!mounted) return null;
      showError(context, 'Could not read live network fees: $error');
      return null;
    }
    if (!mounted) return null;
    unawaited(
      PriceService.instance.ensurePrices([appState.rpc.chain.nativeSymbol]),
    );
    return showDialog<FeePreset>(
      context: context,
      builder: (dialogContext) => AnimatedBuilder(
        animation: PriceService.instance,
        builder: (context, _) => SimpleDialog(
          title: const Text('Network fee'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                '${quote.reason}\nSource: ${quote.sourceLabel} · confidence '
                '${quote.confidence}',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            for (final preset in quote.presets)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, preset),
                child: Row(
                  children: [
                    Icon(
                      preset.recommended ? Icons.star : Icons.circle_outlined,
                      size: 16,
                      color: preset.recommended
                          ? const Color(0xFFF0B90B)
                          : Theme.of(dialogContext)
                                .colorScheme
                                .onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            preset.label,
                            style: TextStyle(
                              fontWeight: preset.recommended
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                          Text(
                            'Max ${WalletCore.formatUnits(preset.maxFeePerGas, 9)} '
                            'gwei · ${preset.target}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          Builder(
                            builder: (_) {
                              final native = PriceService.instance.price(
                                appState.rpc.chain.nativeSymbol,
                              );
                              final expected =
                                  BigInt.from(180000) *
                                  preset.expectedFeePerGas;
                              final usd = native == null
                                  ? null
                                  : PriceService.instance.usdValue(
                                      expected,
                                      18,
                                      native,
                                    );
                              return Text(
                                usd == null
                                    ? 'Network fee ≈ 180k gas · USD unavailable'
                                    : '≈ ${usdLabel(usd)} at 180k gas',
                                style: const TextStyle(fontSize: 11),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  bool _needsApprovalReset(TokenInfo token) {
    const resetTokens = {
      '0x55d398326f99059ff775485246999027b3197955', // BSC USDT
      '0xdac17f958d2ee523a2206206994597c13d831ec7', // Ethereum USDT
    };
    return resetTokens.contains(token.address.toLowerCase());
  }

  Future<bool> _runApproval({
    required DexVenue venue,
    required TokenInfo tokenIn,
    required BigInt amountIn,
    required BigInt allowance,
    required FeePreset feePreset,
    required bool exactOutput,
  }) async {
    var current = allowance;
    if (_needsApprovalReset(tokenIn) && current > BigInt.zero) {
      final ok = await _sendApproval(
        venue: venue,
        tokenIn: tokenIn,
        spender: venue.router,
        amount: BigInt.zero,
        feePreset: feePreset,
        resetFirst: true,
        exactOutput: exactOutput,
      );
      if (!ok) return false;
      current = BigInt.zero;
    }
    if (current >= amountIn) return true;
    return _sendApproval(
      venue: venue,
      tokenIn: tokenIn,
      spender: venue.router,
      amount: amountIn,
      feePreset: feePreset,
      resetFirst: false,
      exactOutput: exactOutput,
    );
  }

  Future<bool> _sendApproval({
    required DexVenue venue,
    required TokenInfo tokenIn,
    required String spender,
    required BigInt amount,
    required FeePreset feePreset,
    required bool resetFirst,
    required bool exactOutput,
  }) async {
    final from = appState.address!;
    final rpc = appState.rpc;
    final data = SwapQuoter.approveData(spender, amount);
    setState(() => _busy = true);
    try {
      await rpc.simulateTransfer(from: from, to: tokenIn.address, data: data);
      final gasEstimate = await rpc.estimateGas(
        from: from,
        to: tokenIn.address,
        data: data,
      );
      final gasLimit = SendIntent.gasLimitWithBuffer(gasEstimate);
      final nonce = await rpc.getNonce(from);
      final nativeBalance = await rpc.getNativeBalance(from);
      final maxFee = gasLimit * feePreset.maxFeePerGas;
      if (nativeBalance < maxFee) {
        throw StateError(
          'Insufficient ${rpc.chain.nativeSymbol} for the approval gas cap.',
        );
      }
      if (!mounted) return false;
      final confirmed = await _confirmApproval(
        venue: venue,
        tokenIn: tokenIn,
        spender: spender,
        amount: amount,
        resetFirst: resetFirst,
        exactOutput: exactOutput,
        gasEstimate: gasEstimate,
        gasLimit: gasLimit,
        maxFee: maxFee,
        feePreset: feePreset,
      );
      if (!confirmed || !mounted) return false;
      final reviewSession = appState.signingSessionGeneration;
      final key = appState.privateKey;
      if (key == null) {
        throw StateError('No private key is in memory.');
      }
      bool stillAuthorized() =>
          mounted &&
          appState.unlocked &&
          !appState.appLocked &&
          !appState.coldMode &&
          appState.signingSessionGeneration == reviewSession &&
          appState.address?.toLowerCase() == from.toLowerCase() &&
          rpc.chainId == venue.chainId &&
          identical(appState.privateKey, key);
      if (!stillAuthorized()) {
        throw StateError('The wallet or settings changed before signing.');
      }
      final tx = Transaction(
        from: EthereumAddress.fromHex(from),
        to: EthereumAddress.fromHex(tokenIn.address),
        value: null,
        data: data,
        maxGas: gasLimit.toInt(),
        nonce: nonce,
        maxFeePerGas: feePreset.mode == 'eip1559'
            ? EtherAmount.inWei(feePreset.maxFeePerGas)
            : null,
        maxPriorityFeePerGas: feePreset.mode == 'eip1559'
            ? EtherAmount.inWei(feePreset.priorityFeePerGas)
            : null,
        gasPrice: feePreset.mode == 'legacy'
            ? EtherAmount.inWei(feePreset.gasPrice ?? BigInt.zero)
            : null,
      );
      final signed = await rpc.signOnly(
        tx,
        key,
        isAuthorized: stillAuthorized,
        dexOperation: true,
        dexRouter: venue.router,
        dexSpender: venue.router,
      );
      final pending = PendingTx(
        hash: signed.hash,
        network: rpc.network,
        from: from,
        to: tokenIn.address,
        native: false,
        assetSymbol: tokenIn.symbol,
        assetAddress: tokenIn.address,
        amountRaw: amount.toString(),
        amountHuman: WalletCore.formatUnits(amount, tokenIn.decimals),
        decimals: tokenIn.decimals,
        gasLimit: gasLimit.toString(),
        nonce: nonce,
        mode: feePreset.mode,
        priorityFeePerGas: feePreset.priorityFeePerGas.toString(),
        maxFeePerGas: feePreset.maxFeePerGas.toString(),
        gasPrice: (feePreset.gasPrice ?? BigInt.zero).toString(),
        sentAt: DateTime.now().toIso8601String(),
        tierLabel: feePreset.label,
        rawHex: signed.rawHex,
        status: 'signed',
        note: 'approval',
      );
      await appState.addPendingTx(pending);
      if (!stillAuthorized()) {
        if (mounted) {
          await showMessage(
            context,
            'Signed approval not broadcast',
            'The wallet or settings changed after signing. The exact signed '
                'approval was saved locally but was not sent. Review it in '
                'Activity before continuing.',
          );
        }
        return false;
      }
      try {
        await rpc.sendRawHex(signed.rawHex);
        await appState.updatePendingTx(
          signed.hash,
          (row) => row.copyWith(status: 'broadcast'),
        );
      } catch (error) {
        final reading = readBroadcastError(error.toString());
        if (reading.verdict == BroadcastVerdict.acceptedKnown) {
          await appState.updatePendingTx(
            signed.hash,
            (row) => row.copyWith(status: 'broadcast'),
          );
        } else if (broadcastRefusalIsDefinitive(reading.verdict)) {
          await appState.removePendingTx(signed.hash);
          if (mounted) {
            await showMessage(
              context,
              'Approval not sent',
              '${reading.plainWords}\n\nThe approval bytes were not accepted. '
                  'Choose the approval step again.',
            );
          }
          return false;
        } else {
          await appState.updatePendingTx(
            signed.hash,
            (row) => row.copyWith(status: 'unknown'),
          );
          if (mounted) {
            await showMessage(
              context,
              'Approval result is unknown',
              'The node did not confirm the approval broadcast. Check '
                  'Activity for ${signed.hash} before trying again.',
            );
          }
          return false;
        }
      }
      final receipt = await _waitForReceipt(signed.hash);
      if (receipt == null) {
        if (mounted) {
          showInfo(
            context,
            'Approval is still pending. Wait for it to confirm before swapping.',
          );
        }
        return false;
      }
      if (receipt.status != true) {
        await appState.removePendingTx(signed.hash);
        if (mounted) showError(context, 'The approval transaction reverted.');
        return false;
      }
      await appState.removePendingTx(signed.hash);
      if (mounted) {
        showInfo(
          context,
          resetFirst
              ? 'Allowance reset to zero. The exact approval is next.'
              : 'Exact approval confirmed. Reviewing the swap next.',
        );
      }
      return true;
    } catch (error) {
      if (mounted) showError(context, error);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmApproval({
    required DexVenue venue,
    required TokenInfo tokenIn,
    required String spender,
    required BigInt amount,
    required bool resetFirst,
    required bool exactOutput,
    required BigInt gasEstimate,
    required BigInt gasLimit,
    required BigInt maxFee,
    required FeePreset feePreset,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Review approval'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                resetFirst
                    ? 'Reset the current allowance to zero first. This token '
                          'requires a zero reset before a new approval.'
                    : exactOutput
                    ? 'Approve up to ${WalletCore.formatUnits(amount, tokenIn.decimals)} '
                          '${tokenIn.symbol}. This is the maximum input for the '
                          'exact-output swap, not an unlimited approval.'
                    : 'Approve exactly ${WalletCore.formatUnits(amount, tokenIn.decimals)} '
                          '${tokenIn.symbol}. This is not an unlimited approval.',
              ),
              const SizedBox(height: 10),
              Text('Token: ${tokenIn.symbol}'),
              SelectableText(
                tokenIn.address,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
              const SizedBox(height: 6),
              Text('Spender: ${venue.label} router'),
              SelectableText(
                spender,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
              const SizedBox(height: 6),
              Text(
                'Gas simulation: ${gasEstimate.toString()} units · limit '
                '${gasLimit.toString()} (20% buffer)',
              ),
              Text(
                'Maximum gas reserve: ${WalletCore.formatEther(maxFee)} '
                '${appState.rpc.chain.nativeSymbol}',
              ),
              Text('Fee tier: ${feePreset.label} · ${feePreset.target}'),
              const SizedBox(height: 10),
              Text(
                exactOutput
                    ? 'The router may take less than the approved maximum but '
                          'never more. You can revoke the remaining allowance '
                          'later by approving zero.'
                    : 'The router may move only the approved amount. You can '
                          'revoke the remaining allowance later by approving '
                          'zero.',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;
    return showHoldToConfirm(
      context,
      title: resetFirst ? 'Hold to reset approval' : 'Hold to approve',
      message:
          'This signs an ${exactOutput ? 'maximum-input' : 'exact-amount'} '
          'token approval for ${venue.label}. Releasing early cancels; nothing '
          'is signed or sent.',
      label: resetFirst ? 'Hold to reset' : 'Hold to approve',
    );
  }

  Future<void> _sendSwap({
    required SwapQuote quote,
    required FeePreset feePreset,
  }) async {
    final venue = quote.venue;
    final from = appState.address!;
    final rpc = appState.rpc;
    final deadline = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 20 * 60;
    final data = SwapQuoter.swapData(
      quote: quote,
      recipient: from,
      deadline: deadline,
    );
    final value = quote.tokenIn.native
        ? (quote.exactOutput ? quote.amountInMax : quote.amountIn)
        : null;
    setState(() => _busy = true);
    try {
      await rpc.simulateTransfer(
        from: from,
        to: venue.router,
        value: value,
        data: data,
      );
      final gasEstimate = await rpc.estimateGas(
        from: from,
        to: venue.router,
        value: value,
        data: data,
      );
      final gasLimit = SendIntent.gasLimitWithBuffer(gasEstimate);
      final nonce = await rpc.getNonce(from);
      final nativeBalance = await rpc.getNativeBalance(from);
      final maxFee = gasLimit * feePreset.maxFeePerGas;
      final requiredNative = (value ?? BigInt.zero) + maxFee;
      if (nativeBalance < requiredNative) {
        throw StateError(
          'Insufficient ${rpc.chain.nativeSymbol} for the swap and its '
          'maximum gas cap.',
        );
      }
      if (!mounted) return;
      final confirmed = await _confirmSwap(
        quote: quote,
        gasEstimate: gasEstimate,
        gasLimit: gasLimit,
        maxFee: maxFee,
        feePreset: feePreset,
      );
      if (!confirmed || !mounted) return;
      final reviewSession = appState.signingSessionGeneration;
      final key = appState.privateKey;
      if (key == null) throw StateError('No private key is in memory.');
      bool stillAuthorized() =>
          mounted &&
          appState.unlocked &&
          !appState.appLocked &&
          !appState.coldMode &&
          appState.signingSessionGeneration == reviewSession &&
          appState.address?.toLowerCase() == from.toLowerCase() &&
          rpc.chainId == venue.chainId &&
          identical(appState.privateKey, key);
      if (!stillAuthorized()) {
        throw StateError('The wallet or settings changed before signing.');
      }
      final tx = Transaction(
        from: EthereumAddress.fromHex(from),
        to: EthereumAddress.fromHex(venue.router),
        value: value == null ? null : EtherAmount.inWei(value),
        data: data,
        maxGas: gasLimit.toInt(),
        nonce: nonce,
        maxFeePerGas: feePreset.mode == 'eip1559'
            ? EtherAmount.inWei(feePreset.maxFeePerGas)
            : null,
        maxPriorityFeePerGas: feePreset.mode == 'eip1559'
            ? EtherAmount.inWei(feePreset.priorityFeePerGas)
            : null,
        gasPrice: feePreset.mode == 'legacy'
            ? EtherAmount.inWei(feePreset.gasPrice ?? BigInt.zero)
            : null,
      );
      final signed = await rpc.signOnly(
        tx,
        key,
        isAuthorized: stillAuthorized,
        dexOperation: true,
        dexRouter: venue.router,
      );
      final pending = PendingTx(
        hash: signed.hash,
        network: rpc.network,
        from: from,
        to: venue.router,
        native: quote.tokenIn.native,
        assetSymbol: quote.tokenIn.symbol,
        assetAddress: quote.tokenIn.native ? '' : quote.tokenIn.address,
        amountRaw: (quote.exactOutput ? quote.amountInMax : quote.amountIn)
            .toString(),
        amountHuman: WalletCore.formatUnits(
          quote.exactOutput ? quote.amountInMax : quote.amountIn,
          quote.tokenIn.decimals,
        ),
        decimals: quote.tokenIn.decimals,
        gasLimit: gasLimit.toString(),
        nonce: nonce,
        mode: feePreset.mode,
        priorityFeePerGas: feePreset.priorityFeePerGas.toString(),
        maxFeePerGas: feePreset.maxFeePerGas.toString(),
        gasPrice: (feePreset.gasPrice ?? BigInt.zero).toString(),
        sentAt: DateTime.now().toIso8601String(),
        tierLabel: feePreset.label,
        rawHex: signed.rawHex,
        status: 'signed',
        note: 'swap',
      );
      await appState.addPendingTx(pending);
      if (!stillAuthorized()) {
        if (mounted) {
          await showMessage(
            context,
            'Signed swap not broadcast',
            'The wallet or settings changed after signing. The exact signed '
                'swap was saved locally but was not sent. Review it in '
                'Activity before continuing.',
          );
        }
        return;
      }
      var acceptedKnown = false;
      try {
        final returned = await rpc.sendRawHex(signed.rawHex);
        if (returned.toLowerCase() != signed.hash.toLowerCase()) {
          await appState.updatePendingTx(
            signed.hash,
            (row) => row.copyWith(status: 'unknown'),
          );
          if (mounted) {
            await showMessage(
              context,
              'Broadcast result is unknown',
              'The node returned a different hash. Check Activity for '
                  '${signed.hash} before trying again.',
            );
          }
          return;
        }
        await appState.updatePendingTx(
          signed.hash,
          (row) => row.copyWith(status: 'broadcast'),
        );
      } catch (error) {
        final reading = readBroadcastError(error.toString());
        if (reading.verdict == BroadcastVerdict.acceptedKnown) {
          acceptedKnown = true;
          await appState.updatePendingTx(
            signed.hash,
            (row) => row.copyWith(status: 'broadcast'),
          );
        } else if (broadcastRefusalIsDefinitive(reading.verdict)) {
          await appState.removePendingTx(signed.hash);
          if (mounted) {
            await showMessage(
              context,
              'Swap not sent',
              '${reading.plainWords}\n\nThe signed swap was not accepted. '
                  'Review the route and fee, then try again.',
            );
          }
          return;
        } else {
          await appState.updatePendingTx(
            signed.hash,
            (row) => row.copyWith(status: 'unknown'),
          );
          if (mounted) {
            await showMessage(
              context,
              'Broadcast result is unknown',
              'The node did not confirm the swap. Check Activity for '
                  '${signed.hash} before trying again.',
            );
          }
          return;
        }
      }
      if (mounted) {
        showInfo(
          context,
          acceptedKnown
              ? 'Swap accepted (already known): ${signed.hash}'
              : 'Swap broadcast: ${signed.hash}',
        );
      }
      final receipt = await _waitForReceipt(signed.hash);
      if (receipt == null) {
        if (mounted) {
          showInfo(
            context,
            'Swap is still pending. Check Activity or the explorer for the result.',
          );
        }
        return;
      }
      final success = receipt.status == true;
      final gasUsed = receipt.gasUsed ?? gasEstimate;
      final effectivePrice =
          receipt.effectiveGasPrice?.getInWei ?? feePreset.expectedFeePerGas;
      final feeWei = gasUsed * effectivePrice;
      final blockNumber = receipt.blockNumber.useAbsolute
          ? receipt.blockNumber.blockNum
          : 0;
      final latest = await rpc.latestBlockStamp();
      final confirmations = latest != null && blockNumber > 0
          ? latest.number - blockNumber + 1
          : 0;
      final finalizedNumber = await rpc.finalizedBlockNumber();
      final finalized =
          finalizedNumber != null &&
          blockNumber > 0 &&
          finalizedNumber >= blockNumber;
      final saved = await appState.addLocalReceipt(
        LocalReceipt(
          hash: signed.hash,
          network: rpc.network,
          chainId: rpc.chainId,
          status: success ? 'success' : 'reverted',
          from: from,
          to: venue.router,
          assetSymbol: quote.tokenIn.symbol,
          assetAddress: quote.tokenIn.native ? '' : quote.tokenIn.address,
          amountHuman: WalletCore.formatUnits(
            quote.exactOutput ? quote.amountInMax : quote.amountIn,
            quote.tokenIn.decimals,
          ),
          amountRaw: (quote.exactOutput ? quote.amountInMax : quote.amountIn)
              .toString(),
          decimals: quote.tokenIn.decimals,
          nonce: nonce,
          gasLimit: gasLimit.toString(),
          gasUsed: gasUsed.toString(),
          feeWei: feeWei.toString(),
          blockNumber: blockNumber,
          confirmations: confirmations,
          verifiedNodes: 1,
          finalized: finalized,
          tierLabel: feePreset.label,
          reason: success ? 'Swap completed' : 'Swap reverted',
          nodeUsed: rpc.activeRpc,
          transport: rpc.routeDescription,
          savedAt: DateTime.now().toIso8601String(),
          effectiveGasPriceWei: effectivePrice.toString(),
          rawTxHex: signed.rawHex,
          txType: feePreset.mode,
          inputData: bytesToHex(data, include0x: true),
          note: quote.exactOutput
              ? 'Exact-output swap: receive '
                    '${WalletCore.formatUnits(quote.amountOut, quote.tokenOut.decimals)} '
                    '${quote.tokenOut.symbol}, pay up to '
                    '${WalletCore.formatUnits(quote.amountInMax, quote.tokenIn.decimals)} '
                    '${quote.tokenIn.symbol} via ${venue.label}.'
              : 'Swap ${WalletCore.formatUnits(quote.amountIn, quote.tokenIn.decimals)} '
                    '${quote.tokenIn.symbol} via ${venue.label}; minimum '
                    '${WalletCore.formatUnits(quote.amountOutMin, quote.tokenOut.decimals)} '
                    '${quote.tokenOut.symbol}.',
        ),
      );
      if (!mounted) return;
      if (saved) {
        await appState.removePendingTx(signed.hash);
        if (!mounted) return;
        showMessage(
          context,
          success ? 'Swap confirmed' : 'Swap reverted',
          success
              ? 'The swap is finalized. The receipt is saved on this device.'
              : 'The swap transaction reverted. Gas was paid, but no swap '
                    'output was received.',
        );
      } else {
        showMessage(
          context,
          success ? 'Swap confirmed' : 'Swap reverted',
          'The transaction is final, but the local receipt could not be saved. '
          'The pending row was kept so the hash is not lost.',
        );
      }
      setState(() {
        _amount.clear();
        _quote = null;
        _error = null;
      });
      await _refreshBalances();
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmSwap({
    required SwapQuote quote,
    required BigInt gasEstimate,
    required BigInt gasLimit,
    required BigInt maxFee,
    required FeePreset feePreset,
  }) async {
    final scheme = Theme.of(context).colorScheme;
    final nativePrice = PriceService.instance.price(
      appState.rpc.chain.nativeSymbol,
    );
    final expectedFee = gasEstimate * feePreset.expectedFeePerGas;
    final feeUsd = PriceService.instance.usdValue(expectedFee, 18, nativePrice);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Review swap'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                quote.exactOutput ? 'You pay (estimated)' : 'You pay',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              Text(
                '${WalletCore.formatUnits(quote.amountIn, quote.tokenIn.decimals)} '
                '${quote.tokenIn.symbol}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (quote.exactOutput)
                Text(
                  'Maximum you pay: '
                  '${WalletCore.formatUnits(quote.amountInMax, quote.tokenIn.decimals)} '
                  '${quote.tokenIn.symbol}',
                  style: const TextStyle(fontSize: 12),
                ),
              const SizedBox(height: 8),
              Text(
                quote.exactOutput
                    ? 'You receive exactly'
                    : 'You receive (estimated)',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              Text(
                '${WalletCore.formatUnits(quote.amountOut, quote.tokenOut.decimals)} '
                '${quote.tokenOut.symbol}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                quote.exactOutput
                    ? 'Exact output is enforced by the router; unused input is '
                          'refunded for a native-coin swap.'
                    : 'Minimum received: '
                          '${WalletCore.formatUnits(quote.amountOutMin, quote.tokenOut.decimals)} '
                          '${quote.tokenOut.symbol}',
              ),
              Text('Slippage: ${_percent(quote.slippageBps)}'),
              Text('Price impact: ${_percent(quote.priceImpactBps)}'),
              Text('Pool fee: ${_percent(quote.poolFeeBps)} (included)'),
              Text('Route: ${quote.routeLabel}'),
              Text('DEX: ${quote.venue.label}'),
              const SizedBox(height: 6),
              Text(
                quote.tokenIn.native
                    ? 'Input: native ${quote.tokenIn.symbol}'
                    : 'Input token contract: ${quote.tokenIn.symbol}',
                style: const TextStyle(fontSize: 12),
              ),
              if (!quote.tokenIn.native)
                SelectableText(
                  quote.tokenIn.address,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                ),
              Text(
                quote.tokenOut.native
                    ? 'Output: native ${quote.tokenOut.symbol}'
                    : 'Output token contract: ${quote.tokenOut.symbol}',
                style: const TextStyle(fontSize: 12),
              ),
              if (!quote.tokenOut.native)
                SelectableText(
                  quote.tokenOut.address,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                ),
              SelectableText(
                'Router: ${quote.venue.router}',
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              ),
              Text(
                'Network fee cap: ${WalletCore.formatEther(maxFee)} '
                '${appState.rpc.chain.nativeSymbol}',
              ),
              Text(
                feeUsd == null
                    ? 'Estimated fee: ~${WalletCore.formatEther(expectedFee)} '
                          '${appState.rpc.chain.nativeSymbol} (USD price unavailable)'
                    : 'Estimated network fee: ~${WalletCore.formatEther(expectedFee)} '
                          '${appState.rpc.chain.nativeSymbol} ≈ ${usdLabel(feeUsd)}',
              ),
              Text(
                'Gas simulation: ${gasEstimate.toString()} units · limit '
                '${gasLimit.toString()} (20% buffer)',
              ),
              Text('Fee tier: ${feePreset.label} · ${feePreset.target}'),
              const SizedBox(height: 10),
              if (quote.highImpact)
                const Text(
                  '⚠ High price impact. This trade moves the pool by more than '
                  '5%. A smaller amount gets a better rate.',
                  style: TextStyle(color: Colors.orangeAccent),
                ),
              Text(
                quote.exactOutput
                    ? 'The output goes to your own address. The router can take '
                          'at most the approved maximum input; unused native '
                          'input is refunded. If the pool cannot deliver the '
                          'exact output, the transaction reverts.'
                    : 'The output goes to your own address. The router can move '
                          'only the approved input amount. A pool move below '
                          'the minimum makes the transaction revert instead of '
                          'paying less.',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;
    return showHoldToConfirm(
      context,
      title: 'Hold to swap',
      message:
          'This signs the exact swap shown above. Releasing early cancels; '
          'nothing is signed or sent.',
      label: 'Hold to swap',
    );
  }

  Future<TransactionReceipt?> _waitForReceipt(String hash) async {
    for (var attempt = 0; attempt < 15; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 6));
      if (!mounted) return null;
      try {
        final receipt = await appState.rpc.receipt(hash);
        if (receipt != null) return receipt;
      } catch (_) {
        // Keep waiting; a node error is not a final outcome.
      }
    }
    return null;
  }

  String _percent(int bps) => '${(bps / 100).toStringAsFixed(2)}%';

  String _rateLine(SwapQuote quote) {
    final inAmount = quote.amountIn.toDouble();
    final outAmount = quote.amountOut.toDouble();
    if (inAmount <= 0) return '—';
    final rate =
        (outAmount / inAmount) *
        math.pow(10, quote.tokenIn.decimals - quote.tokenOut.decimals);
    final text = rate >= 1000
        ? rate.toStringAsFixed(2)
        : rate >= 1
        ? rate.toStringAsFixed(4)
        : rate.toStringAsFixed(6);
    return '1 ${quote.tokenIn.symbol} ≈ $text ${quote.tokenOut.symbol}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Swap'),
        actions: [
          const SwapNetworkMenu(),
          PopupMenuButton<int>(
            tooltip: 'Slippage tolerance',
            onSelected: (value) {
              _quoteSequence++;
              setState(() {
                _slippageBps = value;
                _quote = null;
                _error = null;
              });
              if (_tokenIn != null && _tokenOut != null) _requestQuote();
            },
            itemBuilder: (context) => [
              for (final entry in const {
                10: '0.1%',
                50: '0.5%',
                100: '1.0%',
              }.entries)
                PopupMenuItem(value: entry.key, child: Text(entry.value)),
            ],
            icon: const Icon(Icons.tune),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NetworkBadge(network: appState.rpc.network, compact: true),
                const SizedBox(height: 6),
                Text(
                  'Reviewed DEX routes on this network.',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!appState.unlocked)
              _notice(
                'Unlock a wallet to swap',
                'Open a wallet with its private key. Watch-only and cold modes '
                    'cannot sign a swap.',
              )
            else if (!_canUseSwap)
              _notice(
                'Swap unavailable here',
                appState.watchOnly || appState.onlineMode
                    ? 'This is a watch-only profile. Open a wallet with its key '
                          'to swap.'
                    : appState.coldMode
                    ? 'Cold mode is offline. Switch to a hot wallet to swap.'
                    : 'This chain has no reviewed DEX router yet. Swap is '
                          'available on BNB Smart Chain and Ethereum mainnet.',
              )
            else ...[
              _swapCard(),
              const SizedBox(height: 14),
              _quoteCard(),
              const SizedBox(height: 14),
              _actionCard(),
            ],
            const SizedBox(height: 14),
            InfoCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const CardTitle('How this swap works'),
                  const SizedBox(height: 6),
                  Text(
                    'The quote is read from several reviewed V2 DEXes '
                    '(PancakeSwap, BakerySwap and BiSwap on BNB Chain; Uniswap '
                    'and SushiSwap on Ethereum) and the best output is chosen. '
                    'The wallet does not send your address to a swap aggregator '
                    'API. Approvals are exact amounts, never unlimited. The swap '
                    'is simulated before you sign, and the minimum received is '
                    'fixed in the transaction.',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'The node still sees the router call, the token amounts and '
                    'your IP unless you use Tor. A public pool is public data.',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _notice(String title, String message) => InfoCard(
    child: EmptyState(icon: Icons.swap_horiz, title: title, message: message),
  );

  Widget _tokenField({required bool input}) {
    final token = input ? _tokenIn : _tokenOut;
    final balance = input ? _balanceIn : _balanceOut;
    final scheme = Theme.of(context).colorScheme;
    if (token == null) {
      return const ListTile(title: Text('No token available'));
    }
    final editable = input ? !_exactOutput : _exactOutput;
    final raw = input
        ? (_exactOutput ? _quote?.amountIn : _enteredAmount(token))
        : (_exactOutput ? _enteredAmount(token) : _quote?.amountOut);
    final fiat = _fiatLine(token, raw);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              input ? 'You pay' : 'You receive',
              style: TextStyle(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            if (input)
              Text(
                'Balance ${_balanceLine(token, balance).replaceFirst('Balance: ', '')}',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: editable
                  ? TextField(
                      controller: _amount,
                      focusNode: _amountFocus,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        hintText: _exactOutput ? 'Amount to receive' : '0.0',
                        border: InputBorder.none,
                        isDense: true,
                      ),
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                      ),
                    )
                  : Text(
                      raw == null
                          ? '0.0'
                          : '${input && _exactOutput ? '≈ ' : ''}'
                                '${WalletCore.formatUnits(raw, token.decimals)}',
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () async {
                final picked = await _pickToken(input: input);
                if (picked == null || !mounted) return;
                _quoteSequence++;
                setState(() {
                  if (input) {
                    _tokenIn = picked;
                  } else {
                    _tokenOut = picked;
                  }
                  _quote = null;
                  _error = null;
                });
                await _refreshBalances();
                _requestQuote();
              },
              icon: TokenLogo(token: token, size: 20),
              label: Text(token.symbol),
            ),
          ],
        ),
        if (fiat != null)
          Text(
            fiat,
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        Row(
          children: [
            if (input && !_exactOutput)
              TextButton(
                onPressed: balance == null || balance <= BigInt.zero
                    ? null
                    : () {
                        final reserve = token.native
                            ? BigInt.from(3000000000000000)
                            : BigInt.zero;
                        final usable = balance - reserve;
                        if (usable <= BigInt.zero) return;
                        _amount.text = WalletCore.formatUnits(
                          usable,
                          token.decimals,
                        );
                      },
                child: const Text('Max'),
              ),
            const Spacer(),
            if (balance != null && balance >= BigInt.zero)
              Text(
                _balanceLine(token, balance),
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
          ],
        ),
      ],
    );
  }

  BigInt? _enteredAmount(TokenInfo token) {
    try {
      final value = WalletCore.parseAmount(_amount.text, token.decimals);
      return value > BigInt.zero ? value : null;
    } catch (_) {
      return null;
    }
  }

  String? _fiatLine(TokenInfo token, BigInt? raw) {
    if (raw == null) return null;
    final presentation = TokenRegistry.of(token);
    if (!presentation.canonical) return null;
    final unit = PriceService.instance.price(presentation.symbol);
    final usd = PriceService.instance.usdValue(raw, token.decimals, unit);
    return usd == null ? null : '≈ ${usdLabel(usd)}';
  }

  Widget _swapCard() {
    return InfoCard(
      child: Column(
        children: [
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('You pay')),
                ButtonSegment(value: true, label: Text('You receive')),
              ],
              selected: {_exactOutput},
              onSelectionChanged: (selection) {
                if (selection.isNotEmpty) _setExactOutput(selection.first);
              },
            ),
          ),
          const SizedBox(height: 10),
          _tokenField(input: true),
          const SizedBox(height: 6),
          Center(
            child: IconButton.filledTonal(
              onPressed: _swapTokens,
              icon: const Icon(Icons.swap_vert),
              tooltip: 'Switch tokens',
            ),
          ),
          const SizedBox(height: 6),
          _tokenField(input: false),
        ],
      ),
    );
  }

  Widget _quoteCard() {
    final quote = _quote;
    final scheme = Theme.of(context).colorScheme;
    if (_quoting) {
      return const InfoCard(
        child: Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 10),
            Text('Finding the best route on the router…'),
          ],
        ),
      );
    }
    if (quote == null) {
      return InfoCard(
        child: Text(
          _error ??
              (_exactOutput
                  ? 'Enter the amount you want to receive to see the required '
                        'input, maximum cost, price impact and route.'
                  : 'Enter the amount you want to pay to see the live rate, '
                        'minimum received, price impact and route.'),
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
        ),
      );
    }
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardTitle(
            'Quote',
            trailing: PopupMenuButton<DexVenue?>(
              tooltip: 'Choose exchange',
              onSelected: (venue) {
                setState(() {
                  _venue = venue;
                  _quote = null;
                  _error = null;
                });
                _requestQuote();
              },
              itemBuilder: (context) => [
                const PopupMenuItem<DexVenue?>(
                  value: null,
                  child: Text('Best route'),
                ),
                for (final venue in DexVenues.forChainIdAll(
                  appState.rpc.chainId,
                ))
                  PopupMenuItem<DexVenue?>(
                    value: venue,
                    child: Text(venue.label),
                  ),
              ],
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _venue == null
                        ? 'Best now · ${quote.venue.label}'
                        : quote.venue.label,
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const Icon(Icons.arrow_drop_down, size: 18),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          _row('Rate', _rateLine(quote)),
          _row(
            'Live status',
            'route available · checked ${quote.fetchedAt.toLocal().hour.toString().padLeft(2, '0')}:'
                '${quote.fetchedAt.toLocal().minute.toString().padLeft(2, '0')}:'
                '${quote.fetchedAt.toLocal().second.toString().padLeft(2, '0')}',
          ),
          if (quote.exactOutput) ...[
            _row(
              'You receive exactly',
              '${WalletCore.formatUnits(quote.amountOut, quote.tokenOut.decimals)} '
                  '${quote.tokenOut.symbol}',
            ),
            _row(
              'Estimated pay',
              '${WalletCore.formatUnits(quote.amountIn, quote.tokenIn.decimals)} '
                  '${quote.tokenIn.symbol}',
            ),
            _row(
              'Maximum paid',
              '${WalletCore.formatUnits(quote.amountInMax, quote.tokenIn.decimals)} '
                  '${quote.tokenIn.symbol}',
            ),
          ] else
            _row(
              'Minimum received',
              '${WalletCore.formatUnits(quote.amountOutMin, quote.tokenOut.decimals)} '
                  '${quote.tokenOut.symbol}',
            ),
          _row('Price impact', _percent(quote.priceImpactBps)),
          _row('Pool fee', '${_percent(quote.poolFeeBps)} (included)'),
          _row('Route', quote.routeLabel),
          _row('Slippage', _percent(quote.slippageBps)),
          if (quote.highImpact)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '⚠ High price impact. Use a smaller amount or a different pair.',
                style: TextStyle(color: scheme.error, fontSize: 12),
              ),
            ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _showVenueComparison,
              icon: const Icon(Icons.compare_arrows, size: 16),
              label: const Text('Compare live exchanges'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 118,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );

  Widget _actionCard() {
    final quote = _quote;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[
            Text(
              _error!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 8),
          ],
          FilledButton.icon(
            onPressed: _busy || quote == null
                ? null
                : () async {
                    try {
                      await _review();
                    } catch (error) {
                      if (mounted) showError(context, error);
                    }
                  },
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.swap_horiz),
            label: Text(_busy ? 'Working…' : 'Review swap'),
          ),
          const SizedBox(height: 8),
          Text(
            _exactOutput
                ? 'Maximum-input approval only. No unlimited allowance. The '
                      'router delivers the exact output or reverts; unused '
                      'native input is refunded.'
                : 'Exact-amount approval only. No unlimited allowance. The swap '
                      'reverts rather than paying below the displayed minimum.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _VenueChoice {
  const _VenueChoice(this.venue);
  final DexVenue? venue;
}
