import 'dart:async';

import 'package:blockchain_utils/blockchain_utils.dart' show BytesUtils;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../price_service.dart';
import '../ton/ton_service.dart';
import '../ton/ton_swap.dart';
import '../ton/ton_token.dart';
import '../ton/ton_wallet.dart';
import '../wallet_core.dart';
import '../widgets/hold_to_confirm.dart';
import 'common.dart';

enum TonSection { all, overview, wallet, send, activity, swap }

class TonPage extends StatefulWidget {
  const TonPage({
    super.key,
    this.initialNetwork = TonNetwork.mainnet,
    this.embedded = false,
    this.section = TonSection.all,
    this.footer = const [],
  });

  final TonNetwork initialNetwork;
  final bool embedded;
  final TonSection section;
  final List<Widget> footer;

  @override
  State<TonPage> createState() => _TonPageState();
}

class _TonPageState extends State<TonPage> {
  static final BigInt _feeReserveNano = BigInt.from(10000000);
  static final BigInt _jettonAttachedNano = BigInt.from(100000000);
  static final BigInt _jettonForwardNano = BigInt.from(10000000);

  late TonNetwork _network;
  final _destination = TextEditingController();
  final _amount = TextEditingController();
  final _swapAmount = TextEditingController();
  final _swapSlippage = TextEditingController(text: '0.5');
  final _sendKey = GlobalKey();
  String _swapFromKey = 'TON';
  String _swapToKey = defaultTonTokens.first.master;
  TonDedustQuote? _swapQuote;
  bool _swapBusy = false;
  String? _swapError;
  TonService? _service;
  TonAccount? _account;
  TonAccountInfo? _info;
  List<TonHistoryRow> _history = const [];
  List<TonTokenBalance> _tokenBalances = const [];
  bool _loading = false;
  bool _sending = false;
  String? _error;
  String? _lastExternalHash;
  bool _lastConfirmed = false;
  int _session = 0;
  int _accountGeneration = 0;
  String _tokenSignature = '';

  TonNetworkSpec get _spec =>
      appState.effectiveTonNetwork(TonNetworks.spec(_network));

  List<TonToken> get _activeTokens => appState.tonTokensFor(_spec);

  String get _activeTokenSignature =>
      _activeTokens.map((token) => token.master).join('|');

  bool get _showOverview =>
      widget.section == TonSection.all ||
      widget.section == TonSection.overview ||
      widget.section == TonSection.wallet;
  bool get _showSend =>
      widget.section == TonSection.all || widget.section == TonSection.send;
  bool get _showActivity =>
      widget.section == TonSection.all ||
      widget.section == TonSection.activity ||
      widget.section == TonSection.wallet;

