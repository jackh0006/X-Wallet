import 'dart:async';

import 'package:blockchain_utils/blockchain_utils.dart' show BigRational;
import 'package:flutter/material.dart';
import 'package:xrpl_dart/xrpl_dart.dart'
    show
        AmountType,
        BaseAmount,
        IssuedCurrencyAmount,
        OfferCreate,
        SubmittableTransaction;

import '../app_state.dart';
import '../widgets/hold_to_confirm.dart';
import '../xrp/xrp_issued_asset.dart';
import '../xrp/xrp_service.dart';
import '../xrp/xrp_wallet.dart';
import 'common.dart';

/// Trust lines, explicit issued assets and direct order-book trading for the
/// native XRP page. There is deliberately no built-in issuer and no pathfinding
/// or AMM route: every quote is built from `book_offers` for the selected
/// direct book.
class XrpAssetsDexPanel extends StatefulWidget {
  const XrpAssetsDexPanel({
    super.key,
    required this.service,
    required this.account,
    required this.info,
    required this.fees,
    this.onRefresh,
  });

  final XrpService service;
  final XrpAccount account;
  final XrpAccountInfo info;
  final XrpFees fees;
  final Future<void> Function()? onRefresh;

  @override
  State<XrpAssetsDexPanel> createState() => _XrpAssetsDexPanelState();
}

class _XrpAssetsDexPanelState extends State<XrpAssetsDexPanel> {
  final _amount = TextEditingController();
  final _slippage = TextEditingController(text: '1');
  List<XrpTrustLine> _lines = const [];
  List<XrpOpenOffer> _openOffers = const [];
  XrpAccountInfo? _freshInfo;
  XrpFees? _freshFees;
  XrpIssuedAsset? _selectedAsset;
  XrpTradeDirection _direction = XrpTradeDirection.xrpToIssued;
  XrpBookQuote? _quote;
  String? _quoteError;
  List<String> _quoteWarnings = const [];
  BigInt? _quoteFeeDrops;
  BigInt? _quoteReserveDrops;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _lastHash;
  int _generation = 0;

  XrpAccountInfo get _info => _freshInfo ?? widget.info;
  XrpFees get _fees => _freshFees ?? widget.fees;

  List<XrpIssuedAsset> get _assets => appState.xrpIssuedAssets;

