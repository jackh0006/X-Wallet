import 'dart:async';

import 'package:blockchain_utils/blockchain_utils.dart'
    show BigRational, BytesUtils;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../price_service.dart';
import '../tron/tron_service.dart';
import '../tron/tron_swap.dart';
import '../tron/tron_token.dart';
import '../tron/tron_wallet.dart';
import '../wallet_core.dart';
import '../widgets/hold_to_confirm.dart';
import 'common.dart';

/// Which part of the native Tron wallet a tab should show. The standalone page
/// shows all sections; the Shell embeds one section per tab.
enum TronSection { all, overview, wallet, send, activity, swap }

class TronPage extends StatefulWidget {
  const TronPage({
    super.key,
    this.initialNetwork = TronNetwork.mainnet,
    this.embedded = false,
    this.section = TronSection.all,
    this.footer = const [],
  });

  final TronNetwork initialNetwork;
  final bool embedded;
  final TronSection section;
  final List<Widget> footer;

  @override
  State<TronPage> createState() => _TronPageState();
}

class _TronPageState extends State<TronPage> {
  /// Conservative maximum network fee reserved in the balance check. A TRX
  /// transfer costs 0 when daily free bandwidth is available, otherwise up to
  /// about 0.27 TRX of bandwidth burn; creating a new recipient account adds
  /// 0.1 TRX. One TRX covers all of those cases without pretending the fee is
  /// known before the transaction is built.
  static final BigInt _feeReserveSun = BigInt.from(1000000);

  late TronNetwork _network;
  final _destination = TextEditingController();
  final _amount = TextEditingController();
  final _swapAmount = TextEditingController();
  final _swapSlippage = TextEditingController(text: '0.5');
  final _sendKey = GlobalKey();
  String _swapFromKey = 'TRX';
  String _swapToKey = defaultTronTokens.first.contract;
  TronSwapQuote? _swapQuote;
  BigInt? _swapAllowance;
  bool _swapBusy = false;
  String? _swapError;
  TronService? _service;
  TronAccount? _account;
  TronAccountInfo? _info;
  List<TronHistoryRow> _history = const [];
  List<TronTokenBalance> _tokenBalances = const [];
  bool _loading = false;
  bool _sending = false;
  String? _error;
  String? _lastTxId;
  bool _lastConfirmed = false;
  int _session = 0;
  int _accountGeneration = 0;

  TronNetworkSpec get _spec =>
      appState.effectiveTronNetwork(TronNetworks.spec(_network));

  List<TronToken> get _activeTokens => appState.tronTokensFor(_spec);

  bool get _showOverview =>
      widget.section == TronSection.all ||
      widget.section == TronSection.overview ||
      widget.section == TronSection.wallet;
  bool get _showSend =>
      widget.section == TronSection.all || widget.section == TronSection.send;
  bool get _showActivity =>
      widget.section == TronSection.all ||
      widget.section == TronSection.activity ||
      widget.section == TronSection.wallet;

  @override
  void initState() {
    super.initState();
    _network = widget.initialNetwork;
    _service = TronService(
      network: _spec,
      killSwitch: () => appState.networkKillSwitch,
    );
    appState.addListener(_onAppStateChanged);
    _derive();
  }

  @override
  void dispose() {
    appState.removeListener(_onAppStateChanged);
    _service?.dispose();
    _destination.dispose();
    _amount.dispose();
    _swapAmount.dispose();
    _swapSlippage.dispose();
    super.dispose();
  }

  void _onAppStateChanged() {
    if (!mounted) return;
    if (!appState.unlocked || appState.signingSessionGeneration != _session) {
      _accountGeneration++;
      setState(() {
        _account = null;
        _info = null;
        _history = const [];
        _tokenBalances = const [];
        _swapQuote = null;
        _swapAllowance = null;
        _swapBusy = false;
        _swapError = null;
        _loading = false;
        _error = 'The wallet session changed. Re-derive this Tron account.';
      });
      return;
    }
    final quote = _swapQuote;
    if (quote != null &&
        (_swapAssetForKey(quote.input.isTrx ? 'TRX' : quote.input.contract!) ==
                null ||
            _swapAssetForKey(
                  quote.output.isTrx ? 'TRX' : quote.output.contract!,
                ) ==
                null)) {
      _swapQuote = null;
      _swapAllowance = null;
      _swapError = null;
    }
    setState(() {});
  }

  void _derive() {
    final phrase = appState.mnemonic;
    final imported = appState.privateKey;
    if ((phrase == null || phrase.isEmpty) && imported == null) {
      setState(() {
        _account = null;
        _error =
            'Unlock a wallet with a recovery phrase or a secp256k1 private '
            'key to use Tron.';
      });
      return;
    }
    try {
      final account = (phrase != null && phrase.isNotEmpty)
          ? TronWallet.derive(phrase: phrase, network: _spec)
          : TronWallet.fromPrivateKeyHex(
              privateKeyHex: WalletCore.privateKeyHex(imported!),
              network: _spec,
            );
      _session = appState.signingSessionGeneration;
      _accountGeneration++;
      setState(() {
        _account = account;
        _info = null;
        _history = const [];
        _tokenBalances = const [];
        _swapQuote = null;
        _swapAllowance = null;
        _swapBusy = false;
        _swapError = null;
        _error = null;
        _lastTxId = null;
        _lastConfirmed = false;
      });
      unawaited(_refresh());
    } catch (error) {
      setState(() => _error = '$error');
    }
  }