  @override
  void initState() {
    super.initState();
    _network = widget.initialNetwork;
    _service = TonService(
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
        _swapBusy = false;
        _swapError = null;
        _loading = false;
        _error = 'The wallet session changed. Re-derive this TON account.';
      });
      return;
    }
    final signature = _activeTokenSignature;
    if (signature != _tokenSignature) {
      _tokenSignature = signature;
      if (_account != null) unawaited(_refresh());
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
            'Unlock a wallet with a recovery phrase or an ed25519 private '
            'key to use TON.';
      });
      return;
    }
    try {
      final account = (phrase != null && phrase.isNotEmpty)
          ? TonWallet.derive(phrase: phrase, network: _spec)
          : TonWallet.fromPrivateKeyHex(
              privateKeyHex: WalletCore.privateKeyHex(imported!),
              network: _spec,
            );
      _session = appState.signingSessionGeneration;
      _accountGeneration++;
      _tokenSignature = _activeTokenSignature;
      setState(() {
        _account = account;
        _info = null;
        _history = const [];
        _tokenBalances = const [];
        _swapQuote = null;
        _swapBusy = false;
        _swapError = null;
        _error = null;
        _lastExternalHash = null;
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
        service.jettonBalances(account.address, _activeTokens),
      ]);
      if (!mounted || generation != _accountGeneration) return;
      setState(() {
        _info = results[0] as TonAccountInfo;
        _history = results[1] as List<TonHistoryRow>;
        _tokenBalances = results[2] as List<TonTokenBalance>;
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

  Future<void> _sendTon() async {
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
      amount = TonWallet.parseTon(_amount.text);
    } catch (error) {
      showError(context, error);
      return;
    }
    if (amount <= BigInt.zero) {
      showError(context, 'Enter an amount above zero.');
      return;
    }
    final destination = _destination.text.trim();
    if (!TonWallet.isValidAddress(destination, _spec)) {
      showError(context, 'Enter a valid TON address for this network.');
      return;
    }
    final info = _info;
    if (info == null) {
      showError(context, 'Refresh the TON account first.');
      return;
    }
    if (info.balanceNano < amount + _feeReserveNano) {
      showError(
        context,
        'Amount plus the network-fee reserve exceeds the TON balance.',
      );
      return;
    }
    var recipientActive = true;
    try {
      final destinationInfo = await service.accountInfo(destination);
      if (!mounted) return;
      if (destinationInfo.accountState == 'frozen') {
        showError(context, 'The recipient account is frozen.');
        return;
      }
      recipientActive = destinationInfo.active;
    } catch (error) {
      if (mounted) showError(context, error);
      return;
    }
    if (!mounted) return;
    final reviewSession = appState.signingSessionGeneration;
    final reviewMnemonic = appState.mnemonic;
    final sinceLt = info.lastLt;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Review TON transfer'),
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
              Text('Amount: ${TonWallet.formatTon(amount)} TON'),
              const Text(
                'Network fee: paid from the balance; about 0.005 TON.',
              ),
              if (!recipientActive)
                const Text(
                  'Recipient is not active. This transfer is non-bounceable '
                  'and funds the account; it does not deploy the recipient '
                  'wallet contract.',
                  style: TextStyle(color: Colors.orangeAccent, fontSize: 12),
                ),
              const SizedBox(height: 8),
              const Text(
                'The wallet v4R2 external message is signed locally with the '
                'current seqno and a 60-second valid_until. A broadcast '
                'accepted by the node is not final confirmation.',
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
      title: 'Sign and broadcast TON?',
      message:
          'This signs the exact TON transfer shown. Releasing early cancels; '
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
      final sentAt = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final plan = await service.prepareTransfer(
        from: account,
        to: destination,
        amountNano: amount,
        canSign: () =>
            appState.unlocked &&
            !appState.coldMode &&
            !appState.appLocked &&
            appState.signingSessionGeneration == reviewSession &&
            appState.mnemonic == reviewMnemonic,
      );
      setState(() {
        _lastExternalHash = plan.externalHashHex;
        _lastConfirmed = false;
      });
      final result = await service.broadcastTransfer(plan);
      if (!mounted) return;
      showInfo(
        context,
        'Broadcast accepted. External hash: ${result.externalHashHex}',
      );
      _amount.clear();
      _destination.clear();
      final confirmation = await service.waitConfirmed(
        account.address,
        sinceLt: sinceLt,
        sentAt: sentAt,
        expectedExternalHashHex: plan.externalHashHex,
      );
      if (!mounted) return;
      if (confirmation == null) {
        showError(
          context,
          'Not confirmed within 90 seconds. Check the transaction before '
          'retrying.',
        );
      } else {
        setState(() => _lastConfirmed = true);
        showInfo(context, 'Transaction included at lt ${confirmation.lt}.');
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
            if (widget.section == TonSection.swap && account != null)
              _swapCard(account),
            if (widget.section == TonSection.swap && account == null)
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
          title: const Text('TON'),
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

  Widget _heroCard(TonAccount? account) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0098EA), Color(0xFF005C99)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Image.asset(
                'assets/tokens/ton.png',
                width: 40,
                height: 40,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.diamond, color: Colors.white, size: 34),
              ),
              const SizedBox(width: 10),
              const Text(
                'TON',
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
                  : '${TonWallet.formatTon(_info!.balanceNano)} TON',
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
            raw: _info?.balanceNano,
            decimals: 9,
            symbol: _spec.nativeSymbol,
            testnet: _spec.isTestnet,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _info == null
                ? _spec.name
                : (_info!.active
                      ? '${_info!.walletType ?? 'Active wallet'} · seqno '
                            '${_info!.seqno}'
                      : 'Not deployed yet · first outgoing transfer deploys it'),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.72),
              fontSize: 12,
            ),
          ),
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
            'Jettons',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            'USDT is built in on mainnet. Jetton balances come from each '
            'owner jetton wallet. Sending is enabled only when the recipient '
            'jetton wallet is already deployed; no state-init deployment is '
            'attempted.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11.5,
            ),
          ),
          const SizedBox(height: 6),
          if (_tokenBalances.isEmpty)
            Text(
              tokens.isEmpty
                  ? 'No jetton tokens are enabled for this network. Add a '
                        'master in Settings.'
                  : 'No jetton balances loaded yet.',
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
                      'Jetton wallet ${shortAddress(row.jettonWallet)}${row.active ? '' : ' · not deployed'}',
                      style: const TextStyle(fontSize: 11),
                    ),
                    if (appState.showUsd && !_spec.isTestnet)
                      if (knownTonPriceSymbol(row.token) case final symbol?)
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
                  onPressed: row.active && row.amount > BigInt.zero
                      ? () => _sendJetton(row)
                      : null,
                  child: const Text('Send'),
                ),
              ),
        ],
      ),
    );
  }

  Widget _swapCard(TonAccount account) {
    if (_spec.isTestnet) {
      return InfoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Swap on DeDust',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'DeDust swaps are verified on TON mainnet only. This wallet does '
              'not invent a testnet rate.',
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
              'Swap on DeDust',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'Add a jetton in Settings to form a swap pair with TON.',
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
            'Swap on DeDust',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            'Quotes come from the verified DeDust volatile pool '
            'estimate_swap_out get-method. The factory, native/USDT vaults '
            'and TON/USDT pool are checked on-chain before quoting. No local '
            'rate is invented.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11.5,
            ),
          ),
          const SizedBox(height: 10),
          SwapAssetPicker(
            key: ValueKey('ton-swap-from-${_swapKey(from)}'),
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
                        _swapError = null;
                      });
                    },
              icon: const Icon(Icons.swap_vert, size: 20),
            ),
          ),
          SwapAssetPicker(
            key: ValueKey('ton-swap-to-${_swapKey(to)}'),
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
                        if (from.isNative) {
                          final reserve =
                              TonDedustContracts.nativeSwapGas +
                              _feeReserveNano;
                          maxAmount = maxAmount > reserve
                              ? maxAmount - reserve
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
            'One wallet message is required. Jetton input is a jetton transfer '
            'carrying the DeDust swap payload; no separate approval is needed. '
            'A broadcast accepted by the node is not final confirmation.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget _swapQuoteDetails(TonDedustQuote quote) {
    final impact = quote.priceImpact;
    final impactPercent = impact == null ? null : impact.toDouble() * 100;
    final impactColor = impactPercent == null
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : impactPercent >= 5
        ? Colors.redAccent
        : impactPercent >= 1
        ? Colors.orange
        : Theme.of(context).colorScheme.onSurfaceVariant;
    final humanRate = quote.rate;
    final feePercent = quote.feeDenominator == 0
        ? '—'
        : '${(quote.feeNumerator / quote.feeDenominator * 100).toStringAsFixed(4)}%';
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
            'Price impact (excl. pool fee)',
            impactPercent == null
                ? 'Not available for this route'
                : '${impactPercent.toStringAsFixed(4)}%',
            valueColor: impactColor,
          ),
          _swapKv(
            'Direct pool reserves',
            '${WalletCore.formatUnits(quote.reserveIn, quote.input.decimals)} '
                '${quote.input.symbol} / '
                '${WalletCore.formatUnits(quote.reserveOut, quote.output.decimals)} '
                '${quote.output.symbol}',
          ),
          _swapKv('Pool fee', feePercent),
          _swapKv('Pool', quote.pool),
          _swapKv('Input vault', quote.inputVault),
          _swapKv(
            'Message',
            quote.nativeInput
                ? '1 · native vault swap'
                : '1 · jetton transfer with swap payload (no approval)',
          ),
          if (quote.nativeInput)
            _swapKv(
              'Attached TON',
              '${TonWallet.formatTon(quote.attachedTon)} TON '
                  '(amount + ${TonWallet.formatTon(TonDedustContracts.nativeSwapGas)} gas)',
            )
          else ...[
            _swapKv(
              'Attached TON',
              '${TonWallet.formatTon(quote.attachedTon)} TON',
            ),
            _swapKv(
              'Forward TON',
              '${TonWallet.formatTon(quote.forwardTon)} TON',
            ),
            if (quote.userJettonWallet != null)
              _swapKv('Your jetton wallet', quote.userJettonWallet!),
          ],
          _swapKv(
            'Swap deadline',
            DateTime.fromMillisecondsSinceEpoch(quote.deadline * 1000)
                .toLocal()
                .toString(),
          ),
          _swapKv('TON endpoint', _service?.endpoint ?? '—'),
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

  List<TonSwapAsset> get _swapAssets {
    final assets = <TonSwapAsset>[TonSwapAsset.native];
    final seen = <String>{'TON'};
    for (final token in _activeTokens) {
      if (seen.add(token.master)) assets.add(TonSwapAsset.fromToken(token));
    }
    return assets;
  }

  String _swapKey(TonSwapAsset asset) =>
      asset.isNative ? 'TON' : asset.contract!;

  TonSwapAsset? _swapAssetForKey(String key) {
    if (key == 'TON') return TonSwapAsset.native;
    for (final token in _activeTokens) {
      if (token.master == key) return TonSwapAsset.fromToken(token);
    }
    return null;
  }

  TonSwapAsset get _swapFrom =>
      _swapAssetForKey(_swapFromKey) ?? _swapAssets.first;

  TonSwapAsset get _swapTo {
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

  BigInt _swapBalance(TonSwapAsset asset) {
    if (asset.isNative) return _info?.balanceNano ?? BigInt.zero;
    for (final row in _tokenBalances) {
      if (row.token.master == asset.contract) return row.amount;
    }
    return BigInt.zero;
  }

  String _formatSwapAmount(BigInt amount, TonSwapAsset asset) =>
      '${WalletCore.formatUnits(amount, asset.decimals)} ${asset.symbol}';

  void _clearSwapQuote() {
    if (_swapQuote == null && _swapError == null) return;
    setState(() {
      _swapQuote = null;
      _swapError = null;
    });
  }

  int _swapSlippageBps() {
    final text = _swapSlippage.text.trim();
    if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text)) {
      throw const TonWalletException(
        'Slippage must be a percentage with at most two decimal places.',
      );
    }
    final percent = double.tryParse(text);
    if (percent == null || percent.isNaN || percent < 0 || percent > 100) {
      throw const TonWalletException('Slippage must be between 0% and 100%.');
    }
    final bps = (percent * 100).round();
    if (bps < 0 || bps > 10000) {
      throw const TonWalletException('Slippage must be between 0% and 100%.');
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
    });
    try {
      final from = _swapFrom;
      final to = _swapTo;
      if (_swapKey(from) == _swapKey(to)) {
        throw const TonWalletException(
          'Choose two different TON assets to swap.',
        );
      }
      final amount = _parseTokenAmount(_swapAmount.text, from.decimals);
      if (amount <= BigInt.zero) {
        throw const TonWalletException('Enter an amount above zero.');
      }
      _checkDedustBalancePreview(input: from, amount: amount);
      final slippageBps = _swapSlippageBps();
      final quote = await service.quoteDedust(
        owner: account.address,
        input: from,
        output: to,
        amountIn: amount,
        slippageBps: slippageBps,
      );
      if (!mounted) return;
      setState(() {
        _swapQuote = quote;
        _swapError = null;
      });
    } catch (error) {
      if (mounted) setState(() => _swapError = '$error');
    } finally {
      if (mounted) setState(() => _swapBusy = false);
    }
  }

  void _checkDedustBalancePreview({
    required TonSwapAsset input,
    required BigInt amount,
  }) {
    final info = _info;
    if (info == null) {
      throw const TonWalletException('Refresh the TON account first.');
    }
    if (input.isNative) {
      final required =
          amount + TonDedustContracts.nativeSwapGas + _feeReserveNano;
      if (info.balanceNano < required) {
        throw const TonWalletException(
          'TON balance cannot cover the swap amount, vault gas and fee '
          'reserve.',
        );
      }
      return;
    }
    final balance = _swapBalance(input);
    if (balance < amount) {
      throw TonWalletException(
        'Insufficient ${input.symbol} balance for this swap.',
      );
    }
    if (info.balanceNano <
        TonDedustContracts.jettonMessageValue + _feeReserveNano) {
      throw const TonWalletException(
        'TON balance cannot cover the jetton attached gas and fee reserve.',
      );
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
        initialQuote.input.isNative ? 'TON' : initialQuote.input.contract!,
      )!;
      final to = _swapAssetForKey(
        initialQuote.output.isNative ? 'TON' : initialQuote.output.contract!,
      )!;
      final quote = await service.quoteDedust(
        owner: account.address,
        input: from,
        output: to,
        amountIn: initialQuote.amountIn,
        slippageBps: initialQuote.slippageBps,
      );
      if (!mounted) return;
      setState(() => _swapQuote = quote);
      _checkDedustBalancePreview(input: quote.input, amount: quote.amountIn);
      final reviewSession = appState.signingSessionGeneration;
      final reviewMnemonic = appState.mnemonic;
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Review DeDust swap'),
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
                  if (quote.priceImpact != null)
                    Text(
                      'Price impact (excl. pool fee): '
                      '${(quote.priceImpact!.toDouble() * 100).toStringAsFixed(4)}%',
                    )
                  else
                    const Text('Price impact: not available'),
                  Text('Pool: ${quote.pool}'),
                  Text('Input vault: ${quote.inputVault}'),
                  Text(
                    'Message: '
                    '${quote.nativeInput ? '1 · native vault swap' : '1 · jetton transfer with swap payload (no approval)'}',
                  ),
                  if (quote.nativeInput)
                    Text(
                      'Attached TON: '
                      '${TonWallet.formatTon(quote.attachedTon)} TON',
                    )
                  else ...[
                    Text(
                      'Attached TON: '
                      '${TonWallet.formatTon(quote.attachedTon)} TON',
                    ),
                    Text(
                      'Forward TON: '
                      '${TonWallet.formatTon(quote.forwardTon)} TON',
                    ),
                    if (quote.userJettonWallet != null)
                      Text('Your jetton wallet: ${quote.userJettonWallet}'),
                  ],
                  Text(
                    'Swap deadline: '
                    '${DateTime.fromMillisecondsSinceEpoch(quote.deadline * 1000).toLocal()}',
                  ),
                  if (_info != null)
                    Text(
                      'TON balance: ${TonWallet.formatTon(_info!.balanceNano)} TON',
                    ),
                  const SizedBox(height: 8),
                  const Text(
                    'The wallet signs the exact DeDust message locally. The '
                    'minimum received and deadline are enforced by the vault '
                    'payload. One wallet message is used; no approval message '
                    'is needed. A broadcast accepted by the node is not final '
                    'confirmation.',
                    style: TextStyle(fontSize: 12),
                  ),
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
      if (approved != true || !mounted) return;
      final held = await showHoldToConfirm(
        context,
        title: 'Sign and broadcast the swap?',
        message:
            'This signs exactly the DeDust swap message shown. Releasing early '
            'cancels; nothing is signed or sent.',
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
      final info = _info;
      if (info == null) {
        throw const TonWalletException('Refresh the TON account first.');
      }
      final sinceLt = info.lastLt;
      final sentAt = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final plan = await service.prepareDedustSwap(
        from: account,
        quote: quote,
        canSign: () =>
            appState.unlocked &&
            !appState.coldMode &&
            !appState.appLocked &&
            appState.signingSessionGeneration == reviewSession &&
            appState.mnemonic == reviewMnemonic,
      );
      if (!mounted) return;
      setState(() {
        _lastExternalHash = plan.externalHashHex;
        _lastConfirmed = false;
      });
      final result = await service.broadcastTransfer(plan);
      if (!mounted) return;
      showInfo(
        context,
        'Broadcast accepted. External hash: ${result.externalHashHex}',
      );
      final confirmation = await service.waitConfirmed(
        account.address,
        sinceLt: sinceLt,
        sentAt: sentAt,
        expectedExternalHashHex: plan.externalHashHex,
      );
      if (!mounted) return;
      if (confirmation == null) {
        showError(
          context,
          'Not confirmed within 90 seconds. Check the transaction before '
          'retrying.',
        );
      } else {
        setState(() => _lastConfirmed = true);
        showInfo(context, 'Swap included at lt ${confirmation.lt}.');
        _swapAmount.clear();
        setState(() {
          _swapQuote = null;
          _swapError = null;
        });
      }
      await _refresh();
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _swapBusy = false);
    }
  }

  Future<void> _sendJetton(TonTokenBalance row) async {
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
                    labelText: 'Recipient TON address',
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
                  'Jetton master: ${row.token.master}',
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
                if (!TonWallet.isValidAddress(recipient, _spec)) {
                  setDialogState(
                    () => inputError =
                        'Enter a valid TON address for this '
                        'network.',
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
    final infoBeforeReview = _info;
    if (infoBeforeReview == null ||
        infoBeforeReview.balanceNano < _jettonAttachedNano + _feeReserveNano) {
      showError(
        context,
        'The TON balance cannot cover the attached jetton gas amount.',
      );
      return;
    }
    try {
      final destinationWallet = await service.jettonWalletInfo(
        input.recipient,
        row.token.master,
      );
      if (!mounted) return;
      if (!destinationWallet.active) {
        showError(
          context,
          'The recipient jetton wallet is not deployed. Sending is disabled '
          'for this recipient.',
        );
        return;
      }
    } catch (error) {
      if (mounted) showError(context, error);
      return;
    }
    if (!mounted) return;
    final reviewSession = appState.signingSessionGeneration;
    final reviewMnemonic = appState.mnemonic;
    final sinceLt = _info?.lastLt ?? BigInt.zero;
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
              Text('Jetton master: ${row.token.master}'),
              Text('From: ${account.address}'),
              Text('To: ${input.recipient}'),
              Text(
                'Amount: '
                '${WalletCore.formatUnits(input.amount, row.token.decimals)} '
                '${row.token.symbol}',
              ),
              Text(
                'Attached TON: ${TonWallet.formatTon(_jettonAttachedNano)} TON',
              ),
              Text(
                'Forward TON: ${TonWallet.formatTon(_jettonForwardNano)} TON',
              ),
              const SizedBox(height: 8),
              const Text(
                'The transfer is sent to your jetton wallet with the TEP-74 '
                'body. The recipient jetton wallet must already be deployed. '
                'A broadcast accepted by the node is not final confirmation.',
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
          'This signs the exact TEP-74 jetton transfer shown. Releasing early '
          'cancels; nothing is signed or sent.',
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
    final info = _info;
    if (info == null ||
        info.balanceNano < _jettonAttachedNano + _feeReserveNano) {
      showError(
        context,
        'The TON balance cannot cover the attached jetton gas amount.',
      );
      return;
    }
    setState(() => _sending = true);
    try {
      final sentAt = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final plan = await service.prepareJettonTransfer(
        from: account,
        token: row.token,
        to: input.recipient,
        amount: input.amount,
        attachedTon: _jettonAttachedNano,
        forwardTonAmount: _jettonForwardNano,
        canSign: () =>
            appState.unlocked &&
            !appState.coldMode &&
            !appState.appLocked &&
            appState.signingSessionGeneration == reviewSession &&
            appState.mnemonic == reviewMnemonic,
      );
      setState(() {
        _lastExternalHash = plan.externalHashHex;
        _lastConfirmed = false;
      });
      final result = await service.broadcastTransfer(plan.message);
      if (!mounted) return;
      showInfo(
        context,
        'Broadcast accepted. External hash: ${result.externalHashHex}',
      );
      final confirmation = await service.waitConfirmed(
        account.address,
        sinceLt: sinceLt,
        sentAt: sentAt,
        expectedExternalHashHex: plan.externalHashHex,
      );
      if (!mounted) return;
      if (confirmation == null) {
        showError(
          context,
          'Not confirmed within 90 seconds. Check the transaction before '
          'retrying.',
        );
      } else {
        setState(() => _lastConfirmed = true);
        showInfo(context, 'Transaction included at lt ${confirmation.lt}.');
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
      throw TonWalletException(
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

  Widget _sendCard(TonAccount? account) => InfoCard(
    key: _sendKey,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Send TON',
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
            labelText: 'Destination TON address',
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
            labelText: 'Amount (TON)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Balance: '
          '${_info == null ? '—' : '${TonWallet.formatTon(_info!.balanceNano)} TON'}'
          ' · fee reserve 0.01 TON',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: account == null || _sending ? null : _sendTon,
          icon: _sending
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.send),
          label: Text(_sending ? 'Sending…' : 'Review and send'),
        ),
        if (_lastExternalHash != null) ...[
          const SizedBox(height: 8),
          SelectableText(
            'Last external hash: $_lastExternalHash',
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
          ),
          Text(
            _lastConfirmed ? 'Included' : 'Confirmation pending or unknown',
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
            'No TON transactions found for this address yet.',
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

  Widget _historyTile(TonHistoryRow row) {
    final icon = switch (row.direction) {
      'in' => Icons.south_west,
      'out' => Icons.north_east,
      _ => Icons.swap_horiz,
    };
    final label = switch (row.direction) {
      'in' => 'Received',
      'out' => row.contractCall ? 'Contract call' : 'Sent',
      _ => 'Other',
    };
    final amount = row.amountNano > BigInt.zero
        ? ' ${TonWallet.formatTon(row.amountNano)} TON'
        : '';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(icon, size: 20),
      title: Text('$label$amount', style: const TextStyle(fontSize: 13)),
      subtitle: Text(
        '${row.hash.substring(0, row.hash.length < 12 ? row.hash.length : 12)}…'
        '${row.counterparty == null ? '' : ' · ${shortAddress(row.counterparty!)}'}'
        ' · ${row.timestamp.toLocal()}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: IconButton(
        tooltip: 'Open in explorer',
        icon: const Icon(Icons.open_in_new, size: 18),
        onPressed: () => launchUrl(
          Uri.parse(_spec.explorerTx(row.hash)),
          mode: LaunchMode.externalApplication,
        ),
      ),
    );
  }

  Widget _privateKeyCard(TonAccount account) => InfoCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Private key backup',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 6),
        Text(
          'Export the 32-byte ed25519 key for ${account.address}. Anyone with '
          'it can spend the TON and jettons on this address. Automatic '
          'clipboard copy is blocked for private keys; select the revealed '
          'text to copy it manually.',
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

  Future<void> _showPrivateKey(TonAccount account) async {
    final understood = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Show TON private key?'),
        content: const Text(
          'This key controls the TON and jettons on this address. Make sure '
          'nobody can see your screen. Never send it to a website, support '
          'agent or anyone else.',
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
        title: const Text('TON private key (hex)'),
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
              const SizedBox(height: 8),
              Text(
                'Select the text to copy it. The wallet does not place '
                'private keys on the clipboard automatically.',
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        actions: [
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
          'TON specifics',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Text(
          'TON uses nine decimals (1 TON = 1,000,000,000 nanoton), ed25519 '
          'keys, wallet v4R2 external messages with seqno and valid_until, '
          'and cells/BOC serialization. Jetton transfers use the TEP-74 body '
          'and require an already-deployed recipient jetton wallet.',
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
        'Node answered in ${probe.latencyMs} ms · masterchain '
        '${probe.blockSeqno}.',
      );
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }
}