  XrpIssuedAsset? get _effectiveAsset {
    final assets = _assets;
    if (assets.isEmpty) return null;
    final selected = _selectedAsset;
    if (selected != null && assets.any((asset) => asset == selected)) {
      return assets.firstWhere((asset) => asset == selected);
    }
    return assets.first;
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant XrpAssetsDexPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.account.address != widget.account.address ||
        oldWidget.service != widget.service) {
      _lines = const [];
      _openOffers = const [];
      _freshInfo = null;
      _freshFees = null;
      _quote = null;
      _quoteError = null;
      _quoteWarnings = const [];
      _lastHash = null;
      _error = null;
      _amount.clear();
      unawaited(_load());
      return;
    }
    if (!identical(oldWidget.info, widget.info)) _freshInfo = null;
    if (!identical(oldWidget.fees, widget.fees)) _freshFees = null;
  }

  @override
  void dispose() {
    _amount.dispose();
    _slippage.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final linesFuture = widget.service.trustLines(widget.account.address);
      final offersFuture = widget.service.openOffers(widget.account.address);
      final lines = await linesFuture;
      final offers = await offersFuture;
      if (!mounted || generation != _generation) return;
      setState(() {
        _lines = lines;
        _openOffers = offers;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  XrpTrustLine? _lineForAsset(
    XrpIssuedAsset asset, [
    List<XrpTrustLine>? lines,
  ]) {
    for (final line in lines ?? _lines) {
      if (line.matches(asset)) return line;
    }
    return null;
  }

  List<XrpTrustLine> _otherLines() {
    return [
      for (final line in _lines)
        if (line.isActive &&
            !_assets.any(
              (asset) =>
                  asset.issuer == line.issuer &&
                  asset.currency == line.currency,
            ))
          line,
    ];
  }

  List<XrpOpenOffer> _offersForAsset(XrpIssuedAsset asset) {
    return [
      for (final offer in _openOffers)
        if (_amountMatches(offer.takerGets, asset) ||
            _amountMatches(offer.takerPays, asset))
          offer,
    ];
  }

  bool _amountMatches(BaseAmount amount, XrpIssuedAsset asset) {
    if (amount.type != AmountType.issue) return false;
    final issued = amount as IssuedCurrencyAmount;
    return issued.currency == asset.currency && issued.issuer == asset.issuer;
  }

  void _clearQuote() {
    setState(() {
      _quote = null;
      _quoteError = null;
      _quoteWarnings = const [];
      _quoteFeeDrops = null;
      _quoteReserveDrops = null;
    });
  }

  Future<void> _quoteSwap() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _quote = null;
      _quoteError = null;
      _quoteWarnings = const [];
    });
    try {
      await _fetchQuote();
    } catch (error) {
      if (mounted) {
        setState(() {
          _quote = null;
          _quoteError = error.toString().replaceFirst('Exception: ', '');
          _quoteWarnings = const [];
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _fetchQuote() async {
    final asset = _effectiveAsset;
    if (asset == null) {
      throw const XrpAssetException('Add an issued asset first.');
    }
    final text = _amount.text.trim();
    if (text.isEmpty) {
      throw const XrpAssetException('Enter an amount to trade.');
    }
    final BigRational source;
    if (_direction == XrpTradeDirection.xrpToIssued) {
      final drops = XrpWallet.parseXrp(text);
      if (drops <= BigInt.zero) {
        throw const XrpAssetException('Amount must be above zero.');
      }
      if (drops > XrpAmounts.maxDrops) {
        throw const XrpAssetException('Amount exceeds the maximum XRP supply.');
      }
      source = BigRational(drops);
    } else {
      source = XrpAmounts.parsePositive(text);
    }
    final percent = XrpAmounts.parseNonNegative(
      _slippage.text,
      field: 'Slippage tolerance',
    );
    final tolerance = percent / BigRational(BigInt.from(100));
    if (tolerance >= BigRational.one) {
      throw const XrpAssetException('Slippage tolerance must be below 100%.');
    }
    final quoteFuture = widget.service.quoteSwap(
      asset: asset,
      direction: _direction,
      sourceAmount: source,
      slippageTolerance: tolerance,
    );
    final linesFuture = widget.service.trustLines(widget.account.address);
    final infoFuture = widget.service.accountInfo(widget.account.address);
    final feesFuture = widget.service.fees();
    final quote = await quoteFuture;
    final lines = await linesFuture;
    final info = await infoFuture;
    final fees = await feesFuture;
    final line = _lineForAsset(asset, lines);
    final guard = XrpSwapGuard.check(
      quote: quote,
      trustLine: line,
      xrpBalanceDrops: info.balanceDrops,
      ownerCount: info.ownerCount,
      baseReserveDrops: fees.baseReserveDrops,
      ownerReserveDrops: fees.ownerReserveDrops,
      feeDrops: fees.openFeeDrops,
    );
    if (!mounted) return;
    setState(() {
      _lines = lines;
      _freshInfo = info;
      _freshFees = fees;
      _quote = quote;
      _quoteError = guard.failure;
      _quoteWarnings = guard.warnings;
      _quoteFeeDrops = fees.openFeeDrops;
      _quoteReserveDrops = guard.reserveDrops;
    });
  }

  Future<void> _executeSwap() async {
    final quote = _quote;
    if (quote == null || _quoteError != null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final asset = quote.asset;
      final source = quote.direction == XrpTradeDirection.xrpToIssued
          ? quote.sourceAmount.toBigInt().toString()
          : XrpAmounts.formatIssued(quote.sourceAmount);
      final minimum = quote.direction == XrpTradeDirection.xrpToIssued
          ? XrpAmounts.formatIssued(quote.minimumDestination)
          : quote.minimumDestination.toBigInt().toString();
      final prepared = await widget.service.prepareOfferCreate(
        account: widget.account,
        asset: asset,
        direction: quote.direction,
        sourceAmount: source,
        minimumDestination: minimum,
        mayRest: quote.mayRest,
      );
      if (!mounted) return;
      final confirmed = await _confirmAndHold(
        title: 'Review direct DEX swap',
        content: _swapReviewContent(
          quote,
          prepared.transaction,
          prepared.feeDrops,
        ),
        holdTitle: 'Hold to sign the offer',
        holdMessage:
            'This signs exactly the OfferCreate shown. It sells exactly the '
            'source amount and asks for at least the minimum receive. Any '
            'unfilled remainder may rest as an open offer.',
      );
      if (!confirmed || !mounted) return;
      final (hash, result) = await widget.service.signAndSubmit(
        prepared: prepared,
        account: widget.account,
      );
      if (!result.isSuccess) {
        throw StateError(
          'The XRP Ledger refused the offer: ${result.engineResult} '
          '${result.engineResultMessage}',
        );
      }
      setState(() {
        _lastHash = hash;
        _quote = null;
        _quoteError = null;
        _quoteWarnings = const [];
        _amount.clear();
      });
      showInfo(context, 'OfferCreate submitted: $hash');
      unawaited(_waitAndRefresh(hash));
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancelOffer(XrpOpenOffer offer) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final prepared = await widget.service.prepareOfferCancel(
        account: widget.account,
        offerSequence: offer.sequence,
      );
      if (!mounted) return;
      final confirmed = await _confirmAndHold(
        title: 'Cancel open offer #${offer.sequence}',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _kv('Offer sequence', '${offer.sequence}'),
            _kv('You give', XrpAmounts.formatBaseAmount(offer.takerGets)),
            _kv('You receive', XrpAmounts.formatBaseAmount(offer.takerPays)),
            _kv('Network', widget.service.network.name),
            _kv('Network fee', '${XrpWallet.formatXrp(prepared.feeDrops)} XRP'),
            _kv('Sequence', '${prepared.sequence}'),
            _kv('Last valid ledger', '${prepared.lastLedgerSequence}'),
            const SizedBox(height: 8),
            const Text(
              'Canceling releases the funds or trust-line capacity held by '
              'this offer. It cannot be undone.',
              style: TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ],
        ),
        holdTitle: 'Hold to cancel the offer',
        holdMessage:
            'This signs exactly the OfferCancel shown. The offer can no longer '
            'trade after validation.',
      );
      if (!confirmed || !mounted) return;
      final (hash, result) = await widget.service.signAndSubmit(
        prepared: prepared,
        account: widget.account,
      );
      if (!result.isSuccess) {
        throw StateError(
          'The XRP Ledger refused the cancellation: ${result.engineResult} '
          '${result.engineResultMessage}',
        );
      }
      setState(() => _lastHash = hash);
      showInfo(context, 'OfferCancel submitted: $hash');
      unawaited(_waitAndRefresh(hash));
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _waitAndRefresh(String hash) async {
    final generation = ++_generation;
    final result = await widget.service.waitValidated(hash);
    if (!mounted || generation != _generation) return;
    if (result == null) {
      showInfo(
        context,
        'Still waiting for a validated ledger. Check the hash before retrying.',
      );
    } else {
      showInfo(
        context,
        result.meta?.transactionResult == 'tesSUCCESS'
            ? 'XRPL transaction validated.'
            : 'XRPL transaction validated but did not succeed.',
      );
    }
    try {
      final infoFuture = widget.service.accountInfo(widget.account.address);
      final feesFuture = widget.service.fees();
      final linesFuture = widget.service.trustLines(widget.account.address);
      final offersFuture = widget.service.openOffers(widget.account.address);
      final info = await infoFuture;
      final fees = await feesFuture;
      final lines = await linesFuture;
      final offers = await offersFuture;
      if (!mounted || generation != _generation) return;
      setState(() {
        _freshInfo = info;
        _freshFees = fees;
        _lines = lines;
        _openOffers = offers;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() {
          _loading = false;
          _error = error.toString().replaceFirst('Exception: ', '');
        });
      }
    }
    await widget.onRefresh?.call();
  }

  Future<bool> _confirmAndHold({
    required String title,
    required Widget content,
    required String holdTitle,
    required String holdMessage,
  }) async {
    final session = appState.signingSessionGeneration;
    final mnemonic = appState.mnemonic;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 540,
          child: SingleChildScrollView(child: content),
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
    final held = await showHoldToConfirm(
      context,
      title: holdTitle,
      message: holdMessage,
      label: 'Hold to confirm',
    );
    if (!held || !mounted) return false;
    if (!appState.unlocked ||
        appState.coldMode ||
        appState.appLocked ||
        appState.signingSessionGeneration != session ||
        appState.mnemonic != mnemonic) {
      if (mounted) {
        showError(context, 'The wallet session changed before signing.');
      }
      return false;
    }
    return true;
  }

  Future<void> _showAddAssetDialog() async {
    final currency = TextEditingController();
    final issuer = TextEditingController();
    final limit = TextEditingController(text: '1000');
    final label = TextEditingController();
    String? dialogError;
    var dialogBusy = false;
    (XrpIssuedAsset, XrpPreparedTransaction<SubmittableTransaction>)? result;
    try {
      result =
          await showDialog<
            (XrpIssuedAsset, XrpPreparedTransaction<SubmittableTransaction>)
          >(
            context: context,
            builder: (dialogContext) => StatefulBuilder(
              builder: (_, setDialogState) => AlertDialog(
                title: const Text('Add issued asset'),
                content: SizedBox(
                  width: 540,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Enter the issuer yourself. This wallet ships no default '
                          'issuer and never invents liquidity. A TrustSet is '
                          'required before the account can hold the asset.',
                          style: TextStyle(fontSize: 12.5),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: currency,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'Currency (ISO 3-letter or 40-hex)',
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: issuer,
                          decoration: const InputDecoration(
                            labelText: 'Issuer classic address (r…)',
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: limit,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Trust limit',
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: label,
                          decoration: const InputDecoration(
                            labelText: 'Label (optional, local only)',
                          ),
                        ),
                        if (dialogError != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            dialogError!,
                            style: const TextStyle(
                              color: Colors.redAccent,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: dialogBusy
                        ? null
                        : () => Navigator.pop(dialogContext),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: dialogBusy
                        ? null
                        : () async {
                            setDialogState(() {
                              dialogBusy = true;
                              dialogError = null;
                            });
                            try {
                              final asset = XrpIssuedAsset.parse(
                                issuer: issuer.text,
                                currency: currency.text,
                                limit: limit.text,
                                label: label.text,
                              );
                              if (asset.issuer == widget.account.address) {
                                throw const XrpAssetException(
                                  'The issuer must be a different account.',
                                );
                              }
                              if (appState.xrpIssuedAssets.any(
                                (item) => item == asset,
                              )) {
                                throw const XrpAssetException(
                                  'This issuer and currency are already in the list.',
                                );
                              }
                              final existing = _lineForAsset(asset);
                              if (existing != null &&
                                  existing.limitRational > BigRational.zero) {
                                final imported = XrpIssuedAsset.parse(
                                  issuer: asset.issuer,
                                  currency: asset.currency,
                                  limit:
                                      XrpAmounts.tryFormatIssued(
                                        existing.limitRational,
                                      ) ??
                                      existing.limit,
                                  label: asset.label,
                                );
                                await appState.addXrpIssuedAsset(imported);
                                if (dialogContext.mounted) {
                                  Navigator.pop(dialogContext);
                                }
                                if (mounted) {
                                  setState(() => _selectedAsset = imported);
                                  showInfo(
                                    context,
                                    'The trust line already exists; added to the '
                                    'watchlist with its on-ledger limit.',
                                  );
                                }
                                return;
                              }
                              final issuerInfo = await widget.service
                                  .accountInfo(asset.issuer);
                              if (!issuerInfo.exists) {
                                throw const XrpAssetException(
                                  'The issuer account does not exist on the '
                                  'selected XRP Ledger.',
                                );
                              }
                              final prepared = await widget.service
                                  .prepareTrustSet(
                                    account: widget.account,
                                    asset: asset,
                                    limit: asset.limit,
                                  );
                              if (dialogContext.mounted) {
                                Navigator.pop(dialogContext, (asset, prepared));
                              }
                            } catch (error) {
                              if (dialogContext.mounted) {
                                setDialogState(() {
                                  dialogBusy = false;
                                  dialogError = error.toString().replaceFirst(
                                    'Exception: ',
                                    '',
                                  );
                                });
                              }
                            }
                          },
                    child: Text(dialogBusy ? 'Checking…' : 'Review trust line'),
                  ),
                ],
              ),
            ),
          );
    } finally {
      currency.dispose();
      issuer.dispose();
      limit.dispose();
      label.dispose();
    }
    if (result == null || !mounted) return;
    await _submitTrustSet(
      asset: result.$1,
      prepared: result.$2,
      action: 'Create trust line',
      addAsset: result.$1,
    );
  }

  Future<void> _showUpdateAssetDialog(XrpIssuedAsset asset) async {
    final line = _lineForAsset(asset);
    final limit = TextEditingController(
      text: line == null
          ? asset.limit
          : (XrpAmounts.tryFormatIssued(line.limitRational) ?? line.limit),
    );
    final label = TextEditingController(text: asset.label ?? '');
    String? dialogError;
    var dialogBusy = false;
    XrpPreparedTransaction<SubmittableTransaction>? prepared;
    XrpIssuedAsset? updated;
    try {
      final result = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (_, setDialogState) => AlertDialog(
            title: Text(
              line == null ? 'Create trust line' : 'Update trust line',
            ),
            content: SizedBox(
              width: 540,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _kv('Asset', '${asset.displayName} (${asset.currency})'),
                    _kv('Issuer', asset.issuer),
                    if (line != null)
                      _kv(
                        'Current balance',
                        '${line.balance} ${asset.currency}',
                      ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: limit,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Trust limit (0 removes the line)',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: label,
                      decoration: const InputDecoration(
                        labelText: 'Label (optional, local only)',
                      ),
                    ),
                    if (dialogError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        dialogError!,
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: dialogBusy
                    ? null
                    : () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: dialogBusy
                    ? null
                    : () async {
                        setDialogState(() {
                          dialogBusy = true;
                          dialogError = null;
                        });
                        try {
                          final assetNext = XrpIssuedAsset.parse(
                            issuer: asset.issuer,
                            currency: asset.currency,
                            limit: limit.text,
                            label: label.text,
                          );
                          if (BigRational.parseDecimal(assetNext.limit) ==
                              BigRational.zero) {
                            throw const XrpAssetException(
                              'Use Remove trust line to set the limit to zero.',
                            );
                          }
                          if (line != null &&
                              line.balanceRational > BigRational.zero &&
                              BigRational.parseDecimal(assetNext.limit) <
                                  line.balanceRational) {
                            throw const XrpAssetException(
                              'The limit cannot be below the current balance.',
                            );
                          }
                          final currentLimit = line?.limit ?? asset.limit;
                          if (line != null &&
                              BigRational.parseDecimal(assetNext.limit) ==
                                  BigRational.parseDecimal(currentLimit)) {
                            await appState.updateXrpIssuedAsset(assetNext);
                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext, true);
                            }
                            return;
                          }
                          prepared = await widget.service.prepareTrustSet(
                            account: widget.account,
                            asset: asset,
                            limit: assetNext.limit,
                          );
                          updated = assetNext;
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext, true);
                          }
                        } catch (error) {
                          if (dialogContext.mounted) {
                            setDialogState(() {
                              dialogBusy = false;
                              dialogError = error.toString().replaceFirst(
                                'Exception: ',
                                '',
                              );
                            });
                          }
                        }
                      },
                child: Text(dialogBusy ? 'Checking…' : 'Review'),
              ),
            ],
          ),
        ),
      );
      if (result != true || !mounted) return;
      if (prepared == null) {
        showInfo(context, 'Issued asset saved.');
        return;
      }
      final next = updated;
      if (next == null) return;
      await _submitTrustSet(
        asset: asset,
        prepared: prepared!,
        action: 'Update trust line',
        updatedAsset: next,
      );
    } finally {
      limit.dispose();
      label.dispose();
    }
  }

  Future<void> _showRemoveAssetDialog(XrpIssuedAsset asset) async {
    final line = _lineForAsset(asset);
    final offers = _offersForAsset(asset);
    if (offers.isNotEmpty) {
      showError(
        context,
        'Cancel the open offers involving ${asset.currency} first.',
      );
      return;
    }
    if (line == null ||
        (line.limitRational == BigRational.zero &&
            line.balanceRational == BigRational.zero)) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Remove issued asset?'),
          content: Text(
            'No active trust line was found for ${asset.displayName} '
            '(${asset.currency}). Remove it from the local watchlist?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        await appState.removeXrpIssuedAsset(asset.issuer, asset.currency);
        if (mounted) setState(() => _selectedAsset = null);
      }
      return;
    }
    if (line.balanceRational != BigRational.zero) {
      showError(
        context,
        'Redeem or transfer the entire ${asset.currency} balance first. A '
        'trust line with a nonzero balance must not be removed.',
      );
      return;
    }
    try {
      final prepared = await widget.service.prepareTrustSet(
        account: widget.account,
        asset: asset,
        limit: '0',
      );
      if (!mounted) return;
      await _submitTrustSet(
        asset: asset,
        prepared: prepared,
        action: 'Remove trust line',
        removeAsset: true,
      );
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _submitTrustSet({
    required XrpIssuedAsset asset,
    required XrpPreparedTransaction<SubmittableTransaction> prepared,
    required String action,
    XrpIssuedAsset? addAsset,
    XrpIssuedAsset? updatedAsset,
    bool removeAsset = false,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final newLimit = removeAsset
          ? '0'
          : (updatedAsset?.limit ?? addAsset?.limit ?? asset.limit);
      final confirmed = await _confirmAndHold(
        title: action,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _kv('Asset', '${asset.displayName} (${asset.currency})'),
            _kv('Issuer', asset.issuer),
            _kv('New trust limit', removeAsset ? '0 (remove)' : newLimit),
            _kv('Network', widget.service.network.name),
            _kv('Network fee', '${XrpWallet.formatXrp(prepared.feeDrops)} XRP'),
            _kv('Sequence', '${prepared.sequence}'),
            _kv('Last valid ledger', '${prepared.lastLedgerSequence}'),
            const SizedBox(height: 8),
            const Text(
              'Issued assets are obligations of the issuer. The issuer may '
              'freeze the line or claw back tokens if it has enabled those '
              'features. Only trust issuers you know.',
              style: TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ],
        ),
        holdTitle: 'Hold to sign the TrustSet',
        holdMessage:
            'This signs exactly the TrustSet shown. It changes only this '
            'issuer/currency trust line.',
      );
      if (!confirmed || !mounted) return;
      final (hash, result) = await widget.service.signAndSubmit(
        prepared: prepared,
        account: widget.account,
      );
      if (!result.isSuccess) {
        throw StateError(
          'The XRP Ledger refused the trust line: ${result.engineResult} '
          '${result.engineResultMessage}',
        );
      }
      if (removeAsset) {
        await appState.removeXrpIssuedAsset(asset.issuer, asset.currency);
        if (mounted) setState(() => _selectedAsset = null);
      } else if (updatedAsset != null) {
        await appState.updateXrpIssuedAsset(updatedAsset);
      } else if (addAsset != null) {
        if (appState.xrpIssuedAssets.any((item) => item == addAsset)) {
          await appState.updateXrpIssuedAsset(addAsset);
        } else {
          await appState.addXrpIssuedAsset(addAsset);
        }
        if (mounted) setState(() => _selectedAsset = addAsset);
      }
      if (!mounted) return;
      setState(() => _lastHash = hash);
      showInfo(context, '$action submitted: $hash');
      unawaited(_waitAndRefresh(hash));
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importLine(XrpTrustLine line) async {
    try {
      final asset = XrpIssuedAsset.parse(
        issuer: line.issuer,
        currency: line.currency,
        limit: line.limit,
      );
      await appState.addXrpIssuedAsset(asset);
      if (mounted) {
        setState(() => _selectedAsset = asset);
        showInfo(context, '${asset.currency} added to the local watchlist.');
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final assets = _assets;
    final selected = _effectiveAsset;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _assetsCard(assets),
        const SizedBox(height: 14),
        _dexCard(selected),
        const SizedBox(height: 14),
        _openOffersCard(),
      ],
    );
  }

  Widget _assetsCard(List<XrpIssuedAsset> assets) {
    final otherLines = _otherLines();
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Issued assets & trust lines',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                tooltip: 'Refresh trust lines and offers',
                onPressed: _busy || _loading ? null : () => unawaited(_load()),
                icon: const Icon(Icons.refresh, size: 18),
              ),
              TextButton.icon(
                onPressed: _busy || _loading ? null : _showAddAssetDialog,
                icon: const Icon(Icons.add, size: 17),
                label: const Text('Add asset'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'No default issuer is built in. You enter the classic issuer '
            'address; the wallet checks that it exists before a TrustSet. '
            'Trust lines and balances are read with account_lines.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
          if (_loading) ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ],
          if (assets.isEmpty && otherLines.isEmpty && !_loading) ...[
            const SizedBox(height: 10),
            const Text(
              'No issued assets yet. Add an issuer and currency to create a '
              'trust line.',
              style: TextStyle(fontSize: 12.5),
            ),
          ],
          for (final asset in assets) _assetTile(asset),
          if (otherLines.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              'Other trust lines on this account',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            for (final line in otherLines) _otherLineTile(line),
          ],
          if (_lastHash != null) ...[
            const SizedBox(height: 8),
            SelectableText(
              'Last hash: $_lastHash',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }

  Widget _assetTile(XrpIssuedAsset asset) {
    final line = _lineForAsset(asset);
    final status = line == null
        ? 'No trust line yet'
        : line.limitRational == BigRational.zero &&
              line.balanceRational == BigRational.zero
        ? 'Trust line removed (limit 0)'
        : line.limitRational == BigRational.zero
        ? 'Limit is 0 but a balance remains'
        : line.isFrozen
        ? 'Frozen by issuer'
        : line.isUnauthorized
        ? 'Not authorized by issuer'
        : 'Trust line active';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        radius: 18,
        child: Text(
          asset.currency.length <= 3 ? asset.currency : 'HEX',
          style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold),
        ),
      ),
      title: Text(
        '${asset.displayName} · ${asset.currency}',
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            asset.issuer,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 10.5),
          ),
          Text(
            line == null
                ? 'Stored limit: ${asset.limit} · $status'
                : 'Balance: ${line.balance} · Limit: ${line.limit} · $status',
            style: TextStyle(
              fontSize: 11.5,
              color: line != null && (line.isFrozen || line.isUnauthorized)
                  ? Colors.redAccent
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      trailing: PopupMenuButton<String>(
        enabled: !_busy && !_loading,
        onSelected: (value) {
          switch (value) {
            case 'update':
              unawaited(_showUpdateAssetDialog(asset));
            case 'remove':
              unawaited(_showRemoveAssetDialog(asset));
            case 'trade':
              setState(() {
                _selectedAsset = asset;
                _quote = null;
                _quoteError = null;
              });
            case 'copy':
              unawaited(copyText(context, asset.issuer, 'Issuer address'));
          }
        },
        itemBuilder: (context) => [
          const PopupMenuItem(value: 'trade', child: Text('Use for DEX')),
          const PopupMenuItem(value: 'update', child: Text('Update limit')),
          const PopupMenuItem(
            value: 'remove',
            child: Text('Remove trust line'),
          ),
          const PopupMenuItem(value: 'copy', child: Text('Copy issuer')),
        ],
      ),
    );
  }

  Widget _otherLineTile(XrpTrustLine line) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(
      '${line.currency} · ${line.issuer}',
      style: const TextStyle(fontSize: 12.5),
    ),
    subtitle: Text(
      'Balance: ${line.balance} · Limit: ${line.limit}',
      style: const TextStyle(fontSize: 11),
    ),
    trailing: TextButton(
      onPressed: _busy ? null : () => _importLine(line),
      child: const Text('Import'),
    ),
  );

  Widget _dexCard(XrpIssuedAsset? selected) {
    final assets = _assets;
    final code = selected?.currency ?? 'asset';
    final shortCode = code.length > 10 ? '${code.substring(0, 8)}…' : code;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Direct DEX (order book only)',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            'Quotes come only from book_offers for this issuer and currency. '
            'No pathfinding, AMM or synthetic liquidity is used. The offer '
            'sells exactly the source amount; any unfilled remainder may rest '
            'on the book.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
          if (assets.isEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              'Add an issued asset and trust line before trading.',
              style: TextStyle(fontSize: 12.5),
            ),
          ] else ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<XrpIssuedAsset>(
              key: ValueKey('xrp-dex-asset-${selected?.key ?? 'none'}'),
              initialValue: selected,
              decoration: const InputDecoration(labelText: 'Issued asset'),
              items: [
                for (final asset in assets)
                  DropdownMenuItem(
                    value: asset,
                    child: Text(
                      '${asset.displayName} (${asset.currency})',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _busy
                  ? null
                  : (value) {
                      setState(() => _selectedAsset = value);
                      _clearQuote();
                    },
            ),
            const SizedBox(height: 8),
            SegmentedButton<XrpTradeDirection>(
              segments: [
                ButtonSegment(
                  value: XrpTradeDirection.xrpToIssued,
                  label: Text('XRP → $shortCode'),
                ),
                ButtonSegment(
                  value: XrpTradeDirection.issuedToXrp,
                  label: Text('$shortCode → XRP'),
                ),
              ],
              selected: {_direction},
              onSelectionChanged: _busy
                  ? null
                  : (value) {
                      setState(() => _direction = value.first);
                      _clearQuote();
                    },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: _direction == XrpTradeDirection.xrpToIssued
                    ? 'Amount to sell in XRP'
                    : 'Amount to sell in ${selected?.currency ?? 'asset'}',
              ),
              onChanged: (_) => _clearQuote(),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                TextButton(
                  onPressed: _busy ? null : _setMax,
                  child: const Text('Max'),
                ),
                const Spacer(),
                Text(
                  _balanceLabel(selected),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            TextField(
              controller: _slippage,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Max slippage % (minimum receive)',
              ),
              onChanged: (_) => _clearQuote(),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                FilledButton.icon(
                  onPressed: _busy ? null : _quoteSwap,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.analytics_outlined, size: 17),
                  label: const Text('Get direct quote'),
                ),
                const SizedBox(width: 8),
                if (_quoteError != null)
                  const Icon(Icons.warning_amber, color: Colors.redAccent),
              ],
            ),
            if (_quote != null) ...[
              const SizedBox(height: 12),
              _quoteDetails(_quote!),
              if (_quoteError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _quoteError!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ],
              if (_quoteWarnings.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final warning in _quoteWarnings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '• $warning',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _busy || _quoteError != null ? null : _executeSwap,
                icon: const Icon(Icons.swap_horiz, size: 17),
                label: const Text('Review & swap'),
              ),
            ],
          ],
        ],
      ),
    );
  }

  void _setMax() {
    final asset = _effectiveAsset;
    if (asset == null) return;
    if (_direction == XrpTradeDirection.xrpToIssued) {
      final info = _info;
      final fees = _fees;
      final reserve =
          fees.baseReserveDrops +
          fees.ownerReserveDrops * BigInt.from(info.ownerCount);
      final available = info.balanceDrops - reserve - fees.openFeeDrops;
      _amount.text = available > BigInt.zero
          ? XrpWallet.formatXrp(available)
          : '0';
    } else {
      final line = _lineForAsset(asset);
      _amount.text = line == null
          ? '0'
          : (XrpAmounts.tryFormatIssued(line.balanceRational) ?? line.balance);
    }
    _clearQuote();
  }

  String _balanceLabel(XrpIssuedAsset? asset) {
    if (_direction == XrpTradeDirection.xrpToIssued || asset == null) {
      return 'Balance: ${XrpWallet.formatXrp(_info.balanceDrops)} XRP';
    }
    final line = _lineForAsset(asset);
    return line == null
        ? 'No trust line'
        : 'Trust-line balance: ${line.balance} ${asset.currency}';
  }

  Widget _quoteDetails(XrpBookQuote quote) {
    final sourceFilled = quote.sourceFilled;
    final fee = _quoteFeeDrops == null
        ? '—'
        : '${XrpWallet.formatXrp(_quoteFeeDrops!)} XRP';
    final reserve = _quoteReserveDrops == null
        ? '—'
        : '${XrpAmounts.formatDrops(_quoteReserveDrops!)} XRP';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _kv('You sell exactly', _formatSource(quote, quote.sourceAmount)),
          _kv(
            'Book fills now',
            '${_formatSource(quote, sourceFilled)} of '
                '${_formatSource(quote, quote.sourceAmount)}',
          ),
          _kv(
            'Quoted receive now',
            _formatDestination(quote, quote.destinationQuoted),
          ),
          _kv(
            'Minimum total if fully filled',
            _formatDestination(quote, quote.minimumDestination),
          ),
          _kv('Minimum average rate', _rateLabel(quote, quote.minimumRate)),
          _kv('Best rate', _rateLabel(quote, quote.bestRate)),
          _kv('Effective rate', _rateLabel(quote, quote.effectiveRate)),
          _kv(
            'Price impact vs best',
            quote.priceImpact == BigRational.zero
                ? '0%'
                : XrpAmounts.displayPercent(quote.priceImpact),
          ),
          _kv(
            'Available source liquidity',
            _formatSource(quote, quote.sourceAvailable),
          ),
          _kv('Funded offers in book', '${quote.offersUsed}'),
          _kv('Network fee (estimate)', fee),
          _kv('Network', widget.service.network.name),
          _kv('Account reserve', reserve),
          if (quote.mayRest)
            _kv(
              'Offer owner reserve',
              '${XrpAmounts.formatDrops(_fees.ownerReserveDrops)} XRP if the '
                  'remainder rests',
            ),
          if (quote.ledgerIndex != null)
            _kv('Book ledger', '${quote.ledgerIndex}'),
          const SizedBox(height: 6),
          Text(
            quote.fullyFillable
                ? 'The current book covers the full amount. If it changes '
                      'before validation, a partial fill is possible and any '
                      'remainder may rest as an open offer.'
                : 'The current book is thinner than the requested amount. '
                      'The unfilled remainder will rest as an open offer at the '
                      'remaining minimum total; it can be canceled from Open offers.',
            style: TextStyle(
              fontSize: 11.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _swapReviewContent(
    XrpBookQuote quote,
    OfferCreate transaction,
    BigInt feeDrops,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _kv(
          'You sell exactly',
          XrpAmounts.formatBaseAmount(transaction.takerGets),
        ),
        _kv(
          'Minimum receive',
          XrpAmounts.formatBaseAmount(transaction.takerPays),
        ),
        _kv('Minimum average rate', _rateLabel(quote, quote.minimumRate)),
        _kv(
          'Quoted receive now',
          _formatDestination(quote, quote.destinationQuoted),
        ),
        _kv('Best rate', _rateLabel(quote, quote.bestRate)),
        _kv('Effective rate', _rateLabel(quote, quote.effectiveRate)),
        _kv(
          'Price impact vs best',
          quote.priceImpact == BigRational.zero
              ? '0%'
              : XrpAmounts.displayPercent(quote.priceImpact),
        ),
        _kv('Current book can fill', _formatSource(quote, quote.sourceFilled)),
        _kv('Network', widget.service.network.name),
        _kv('Network fee', '${XrpWallet.formatXrp(feeDrops)} XRP'),
        if (quote.mayRest)
          _kv(
            'Extra owner reserve',
            '${XrpAmounts.formatDrops(_fees.ownerReserveDrops)} XRP because the '
                'remainder may rest',
          ),
        const SizedBox(height: 8),
        const Text(
          'Partial fills are allowed. If the book cannot fill the whole amount, '
          'the unfilled remainder rests on the direct book with the remaining '
          'minimum total and can be canceled later. A resting remainder also '
          'needs one extra owner reserve. Issued assets remain obligations of '
          'the issuer and may be frozen.',
          style: TextStyle(color: Colors.redAccent, fontSize: 12),
        ),
      ],
    );
  }

  Widget _openOffersCard() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Open offers',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
              if (_loading)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                IconButton(
                  tooltip: 'Refresh open offers',
                  onPressed: _busy || _loading
                      ? null
                      : () => unawaited(_load()),
                  icon: const Icon(Icons.refresh, size: 18),
                ),
            ],
          ),
          if (_openOffers.isEmpty)
            Text(
              'No open direct-DEX offers for this account.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            )
          else
            for (final offer in _openOffers) _openOfferTile(offer),
        ],
      ),
    );
  }

  Widget _openOfferTile(XrpOpenOffer offer) {
    final expiration = offer.expiration == null
        ? 'no expiration'
        : 'expires ${_formatRippleTime(offer.expiration!)}';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(
        'Offer #${offer.sequence}',
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      ),
      subtitle: Text(
        'Give ${XrpAmounts.formatBaseAmount(offer.takerGets)} · receive '
        '${XrpAmounts.formatBaseAmount(offer.takerPays)} · $expiration'
        '${offer.flags & 0x00080000 != 0 ? ' · sells exact amount' : ''}',
        style: const TextStyle(fontSize: 11),
      ),
      trailing: TextButton(
        onPressed: _busy || _loading ? null : () => _cancelOffer(offer),
        child: const Text('Cancel'),
      ),
    );
  }

  String _formatSource(XrpBookQuote quote, BigRational value) {
    if (quote.direction == XrpTradeDirection.xrpToIssued) {
      return '${XrpAmounts.formatDrops(value.toBigInt())} XRP';
    }
    return '${XrpAmounts.displayIssued(value)} ${quote.asset.currency}';
  }

  String _formatDestination(XrpBookQuote quote, BigRational value) {
    if (quote.direction == XrpTradeDirection.xrpToIssued) {
      return '${XrpAmounts.displayIssued(value)} ${quote.asset.currency}';
    }
    return '${XrpAmounts.formatDrops(value.toBigInt())} XRP';
  }

  String _rateLabel(XrpBookQuote quote, BigRational rate) {
    if (quote.direction == XrpTradeDirection.xrpToIssued) {
      return '1 XRP = ${XrpAmounts.displayRate(rate)} ${quote.asset.currency}';
    }
    return '1 ${quote.asset.currency} = '
        '${XrpAmounts.displayRate(rate)} XRP';
  }

  String _formatRippleTime(int seconds) {
    final date = DateTime.utc(2000, 1, 1).add(Duration(seconds: seconds));
    return date.toLocal().toIso8601String();
  }

  Widget _kv(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 160,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: SelectableText(value, style: const TextStyle(fontSize: 12)),
        ),
      ],
    ),
  );
}