  Future<void> _refresh() async {
    final account = _account;
    final service = _service;
    if (account == null || service == null || _loading) return;
    if (appState.showUsd) unawaited(PriceService.instance.refresh());
    final generation = _accountGeneration;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        service.accountInfo(account.address),
        service.history(account.address),
        service.tokenBalances(account.address, _activeTokens),
      ]);
      if (!mounted || generation != _accountGeneration) return;
      setState(() {
        _info = results[0] as TronAccountInfo;
        _history = results[1] as List<TronHistoryRow>;
        _tokenBalances = results[2] as List<TronTokenBalance>;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _accountGeneration) return;
      setState(() {
        _loading = false;
        _tokenBalances = const [];
        _error = '$error';
      });
    }
  }

  Future<void> _send() async {
    final account = _account;
    final service = _service;
    if (account == null || service == null || _sending || _swapBusy) return;
    if (appState.coldMode) {
      showError(
        context,
        'Cold-signer mode blocks network requests and sending. Nothing was '
        'signed.',
      );
      return;
    }
    BigInt amount;
    try {
      amount = TronWallet.parseTrx(_amount.text);
    } catch (error) {
      showError(context, error);
      return;
    }
    if (amount <= BigInt.zero) {
      showError(context, 'Enter an amount above zero.');
      return;
    }
    final destination = _destination.text.trim();
    if (!TronWallet.isValidAddress(destination)) {
      showError(context, 'Enter a valid Tron address.');
      return;
    }
    final info = _info;
    if (info == null) {
      showError(context, 'Refresh the Tron account first.');
      return;
    }
    if (amount + _feeReserveSun > info.balanceSun) {
      showError(
        context,
        'Amount plus the network-fee reserve of '
        '${TronWallet.formatTrx(_feeReserveSun)} TRX exceeds the balance.',
      );
      return;
    }
    final reviewSession = appState.signingSessionGeneration;
    final reviewMnemonic = appState.mnemonic;
    TronAccountInfo recipientInfo;
    try {
      recipientInfo = await service.accountInfo(destination);
    } catch (error) {
      if (mounted) showError(context, error);
      return;
    }
    if (!mounted) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Review Tron transfer'),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_spec.name} · ${_spec.isTestnet ? 'TESTNET' : 'MAINNET'}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text('From: ${account.address}'),
              Text('To: $destination'),
              Text('Amount: ${TronWallet.formatTrx(amount)} TRX'),
              const Text(
                'Network fee: 0 when daily free bandwidth is available; '
                'otherwise a small TRX burn. Up to 1 TRX is reserved in the '
                'balance check.',
              ),
              if (!recipientInfo.exists)
                const Text(
                  'Recipient is not activated yet. The network charges an '
                  'account-creation fee (about 0.1 TRX) in addition to '
                  'bandwidth.',
                  style: TextStyle(color: Colors.orangeAccent, fontSize: 12),
                ),
              const SizedBox(height: 8),
              const Text(
                'The transaction is signed locally, valid for about 60 '
                'seconds, and broadcast as a protobuf TransferContract. A '
                'broadcast accepted by the node is not final confirmation.',
                style: TextStyle(fontSize: 12),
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
            child: const Text('Review'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final held = await showHoldToConfirm(
      context,
      title: 'Sign and broadcast?',
      message:
          'This signs the exact Tron transfer shown. Releasing early cancels; '
          'nothing is signed or sent.',
    );
    if (!held || !mounted) return;
    if (!appState.unlocked ||
        appState.coldMode ||
        appState.appLocked ||
        appState.signingSessionGeneration != reviewSession ||
        appState.mnemonic != reviewMnemonic) {
      showError(context, 'The wallet session changed. Nothing was sent.');
      return;
    }
    setState(() => _sending = true);
    try {
      final block = await service.nowBlock();
      final timestamp = block.timestamp > 0
          ? block.timestamp
          : DateTime.now().millisecondsSinceEpoch;
      final plan = TronWallet.buildTransfer(
        from: account,
        to: destination,
        amountSun: amount,
        refBlockBytesHex: block.refBlockBytesHex,
        refBlockHashHex: block.refBlockHashHex,
        expiration: timestamp + 60000,
        timestamp: timestamp,
      );
      // Record the signed id before the broadcast call: if the response is
      // lost after the node accepted the payload, the user still has the exact
      // txid to look up instead of blindly retrying.
      setState(() {
        _lastTxId = plan.txId;
        _lastConfirmed = false;
      });
      final result = await service.broadcastTransaction(plan);
      if (!mounted) return;
      setState(() => _lastTxId = result.txId);
      showInfo(context, 'Broadcast accepted. TxID: ${result.txId}');
      _amount.clear();
      _destination.clear();
      final confirmation = await service.waitConfirmed(result.txId);
      if (!mounted) return;
      if (confirmation == null) {
        showError(
          context,
          'Not solidified within 90 seconds. Check the TxID before retrying.',
        );
      } else {
        setState(() => _lastConfirmed = confirmation.success);
        if (confirmation.success) {
          final fee = confirmation.feeSun > BigInt.zero
              ? ' · fee ${TronWallet.formatTrx(confirmation.feeSun)} TRX'
              : '';
          showInfo(
            context,
            'Transaction solidified in block '
            '${confirmation.blockNumber}$fee.',
          );
        } else {
          showError(
            context,
            'Transaction included in block ${confirmation.blockNumber} but '
            'failed${confirmation.result.isEmpty ? '.' : ': ${confirmation.result}'}',
          );
        }
      }
      await _refresh();
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final account = _account;
    final content = SafeArea(
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          children: [
            if (_showOverview) _heroCard(account),
            if (_showOverview && account != null) ...[
              const SizedBox(height: 14),
              _tokensCard(),
              const SizedBox(height: 14),
              _swapCard(account),
            ],
            if (widget.section == TronSection.swap && account != null)
              _swapCard(account),
            if (widget.section == TronSection.swap && account == null)
              const InfoCard(child: Text('Unlock a wallet to use swaps.')),
            if (_showOverview) ...widget.footer,
            if (_showOverview) const SizedBox(height: 14),
            if (_error != null) ...[
              InfoCard(
                child: Text(_error!, style: TextStyle(color: scheme.error)),
              ),
              const SizedBox(height: 14),
            ],
            if (_showSend) _sendCard(account),
            if (_showSend && _showActivity) const SizedBox(height: 14),
            if (_showActivity) _historyCard(),
            if (_showOverview && account != null) ...[
              const SizedBox(height: 14),
              _privateKeyCard(account),
            ],
            if (_showOverview) ...[
              const SizedBox(height: 14),
              _specificsCard(),
            ],
          ],
        ),
      ),
    );
    if (!widget.embedded) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Tron'),
          actions: [
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loading ? null : _refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: content,
      );
    }
    return content;
  }

  Widget _heroCard(TronAccount? account) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE50915), Color(0xFF7A0309)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Image.asset(
                'assets/tokens/trx.png',
                width: 40,
                height: 40,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.bolt, color: Colors.white, size: 34),
              ),
              const SizedBox(width: 10),
              const Text(
                'Tron',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Text(
                _spec.isTestnet ? 'TESTNET' : 'MAINNET',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.8),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _loading && _info == null
                  ? 'Loading…'
                  : _info == null
                  ? '—'
                  : '${TronWallet.formatTrx(_info!.balanceSun)} TRX',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 34,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
              ),
            ),
          ),
          const SizedBox(height: 4),
          NativeUsdText(
            raw: _info?.balanceSun,
            decimals: 6,
            symbol: _spec.nativeSymbol,
            testnet: _spec.isTestnet,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 13,
            ),
          ),
          if (_info != null && !_info!.exists) ...[
            const SizedBox(height: 4),
            Text(
              'Account not activated yet. It becomes active when it receives '
              'TRX.',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.7),
                fontSize: 11.5,
              ),
            ),
          ],
          if (account != null) ...[
            const SizedBox(height: 8),
            SelectableText(
              account.address,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.85),
                fontFamily: 'monospace',
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => showQrDialog(context, account.address),
                    icon: const Icon(Icons.qr_code_2, size: 17),
                    label: const Text('Receive'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      if (widget.embedded && !_showSend) {
                        appState.focusTab(2);
                        return;
                      }
                      final target = _sendKey.currentContext;
                      if (target != null) {
                        Scrollable.ensureVisible(
                          target,
                          duration: const Duration(milliseconds: 250),
                        );
                      }
                    },
                    icon: const Icon(Icons.send, size: 17),
                    label: const Text('Send'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _tokensCard() {
    final tokens = _activeTokens;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'TRC20 tokens',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            'Balances are read directly from each token contract. A token is '
            'only listed after its name, symbol and decimals were verified '
            'on-chain. USDT is built in on mainnet; add other TRC20 contracts '
            'in Settings.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11.5,
            ),
          ),
          const SizedBox(height: 6),
          if (_tokenBalances.isEmpty)
            Text(
              tokens.isEmpty
                  ? 'No TRC20 tokens are enabled for this network. Add a '
                        'contract in Settings.'
                  : 'No TRC20 balances loaded yet.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            )
          else
            for (final row in _tokenBalances)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: ClipOval(
                  child: row.token.logoAsset == null
                      ? const Icon(Icons.paid, size: 26)
                      : Image.asset(
                          row.token.logoAsset!,
                          width: 30,
                          height: 30,
                          errorBuilder: (_, _, _) =>
                              const Icon(Icons.paid, size: 26),
                        ),
                ),
                title: Text(
                  '${WalletCore.formatUnits(row.amount, row.token.decimals)} '
                  '${row.token.symbol}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'TRC20 · ${shortAddress(row.token.contract)}',
                      style: const TextStyle(fontSize: 11),
                    ),
                    if (appState.showUsd && !_spec.isTestnet)
                      if (knownTronPriceSymbol(row.token) case final symbol?)
                        NativeUsdText(
                          raw: row.amount,
                          decimals: row.token.decimals,
                          symbol: symbol,
                        )
                      else
                        const Text(
                          'USD price unavailable',
                          style: TextStyle(fontSize: 11),
                        ),
                  ],
                ),
                trailing: TextButton(
                  onPressed: row.amount > BigInt.zero && !_sending && !_swapBusy
                      ? () => _sendToken(row)
                      : null,
                  child: const Text('Send'),
                ),
              ),
        ],
      ),
    );
  }

  Widget _swapCard(TronAccount account) {
    if (_spec.isTestnet) {
      return InfoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Swap on SunSwap',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'SunSwap V2 swaps are verified on Tron mainnet only. This wallet '
              'does not invent a testnet rate.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ],
        ),
      );
    }
    final assets = _swapAssets;
    if (assets.length < 2) {
      return InfoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Swap on SunSwap',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'Add a TRC20 token in Settings to form a swap pair with TRX.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ],
        ),
      );
    }
    final from = _swapFrom;
    final to = _swapTo;
    final quote = _swapQuote;
    final balance = _swapBalance(from);
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Swap on SunSwap',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            'Quotes come from the verified SunSwap V2 router getAmountsOut. '
            'The router factory and WTRX are checked on-chain before the first '
            'quote. TRC20 sells may need two transactions: an exact approval '
            'and the swap.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11.5,
            ),
          ),
          const SizedBox(height: 10),
          SwapAssetPicker(
            key: ValueKey('trx-swap-from-${_swapKey(from)}'),
            initialValue: _swapKey(from),
            decoration: const InputDecoration(
              labelText: 'Pay',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final asset in assets)
                DropdownMenuItem(
                  value: _swapKey(asset),
                  child: Text('${asset.symbol} · ${asset.name}'),
                ),
            ],
            onChanged: _swapBusy || _sending
                ? null
                : (value) {
                    if (value == null) return;
                    setState(() {
                      _swapFromKey = value;
                      _swapQuote = null;
                      _swapAllowance = null;
                      _swapError = null;
                    });
                  },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _swapAmount,
            enabled: !_swapBusy && !_sending,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Amount (${from.symbol})',
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => _clearSwapQuote(),
          ),
          const SizedBox(height: 8),
          const SizedBox(height: 4),
          Center(
            child: IconButton.filledTonal(
              tooltip: 'Flip swap direction',
              onPressed: _swapBusy || _sending
                  ? null
                  : () {
                      final oldFrom = _swapKey(_swapFrom);
                      final oldTo = _swapKey(_swapTo);
                      setState(() {
                        _swapFromKey = oldTo;
                        _swapToKey = oldFrom;
                        _swapQuote = null;
                        _swapAllowance = null;
                        _swapError = null;
                      });
                    },
              icon: const Icon(Icons.swap_vert, size: 20),
            ),
          ),
          SwapAssetPicker(
            key: ValueKey('trx-swap-to-${_swapKey(to)}'),
            initialValue: _swapKey(to),
            decoration: const InputDecoration(
              labelText: 'Receive',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final asset in assets)
                DropdownMenuItem(
                  value: _swapKey(asset),
                  child: Text('${asset.symbol} · ${asset.name}'),
                ),
            ],
            onChanged: _swapBusy || _sending
                ? null
                : (value) {
                    if (value == null) return;
                    setState(() {
                      _swapToKey = value;
                      _swapQuote = null;
                      _swapAllowance = null;
                      _swapError = null;
                    });
                  },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _swapSlippage,
            enabled: !_swapBusy && !_sending,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Slippage % (minimum received)',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => _clearSwapQuote(),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Balance: '
                  '${WalletCore.formatUnits(balance, from.decimals)} '
                  '${from.symbol}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              TextButton(
                onPressed: _swapBusy || _sending
                    ? null
                    : () {
                        var maxAmount = balance;
                        if (from.isTrx) {
                          maxAmount = maxAmount > _feeReserveSun
                              ? maxAmount - _feeReserveSun
                              : BigInt.zero;
                        }
                        _swapAmount.text = WalletCore.formatUnits(
                          maxAmount,
                          from.decimals,
                        );
                        _clearSwapQuote();
                      },
                child: const Text('Max'),
              ),
            ],
          ),
          if (_swapError != null) ...[
            const SizedBox(height: 4),
            Text(
              _swapError!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              FilledButton.icon(
                onPressed: _swapBusy || _sending ? null : _getSwapQuote,
                icon: _swapBusy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.route, size: 17),
                label: const Text('Get quote'),
              ),
              const SizedBox(width: 8),
              if (quote != null)
                FilledButton.icon(
                  onPressed: _swapBusy || _sending ? null : _executeSwap,
                  icon: const Icon(Icons.swap_horiz, size: 17),
                  label: const Text('Review & swap'),
                ),
            ],
          ),
          if (quote != null) ...[
            const SizedBox(height: 10),
            _swapQuoteDetails(quote),
          ],
          const SizedBox(height: 8),
          Text(
            'Fee limits are caps, not charges: approval up to 100 TRX and the '
            'swap up to 300 TRX. The actual energy fee is read from the '
            'solidified receipt. A broadcast accepted by the node is not final.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget _swapQuoteDetails(TronSwapQuote quote) {
    final impact = quote.priceImpact;
    final impactPercent = impact == null ? null : impact.toDouble() * 100;
    final impactColor = impactPercent == null
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : impactPercent >= 5
        ? Colors.redAccent
        : impactPercent >= 1
        ? Colors.orange
        : Theme.of(context).colorScheme.onSurfaceVariant;
    final humanRate = BigRational(
      quote.amountOut * BigInt.from(10).pow(quote.input.decimals),
      denominator: quote.amountIn * BigInt.from(10).pow(quote.output.decimals),
    );
    final allowance = _swapAllowance;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _swapKv('You pay', _formatSwapAmount(quote.amountIn, quote.input)),
          _swapKv(
            'Quoted receive',
            _formatSwapAmount(quote.amountOut, quote.output),
          ),
          _swapKv(
            'Minimum received',
            _formatSwapAmount(quote.amountOutMin, quote.output),
          ),
          _swapKv(
            'Rate',
            '1 ${quote.input.symbol} = ${humanRate.toDecimal(digits: 8)} '
                '${quote.output.symbol}',
          ),
          _swapKv(
            'Price impact (excl. 0.30% fee)',
            impactPercent == null
                ? 'Not available for this route (multi-hop or pair reserves unavailable)'
                : '${impactPercent.toStringAsFixed(4)}%',
            valueColor: impactColor,
          ),
          if (quote.reserveIn != null && quote.reserveOut != null)
            _swapKv(
              'Direct pair reserves',
              '${WalletCore.formatUnits(quote.reserveIn!, quote.input.decimals)} '
                  '${quote.input.symbol} / '
                  '${WalletCore.formatUnits(quote.reserveOut!, quote.output.decimals)} '
                  '${quote.output.symbol}',
            ),
          _swapKv('Route', quote.routeLabel),
          _swapKv('Pool fee', '0.30% per hop'),
          _swapKv('Router', TronSwapContracts.router),
          _swapKv('Factory', TronSwapContracts.factory),
          _swapKv('WTRX', TronSwapContracts.wtrx),
          _swapKv('Router function', quote.functionName),
          _swapKv('Selector', '0x${quote.selector}'),
          _swapKv(
            'Deadline',
            DateTime.fromMillisecondsSinceEpoch(quote.deadline * 1000)
                .toLocal()
                .toString(),
          ),
          if (allowance != null)
            _swapKv(
              'Current allowance',
              '${WalletCore.formatUnits(allowance, quote.input.decimals)} '
                  '${quote.input.symbol}'
                  '${allowance >= quote.amountIn ? ' (sufficient)' : ' (approval required)'}',
            ),
          _swapKv('TronGrid endpoint', _service?.endpoint ?? '—'),
        ],
      ),
    );
  }

  Widget _swapKv(String label, String value, {Color? valueColor}) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 170,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: TextStyle(fontSize: 12, color: valueColor),
          ),
        ),
      ],
    ),
  );

  List<TronSwapAsset> get _swapAssets {
    final assets = <TronSwapAsset>[TronSwapAsset.trx];
    final seen = <String>{'TRX'};
    for (final token in _activeTokens) {
      if (seen.add(token.contract)) assets.add(TronSwapAsset.fromToken(token));
    }
    return assets;
  }

  String _swapKey(TronSwapAsset asset) => asset.isTrx ? 'TRX' : asset.contract!;

  TronSwapAsset? _swapAssetForKey(String key) {
    if (key == 'TRX') return TronSwapAsset.trx;
    for (final token in _activeTokens) {
      if (token.contract == key) return TronSwapAsset.fromToken(token);
    }
    return null;
  }

  TronSwapAsset get _swapFrom {
    final assets = _swapAssets;
    final selected = _swapAssetForKey(_swapFromKey);
    if (selected != null) return selected;
    return assets.first;
  }

  TronSwapAsset get _swapTo {
    final assets = _swapAssets;
    final from = _swapFrom;
    final selected = _swapAssetForKey(_swapToKey);
    if (selected != null && _swapKey(selected) != _swapKey(from)) {
      return selected;
    }
    for (final asset in assets) {
      if (_swapKey(asset) != _swapKey(from)) return asset;
    }
    return from;
  }

  BigInt _swapBalance(TronSwapAsset asset) {
    if (asset.isTrx) return _info?.balanceSun ?? BigInt.zero;
    for (final row in _tokenBalances) {
      if (row.token.contract == asset.contract) return row.amount;
    }
    return BigInt.zero;
  }

  String _formatSwapAmount(BigInt amount, TronSwapAsset asset) =>
      '${WalletCore.formatUnits(amount, asset.decimals)} ${asset.symbol}';

  void _clearSwapQuote() {
    if (_swapQuote == null && _swapAllowance == null && _swapError == null) {
      return;
    }
    setState(() {
      _swapQuote = null;
      _swapAllowance = null;
      _swapError = null;
    });
  }

  int _swapSlippageBps() {
    final text = _swapSlippage.text.trim();
    if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text)) {
      throw const TronWalletException(
        'Slippage must be a percentage with at most two decimal places.',
      );
    }
    final percent = double.tryParse(text);
    if (percent == null || percent.isNaN || percent < 0 || percent > 100) {
      throw const TronWalletException('Slippage must be between 0% and 100%.');
    }
    final bps = (percent * 100).round();
    if (bps < 0 || bps > 10000) {
      throw const TronWalletException('Slippage must be between 0% and 100%.');
    }
    return bps;
  }

  Future<void> _getSwapQuote() async {
    final account = _account;
    final service = _service;
    if (account == null || service == null || _swapBusy || _sending) return;
    setState(() {
      _swapBusy = true;
      _swapError = null;
      _swapQuote = null;
      _swapAllowance = null;
    });
    try {
      final from = _swapFrom;
      final to = _swapTo;
      if (_swapKey(from) == _swapKey(to)) {
        throw const TronWalletException(
          'Choose two different Tron assets to swap.',
        );
      }
      final amount = _parseTokenAmount(_swapAmount.text, from.decimals);
      if (amount <= BigInt.zero) {
        throw const TronWalletException('Enter an amount above zero.');
      }
      final balance = _swapBalance(from);
      if (balance < amount) {
        throw TronWalletException(
          'Insufficient ${from.symbol} balance for this swap.',
        );
      }
      if (from.isTrx) {
        final info = _info;
        if (info == null || info.balanceSun < amount + _feeReserveSun) {
          throw const TronWalletException(
            'TRX balance cannot cover the swap amount and the network-fee '
            'reserve.',
          );
        }
      } else {
        final info = _info;
        if (info == null || info.balanceSun < _feeReserveSun) {
          throw const TronWalletException(
            'TRX balance is below the network-fee reserve.',
          );
        }
      }
      final slippageBps = _swapSlippageBps();
      final quote = await service.quoteSunSwap(
        input: from,
        output: to,
        amountIn: amount,
        slippageBps: slippageBps,
      );
      BigInt? allowance;
      if (!from.isTrx) {
        allowance = await service.trc20Allowance(
          owner: account.address,
          token: from.contract!,
          spender: TronSwapContracts.router,
        );
      }
      if (!mounted) return;
      setState(() {
        _swapQuote = quote;
        _swapAllowance = allowance;
        _swapError = null;
      });
    } catch (error) {
      if (mounted) setState(() => _swapError = '$error');
    } finally {
      if (mounted) setState(() => _swapBusy = false);
    }
  }

  Future<void> _executeSwap() async {
    final initialQuote = _swapQuote;
    final account = _account;
    final service = _service;
    if (initialQuote == null ||
        account == null ||
        service == null ||
        _swapBusy ||
        _sending) {
      return;
    }
    if (appState.coldMode) {
      showError(
        context,
        'Cold-signer mode blocks network requests and signing. Nothing was '
        'signed.',
      );
      return;
    }
    setState(() {
      _swapBusy = true;
      _swapError = null;
    });
    try {
      final from = _swapAssetForKey(
        initialQuote.input.isTrx ? 'TRX' : initialQuote.input.contract!,
      )!;
      final to = _swapAssetForKey(
        initialQuote.output.isTrx ? 'TRX' : initialQuote.output.contract!,
      )!;
      var quote = await service.quoteSunSwap(
        input: from,
        output: to,
        amountIn: initialQuote.amountIn,
        slippageBps: initialQuote.slippageBps,
      );
      if (!mounted) return;
      setState(() => _swapQuote = quote);
      await _checkSwapBalance(quote);
      var allowance = BigInt.zero;
      var approvalDone = false;
      if (!from.isTrx) {
        allowance = await service.trc20Allowance(
          owner: account.address,
          token: from.contract!,
          spender: TronSwapContracts.router,
        );
        if (!mounted) return;
        setState(() => _swapAllowance = allowance);
        if (allowance < quote.amountIn) {
          final approved = await _approveSwapToken(
            account: account,
            service: service,
            input: from,
            amount: quote.amountIn,
            currentAllowance: allowance,
          );
          if (!approved) return;
          approvalDone = true;
          await _refresh();
          if (!mounted) return;
          final refreshedAllowance = await service.trc20Allowance(
            owner: account.address,
            token: from.contract!,
            spender: TronSwapContracts.router,
          );
          if (!mounted) return;
          setState(() => _swapAllowance = refreshedAllowance);
          if (refreshedAllowance < quote.amountIn) {
            throw const TronWalletException(
              'The approval was confirmed but the allowance is still below '
              'the swap amount. Nothing was swapped.',
            );
          }
          quote = await service.quoteSunSwap(
            input: from,
            output: to,
            amountIn: initialQuote.amountIn,
            slippageBps: initialQuote.slippageBps,
          );
          if (!mounted) return;
          setState(() => _swapQuote = quote);
          await _checkSwapBalance(quote);
        }
      }
      if (!mounted) return;
      final quoteForReview = quote;
      final approved = approvalDone;
      final reviewSession = appState.signingSessionGeneration;
      final reviewMnemonic = appState.mnemonic;
      final confirmed = await _reviewAndHoldSwap(
        quote: quoteForReview,
        approvalDone: approved,
        reviewSession: reviewSession,
        reviewMnemonic: reviewMnemonic,
      );
      if (!confirmed || !mounted) return;
      bool sessionOk() =>
          appState.unlocked &&
          !appState.coldMode &&
          !appState.appLocked &&
          appState.signingSessionGeneration == reviewSession &&
          appState.mnemonic == reviewMnemonic;
      final plan = await service.buildSunSwap(
        from: account,
        quote: quoteForReview,
        canSign: sessionOk,
      );
      if (!mounted) return;
      setState(() {
        _lastTxId = plan.txId;
        _lastConfirmed = false;
      });
      final result = await service.broadcastContractCall(plan);
      if (!mounted) return;
      setState(() => _lastTxId = result.txId);
      showInfo(context, 'Swap broadcast accepted. TxID: ${result.txId}');
      final confirmation = await service.waitConfirmed(result.txId);
      if (!mounted) return;
      if (confirmation == null) {
        showError(
          context,
          'Swap not solidified within 90 seconds. Check the TxID before '
          'retrying.',
        );
      } else {
        setState(() => _lastConfirmed = confirmation.success);
        if (confirmation.success) {
          final fee = confirmation.feeSun > BigInt.zero
              ? ' · fee ${TronWallet.formatTrx(confirmation.feeSun)} TRX'
              : '';
          showInfo(
            context,
            'Swap solidified in block ${confirmation.blockNumber}$fee.',
          );
          _swapAmount.clear();
          setState(() {
            _swapQuote = null;
            _swapAllowance = null;
            _swapError = null;
          });
        } else {
          showError(
            context,
            'Swap included in block ${confirmation.blockNumber} but failed'
            '${confirmation.result.isEmpty ? '.' : ': ${confirmation.result}'}',
          );
        }
      }
      await _refresh();
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _swapBusy = false);
    }
  }

  Future<void> _checkSwapBalance(TronSwapQuote quote) async {
    final balance = _swapBalance(quote.input);
    if (balance < quote.amountIn) {
      throw TronWalletException(
        'Insufficient ${quote.input.symbol} balance for this swap.',
      );
    }
    final info = _info;
    if (info == null || info.balanceSun < _feeReserveSun) {
      throw const TronWalletException(
        'TRX balance is below the network-fee reserve.',
      );
    }
    if (quote.input.isTrx &&
        info.balanceSun < quote.amountIn + _feeReserveSun) {
      throw const TronWalletException(
        'TRX balance cannot cover the swap amount and the network-fee '
        'reserve.',
      );
    }
  }

  Future<bool> _approveSwapToken({
    required TronAccount account,
    required TronService service,
    required TronSwapAsset input,
    required BigInt amount,
    required BigInt currentAllowance,
  }) async {
    final token = _activeTokens.firstWhere(
      (item) => item.contract == input.contract,
    );
    final reviewSession = appState.signingSessionGeneration;
    final reviewMnemonic = appState.mnemonic;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Approve ${input.symbol} for SunSwap?'),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Token: ${input.symbol} · ${input.name}'),
              Text('Contract: ${input.contract}'),
              Text('Spender: SunSwap V2 router'),
              SelectableText(
                TronSwapContracts.router,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              ),
              Text('Exact approval: ${_formatSwapAmount(amount, input)}'),
              Text(
                'Current allowance: '
                '${_formatSwapAmount(currentAllowance, input)}',
              ),
              const Text('Function: approve(address,uint256)'),
              const Text('Selector: 0x095ea7b3'),
              const Text(
                'This is a separate approval transaction. The swap is not '
                'submitted yet. The wallet never builds an unlimited approval.',
              ),
              Text(
                'Fee limit cap: '
                '${TronWallet.formatTrx(BigInt.from(TronService.defaultTokenFeeLimitSun))} '
                'TRX; actual energy fee is read from the receipt.',
              ),
              if (_info != null)
                Text(
                  'TRX balance: ${TronWallet.formatTrx(_info!.balanceSun)} TRX',
                ),
              const SizedBox(height: 8),
              const Text(
                'The approval calldata, spender and exact amount are checked '
                'against the node-built transaction before signing.',
                style: TextStyle(fontSize: 12),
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
            child: const Text('Review'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return false;
    final held = await showHoldToConfirm(
      context,
      title: 'Sign and broadcast the approval?',
      message:
          'This signs exactly the approve(spender, amount) call shown. '
          'Releasing early cancels; nothing is signed or sent.',
    );
    if (!held || !mounted) return false;
    if (!appState.unlocked ||
        appState.coldMode ||
        appState.appLocked ||
        appState.signingSessionGeneration != reviewSession ||
        appState.mnemonic != reviewMnemonic) {
      showError(context, 'The wallet session changed. Nothing was sent.');
      return false;
    }
    final plan = await service.buildApprove(
      from: account,
      token: token,
      amount: amount,
      canSign: () =>
          appState.unlocked &&
          !appState.coldMode &&
          !appState.appLocked &&
          appState.signingSessionGeneration == reviewSession &&
          appState.mnemonic == reviewMnemonic,
    );
    if (!mounted) return false;
    setState(() {
      _lastTxId = plan.txId;
      _lastConfirmed = false;
    });
    final broadcast = await service.broadcastContractCall(plan);
    if (!mounted) return false;
    setState(() => _lastTxId = broadcast.txId);
    showInfo(context, 'Approval broadcast accepted. TxID: ${broadcast.txId}');
    final confirmation = await service.waitConfirmed(broadcast.txId);
    if (!mounted) return false;
    if (confirmation == null || !confirmation.success) {
      throw TronServiceException(
        confirmation == null
            ? 'Approval not solidified within 90 seconds.'
            : 'Approval failed on-chain: ${confirmation.result}',
      );
    }
    final fee = confirmation.feeSun > BigInt.zero
        ? ' · fee ${TronWallet.formatTrx(confirmation.feeSun)} TRX'
        : '';
    showInfo(
      context,
      'Approval confirmed in block ${confirmation.blockNumber}$fee. Review '
      'the swap next.',
    );
    return true;
  }

  Future<bool> _reviewAndHoldSwap({
    required TronSwapQuote quote,
    required bool approvalDone,
    required int reviewSession,
    required String? reviewMnemonic,
  }) async {
    final impactPercent = quote.priceImpact == null
        ? null
        : quote.priceImpact!.toDouble() * 100;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Review SunSwap swap'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_spec.name} · ${_spec.isTestnet ? 'TESTNET' : 'MAINNET'}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'You pay: ${_formatSwapAmount(quote.amountIn, quote.input)}',
                ),
                Text(
                  'Quoted receive: '
                  '${_formatSwapAmount(quote.amountOut, quote.output)}',
                ),
                Text(
                  'Minimum received: '
                  '${_formatSwapAmount(quote.amountOutMin, quote.output)}',
                ),
                Text(
                  'Slippage: ${(quote.slippageBps / 100).toStringAsFixed(2)}%',
                ),
                if (impactPercent != null)
                  Text(
                    'Price impact (excl. 0.30% fee): '
                    '${impactPercent.toStringAsFixed(4)}%',
                  )
                else
                  const Text(
                    'Price impact: not available for this route (multi-hop or pair reserves unavailable)',
                  ),
                Text('Route: ${quote.routeLabel}'),
                if (quote.reserveIn != null && quote.reserveOut != null)
                  Text(
                    'Direct pair reserves: '
                    '${WalletCore.formatUnits(quote.reserveIn!, quote.input.decimals)} '
                    '${quote.input.symbol} / '
                    '${WalletCore.formatUnits(quote.reserveOut!, quote.output.decimals)} '
                    '${quote.output.symbol}',
                  ),
                Text('Function: ${quote.functionName}'),
                Text('Selector: 0x${quote.selector}'),
                Text('Recipient: ${_account?.address ?? '—'} (owner only)'),
                Text(
                  'Quote deadline: '
                  '${DateTime.fromMillisecondsSinceEpoch(quote.deadline * 1000).toLocal()}',
                ),
                Text(
                  'Approval: '
                  '${quote.input.isTrx
                      ? 'not needed for TRX input'
                      : approvalDone
                      ? 'confirmed separately'
                      : 'current allowance is sufficient'}',
                ),
                Text(
                  'Fee limit cap: '
                  '${TronWallet.formatTrx(BigInt.from(TronService.defaultSwapFeeLimitSun))} '
                  'TRX; actual energy fee is read from the receipt.',
                ),
                if (_info != null)
                  Text(
                    'TRX balance: ${TronWallet.formatTrx(_info!.balanceSun)} TRX',
                  ),
                const SizedBox(height: 8),
                const Text(
                  'SunSwap is a constant-product AMM. The minimum received is '
                  'enforced by the router. A TRC20 sell may need a separate '
                  'exact approval transaction first. The swap calldata, '
                  'recipient and minimum are checked against the node-built '
                  'transaction before signing.',
                  style: TextStyle(fontSize: 12),
                ),
                if (impactPercent != null && impactPercent >= 1) ...[
                  const SizedBox(height: 8),
                  Text(
                    'High price impact: ${impactPercent.toStringAsFixed(4)}%. '
                    'Review the amount and route before signing.',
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
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Review'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return false;
    final held = await showHoldToConfirm(
      context,
      title: 'Sign and broadcast the swap?',
      message:
          'This signs exactly the SunSwap router call shown. Releasing early '
          'cancels; nothing is signed or sent.',
    );
    if (!held || !mounted) return false;
    if (!appState.unlocked ||
        appState.coldMode ||
        appState.appLocked ||
        appState.signingSessionGeneration != reviewSession ||
        appState.mnemonic != reviewMnemonic) {
      showError(context, 'The wallet session changed. Nothing was sent.');
      return false;
    }
    return true;
  }

  Future<void> _sendToken(TronTokenBalance row) async {
    final account = _account;
    final service = _service;
    if (account == null || service == null || _sending || _swapBusy) return;
    if (appState.coldMode) {
      showError(
        context,
        'Cold-signer mode blocks network requests and sending. Nothing was '
        'signed.',
      );
      return;
    }
    final to = TextEditingController();
    final amount = TextEditingController();
    String? inputError;
    final input = await showDialog<({String recipient, BigInt amount})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Send ${row.token.symbol}'),
          content: SizedBox(
            width: 540,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Available: '
                  '${WalletCore.formatUnits(row.amount, row.token.decimals)} '
                  '${row.token.symbol}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: to,
                  decoration: const InputDecoration(
                    labelText: 'Recipient Tron address',
                    border: OutlineInputBorder(),
                  ),
                  autocorrect: false,
                  enableSuggestions: false,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Amount (${row.token.symbol})',
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (inputError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    inputError!,
                    style: const TextStyle(
                      color: Colors.redAccent,
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  'Contract: ${row.token.contract}',
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final recipient = to.text.trim();
                if (!TronWallet.isValidAddress(recipient)) {
                  setDialogState(
                    () => inputError = 'Enter a valid Tron address.',
                  );
                  return;
                }
                BigInt parsed;
                try {
                  parsed = _parseTokenAmount(amount.text, row.token.decimals);
                } catch (error) {
                  setDialogState(() => inputError = '$error');
                  return;
                }
                if (parsed <= BigInt.zero) {
                  setDialogState(
                    () => inputError = 'Enter an amount above zero.',
                  );
                  return;
                }
                if (parsed > row.amount) {
                  setDialogState(
                    () => inputError = 'Amount exceeds the loaded balance.',
                  );
                  return;
                }
                Navigator.pop(dialogContext, (
                  recipient: recipient,
                  amount: parsed,
                ));
              },
              child: const Text('Continue'),
            ),
          ],
        ),
      ),
    );
    to.dispose();
    amount.dispose();
    if (input == null || !mounted) return;
    final reviewSession = appState.signingSessionGeneration;
    final reviewMnemonic = appState.mnemonic;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Review ${row.token.symbol} transfer'),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_spec.name} · ${_spec.isTestnet ? 'TESTNET' : 'MAINNET'}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text('Token: ${row.token.symbol} · ${row.token.name}'),
              Text('Contract: ${row.token.contract}'),
              Text('From: ${account.address}'),
              Text('To: ${input.recipient}'),
              Text(
                'Amount: '
                '${WalletCore.formatUnits(input.amount, row.token.decimals)} '
                '${row.token.symbol}',
              ),
              Text(
                'TRX balance for network energy: '
                '${_info == null ? '—' : '${TronWallet.formatTrx(_info!.balanceSun)} TRX'}',
              ),
              Text(
                'Energy is paid in TRX. The fee_limit caps it at '
                '${TronWallet.formatTrx(BigInt.from(TronService.defaultTokenFeeLimitSun))} '
                'TRX; unused energy is not charged.',
              ),
              const SizedBox(height: 8),
              const Text(
                'The TRC20 calldata is checked against the exact contract, '
                'recipient and amount before signing. A broadcast accepted by '
                'the node is not final confirmation.',
                style: TextStyle(fontSize: 12),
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
            child: const Text('Review'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    final held = await showHoldToConfirm(
      context,
      title: 'Sign and broadcast ${row.token.symbol}?',
      message:
          'This signs the exact TRC20 transfer shown. Releasing early cancels; '
          'nothing is signed or sent.',
    );
    if (!held || !mounted) return;
    if (!appState.unlocked ||
        appState.coldMode ||
        appState.appLocked ||
        appState.signingSessionGeneration != reviewSession ||
        appState.mnemonic != reviewMnemonic) {
      showError(context, 'The wallet session changed. Nothing was sent.');
      return;
    }
    setState(() => _sending = true);
    try {
      final plan = await service.buildTokenTransfer(
        from: account,
        token: row.token,
        to: input.recipient,
        amount: input.amount,
        canSign: () =>
            appState.unlocked &&
            !appState.coldMode &&
            !appState.appLocked &&
            appState.signingSessionGeneration == reviewSession &&
            appState.mnemonic == reviewMnemonic,
      );
      setState(() {
        _lastTxId = plan.txId;
        _lastConfirmed = false;
      });
      final result = await service.broadcastTokenTransfer(plan);
      if (!mounted) return;
      setState(() => _lastTxId = result.txId);
      showInfo(context, 'Broadcast accepted. TxID: ${result.txId}');
      final confirmation = await service.waitConfirmed(result.txId);
      if (!mounted) return;
      if (confirmation == null) {
        showError(
          context,
          'Not solidified within 90 seconds. Check the TxID before retrying.',
        );
      } else {
        setState(() => _lastConfirmed = confirmation.success);
        if (confirmation.success) {
          final fee = confirmation.feeSun > BigInt.zero
              ? ' · fee ${TronWallet.formatTrx(confirmation.feeSun)} TRX'
              : '';
          showInfo(
            context,
            'Transaction solidified in block '
            '${confirmation.blockNumber}$fee.',
          );
        } else {
          showError(
            context,
            'Transaction included in block ${confirmation.blockNumber} but '
            'failed${confirmation.result.isEmpty ? '.' : ': ${confirmation.result}'}',
          );
        }
      }
      await _refresh();
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  BigInt _parseTokenAmount(String value, int decimals) {
    final text = value.trim().replaceAll(',', '');
    if (!RegExp('^\\d+(\\.\\d{0,$decimals})?\$').hasMatch(text)) {
      throw TronWalletException(
        'Enter an amount with at most $decimals decimal places.',
      );
    }
    final parts = text.split('.');
    final fraction = parts.length == 1
        ? ''
        : parts[1].padRight(decimals, '0').substring(0, decimals);
    return BigInt.parse(parts[0]) * BigInt.from(10).pow(decimals) +
        BigInt.parse(fraction.isEmpty ? '0' : fraction);
  }

  Widget _sendCard(TronAccount? account) => InfoCard(
    key: _sendKey,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Send TRX',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        const SendSteps(),
        const SizedBox(height: 8),
        SendFromRow(address: account?.address),
        const SizedBox(height: 8),
        TextField(
          controller: _destination,
          decoration: const InputDecoration(
            labelText: 'Destination Tron address',
            border: OutlineInputBorder(),
          ),
          autocorrect: false,
          enableSuggestions: false,
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Amount (TRX)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Balance: '
          '${_info == null ? '—' : '${TronWallet.formatTrx(_info!.balanceSun)} TRX'}'
          ' · fee reserve 1 TRX (usually 0, or about 0.27 TRX of burned '
          'bandwidth)',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: account == null || _sending || _swapBusy ? null : _send,
          icon: _sending
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.send),
          label: Text(_sending ? 'Sending…' : 'Review and send'),
        ),
        if (_lastTxId != null) ...[
          const SizedBox(height: 8),
          SelectableText(
            'Last signed TxID: $_lastTxId',
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
          ),
          Text(
            _lastConfirmed ? 'Solidified' : 'Confirmation pending or unknown',
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    ),
  );

  Widget _historyCard() => InfoCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Activity',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            if (_loading)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            IconButton(
              tooltip: 'Refresh activity',
              onPressed: _refresh,
              icon: const Icon(Icons.refresh, size: 18),
            ),
          ],
        ),
        if (_history.isEmpty)
          Text(
            'No confirmed TRX transactions found for this address yet.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12.5,
            ),
          )
        else
          for (final row in _history) _historyTile(row),
      ],
    ),
  );

  Widget _historyTile(TronHistoryRow row) {
    final icon = switch (row.direction) {
      'in' => Icons.south_west,
      'out' => Icons.north_east,
      'self' => Icons.swap_horiz,
      _ => Icons.receipt_long,
    };
    final amount = row.amountSun > BigInt.zero
        ? '${TronWallet.formatTrx(row.amountSun)} TRX'
        : '';
    final peer = row.counterparty == null
        ? ''
        : '${row.direction == 'in' ? 'from' : 'to'} ${shortAddress(row.counterparty!)}';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(
        row.success ? icon : Icons.error_outline,
        color: row.success ? null : Colors.redAccent,
        size: 20,
      ),
      title: Text(
        '${row.type}${amount.isEmpty ? '' : ' · $amount'}',
        style: const TextStyle(fontSize: 13),
      ),
      subtitle: Text(
        '${row.txId.substring(0, row.txId.length < 12 ? row.txId.length : 12)}…'
        '${peer.isEmpty ? '' : ' · $peer'}'
        '${row.blockNumber == null ? '' : ' · block ${row.blockNumber}'}'
        '${row.timestamp == null ? '' : ' · ${row.timestamp!.toLocal()}'}'
        '${row.success ? '' : ' · failed'}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: IconButton(
        tooltip: 'Open in explorer',
        icon: const Icon(Icons.open_in_new, size: 18),
        onPressed: () => launchUrl(
          Uri.parse(_spec.explorerTx(row.txId)),
          mode: LaunchMode.externalApplication,
        ),
      ),
    );
  }

  Widget _privateKeyCard(TronAccount account) => InfoCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Private key backup',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 6),
        Text(
          'Export the 32-byte secp256k1 key for ${account.address}. Anyone with '
          'it can spend the TRX on this address.',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 12.5,
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => _showPrivateKey(account),
          icon: const Icon(Icons.key, size: 17),
          label: const Text('Show private key'),
        ),
      ],
    ),
  );

  Future<void> _showPrivateKey(TronAccount account) async {
    final understood = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Show Tron private key?'),
        content: const Text(
          'This key controls the TRX on this address. Make sure nobody can '
          'see your screen. Never send it to a website, support agent or '
          'anyone else.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Reveal'),
          ),
        ],
      ),
    );
    if (understood != true || !mounted) return;
    final hex = BytesUtils.toHexString(account.privateKey);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Tron private key (hex)'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Path: ${account.path}',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
              SelectableText(
                hex,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
              ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () => copyText(dialogContext, hex, 'Private key'),
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _specificsCard() => InfoCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Tron specifics',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Text(
          'TRX uses six decimals (1 TRX = 1,000,000 SUN). Transactions are '
          'protobuf TransferContracts with TAPOS replay protection: a recent '
          'block reference and an expiration of about 60 seconds. The sender '
          'pays with daily free bandwidth or burns a small amount of TRX. '
          'TRC20 balances are read directly from each token contract; USDT is '
          'built in, and other TRC20 contracts can be added in Settings after '
          'on-chain metadata verification.',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 12.5,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Node: ${_spec.rpcUrl}',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 11.5,
            fontFamily: 'monospace',
          ),
        ),
        Text(
          'Explorer: ${_spec.explorerBase}',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 11.5,
            fontFamily: 'monospace',
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _testNode,
          icon: const Icon(Icons.network_check, size: 17),
          label: const Text('Test node'),
        ),
      ],
    ),
  );

  Future<void> _testNode() async {
    final service = _service;
    if (service == null) return;
    try {
      final probe = await service.testNode();
      if (!mounted) return;
      showInfo(
        context,
        'Node answered in ${probe.latencyMs} ms · block ${probe.blockNumber}.',
      );
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }
}
