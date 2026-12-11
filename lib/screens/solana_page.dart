import 'dart:async';

import 'package:blockchain_utils/blockchain_utils.dart' show BytesUtils;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../price_service.dart';
import '../solana/jupiter_swap.dart';
import '../solana/solana_service.dart';
import '../solana/solana_token.dart';
import '../solana/solana_versioned_tx.dart';
import '../solana/solana_wallet.dart';
import '../wallet_core.dart';
import '../widgets/hold_to_confirm.dart';
import 'common.dart';

enum SolanaSection { all, overview, wallet, send, activity, swap }

class SolanaPage extends StatefulWidget {
  const SolanaPage({
    super.key,
    this.initialNetwork = SolanaNetwork.mainnet,
    this.embedded = false,
    this.section = SolanaSection.all,
    this.footer = const [],
  });

  final SolanaNetwork initialNetwork;
  final bool embedded;
  final SolanaSection section;
  final List<Widget> footer;

  @override
  State<SolanaPage> createState() => _SolanaPageState();
}

class _SolanaPageState extends State<SolanaPage> {
  late SolanaNetwork _network;
  final _destination = TextEditingController();
  final _amount = TextEditingController();
  final _sendKey = GlobalKey();
  SolanaService? _service;
  JupiterSwapService? _jupiter;
  SolanaAccount? _account;
  BigInt? _lamports;
  List<SolanaHistoryRow> _history = const [];
  List<SolanaTokenBalance> _tokenBalances = const [];
  final _swapAmount = TextEditingController();
  final _swapSlippage = TextEditingController(text: '0.5');
  String _swapFromMint = solanaSolMint;
  String _swapToMint = defaultSolanaTokens.first.mint;
  JupiterQuote? _swapQuote;
  int? _swapFromDecimals;
  int? _swapToDecimals;
  bool _swapBusy = false;
  String? _swapError;
  bool _loading = false;
  bool _sending = false;
  String? _error;
  String? _lastSignature;
  bool _lastConfirmed = false;
  int _session = 0;

  SolanaNetworkSpec get _spec =>
      appState.effectiveSolanaNetwork(SolanaNetworks.spec(_network));

  bool get _showOverview =>
      widget.section == SolanaSection.all ||
      widget.section == SolanaSection.overview ||
      widget.section == SolanaSection.wallet;
  bool get _showSend =>
      widget.section == SolanaSection.all ||
      widget.section == SolanaSection.send;
  bool get _showActivity =>
      widget.section == SolanaSection.all ||
      widget.section == SolanaSection.activity ||
      widget.section == SolanaSection.wallet;

  @override
  void initState() {
    super.initState();
    _network = widget.initialNetwork;
    _service = SolanaService(
      network: _spec,
      killSwitch: () => appState.networkKillSwitch,
    );
    _jupiter = JupiterSwapService(killSwitch: () => appState.networkKillSwitch);
    appState.addListener(_onAppStateChanged);
    _derive();
  }

  @override
  void dispose() {
    appState.removeListener(_onAppStateChanged);
    _service?.dispose();
    _jupiter?.dispose();
    _destination.dispose();
    _amount.dispose();
    _swapAmount.dispose();
    _swapSlippage.dispose();
    super.dispose();
  }

  void _onAppStateChanged() {
    if (!mounted) return;
    if (!appState.unlocked || appState.signingSessionGeneration != _session) {
      setState(() {
        _account = null;
        _lamports = null;
        _history = const [];
        _swapQuote = null;
        _swapError = null;
        _swapBusy = false;
        _error = 'The wallet session changed. Re-derive this account.';
      });
      return;
    }
    final quote = _swapQuote;
    if (quote != null &&
        (_tokenByMint(quote.inputMint) == null ||
            _tokenByMint(quote.outputMint) == null)) {
      _swapQuote = null;
      _swapError = null;
      _swapFromDecimals = null;
      _swapToDecimals = null;
    }
    setState(() {});
  }

  void _derive() {
    final phrase = appState.mnemonic;
    final imported = appState.privateKey;
    if ((phrase == null || phrase.isEmpty) && imported == null) {
      setState(
        () => _error = 'Unlock a wallet with a recovery phrase or an imported ed25519 key.',
      );
      return;
    }
    try {
      final account = (phrase != null && phrase.isNotEmpty)
          ? SolanaWallet.derive(phrase: phrase, network: _spec)
          : SolanaWallet.fromPrivateKeyBytes(
              privateKey: imported!.privateKey,
              network: _spec,
            );
      _session = appState.signingSessionGeneration;
      setState(() {
        _account = account;
        _lamports = null;
        _history = const [];
        _swapQuote = null;
        _swapError = null;
        _swapBusy = false;
        _error = null;
        _lastSignature = null;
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
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        service.balance(account.address),
        service.history(account.address),
        service.tokenBalances(account.address, appState.solanaTokens),
      ]);
      if (!mounted) return;
      setState(() {
        _lamports = results[0] as BigInt;
        _history = results[1] as List<SolanaHistoryRow>;
        _tokenBalances = results[2] as List<SolanaTokenBalance>;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<void> _send() async {
    final account = _account;
    final service = _service;
    if (account == null || service == null || _sending || _swapBusy) return;
    BigInt amount;
    try {
      amount = SolanaWallet.parseSol(_amount.text);
    } catch (error) {
      showError(context, error);
      return;
    }
    if (amount <= BigInt.zero) {
      showError(context, 'Enter an amount above zero.');
      return;
    }
    final destination = _destination.text.trim();
    if (!SolanaWallet.isValidAddress(destination)) {
      showError(context, 'Enter a valid Solana address.');
      return;
    }
    const fee = 5000;
    final balance = _lamports;
    if (balance != null && amount + BigInt.from(fee) > balance) {
      showError(context, 'Amount plus the network fee exceeds the balance.');
      return;
    }
    final reviewSession = appState.signingSessionGeneration;
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Review Solana transfer'),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_spec.name} · ${_spec.isTestnet ? 'DEVNET' : 'MAINNET'}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text('From: ${account.address}'),
              Text('To: $destination'),
              Text('Amount: ${SolanaWallet.formatSol(amount)} SOL'),
              const Text('Network fee: 0.000005 SOL'),
              const SizedBox(height: 8),
              const Text(
                'The transaction is signed locally and broadcast as base64. '
                'A signature is not final confirmation.',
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
          'This signs the exact Solana transfer shown. Releasing early cancels; '
          'nothing is signed or sent.',
    );
    if (!held || !mounted) return;
    if (reviewSession != appState.signingSessionGeneration) {
      showError(context, 'The wallet session changed. Nothing was sent.');
      return;
    }
    setState(() => _sending = true);
    try {
      final blockhash = await service.latestBlockhash();
      final plan = SolanaWallet.buildTransfer(
        from: account,
        to: destination,
        lamports: amount,
        blockhash: blockhash,
      );
      final signature = await service.sendTransfer(plan);
      if (!mounted) return;
      setState(() {
        _lastSignature = signature;
        _lastConfirmed = false;
      });
      showInfo(context, 'Broadcast accepted. Signature: $signature');
      final confirmed = await service.waitConfirmed(signature);
      if (!mounted) return;
      setState(() => _lastConfirmed = confirmed);
      if (!confirmed) {
        showError(
          context,
          'Not confirmed within 90 seconds. Check the signature before retrying.',
        );
      }
      _amount.clear();
      _destination.clear();
      await _refresh();
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
            if (widget.section == SolanaSection.swap && account != null)
              _swapCard(account),
            if (widget.section == SolanaSection.swap && account == null)
              const InfoCard(child: Text('Unlock a wallet to use swaps.')),
            if (_showOverview) ...widget.footer,
            if (_showOverview) const SizedBox(height: 14),
            if (_error != null) ...[
              InfoCard(
                child: Text(
                  _error!,
                  style: const TextStyle(color: Color(0xFFEF5350)),
                ),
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
          ],
        ),
      ),
    );
    if (!widget.embedded) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Solana'),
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

  Widget _heroCard(SolanaAccount? account) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF9945FF), Color(0xFF14F195)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Image.asset(
                'assets/tokens/sol.png',
                width: 40,
                height: 40,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.bolt, color: Colors.white, size: 34),
              ),
              const SizedBox(width: 10),
              const Text(
                'Solana',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Text(
                _spec.isTestnet ? 'DEVNET' : 'MAINNET',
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
              _loading && _lamports == null
                  ? 'Loading…'
                  : _lamports == null
                  ? '—'
                  : '${SolanaWallet.formatSol(_lamports!)} SOL',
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
            raw: _lamports,
            decimals: 9,
            symbol: _spec.nativeSymbol,
            testnet: _spec.isTestnet,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 13,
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
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Tokens',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            'USDT and USDC use SPL token accounts. If the recipient has no '
            'Associated Token Account yet, the wallet creates it in the same '
            'transaction and charges the rent-exempt amount shown at review '
            'in addition to the network fee.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11.5,
            ),
          ),
          const SizedBox(height: 6),
          if (_tokenBalances.isEmpty)
            Text(
              'No token balances loaded yet.',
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
                  child: Image.asset(
                    row.token.logoAsset ?? 'assets/tokens/sol.png',
                    width: 30,
                    height: 30,
                    errorBuilder: (_, _, _) => const Icon(Icons.paid, size: 26),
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
                      row.hasAccount
                          ? 'SPL token account ready'
                          : 'No token account yet',
                      style: const TextStyle(fontSize: 11),
                    ),
                    if (appState.showUsd && !_spec.isTestnet)
                      if (knownSolanaPriceSymbol(row.token) case final symbol?)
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
                  onPressed: row.hasAccount && !_sending && !_swapBusy
                      ? () => _sendToken(row)
                      : null,
                  child: const Text('Send'),
                ),
              ),
        ],
      ),
    );
  }

  Widget _swapCard(SolanaAccount account) {
    if (_spec.isTestnet) {
      return InfoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Swap tokens',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'Jupiter swaps are available on Solana mainnet only. Switch the '
              'workspace to Solana mainnet to use the aggregator. This wallet '
              'does not invent a devnet rate.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ],
        ),
      );
    }
    final tokens = _swapTokens;
    if (tokens.length < 2) {
      return InfoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Swap tokens',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'Add an SPL token in Settings before swapping. SOL alone cannot '
              'form a swap pair.',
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
    final fromDecimals = _displayDecimalsFor(from);
    final fromBalance = _tokenBalanceFor(from.mint);
    final quote = _swapQuote;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Swap tokens',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            'Quotes and routes come from Jupiter. The wallet never invents a '
            'rate. Jupiter may route through intermediate tokens; the minimum '
            'received is enforced by the transaction slippage threshold.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11.5,
            ),
          ),
          const SizedBox(height: 10),
          SwapAssetPicker(
            key: ValueKey('sol-swap-from-${from.mint}'),
            initialValue: from.mint,
            decoration: const InputDecoration(
              labelText: 'Pay',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final token in tokens)
                DropdownMenuItem(
                  value: token.mint,
                  child: Text('${token.symbol} · ${token.name}'),
                ),
            ],
            onChanged: _swapBusy
                ? null
                : (value) {
                    if (value == null) return;
                    setState(() {
                      _swapFromMint = value;
                      _swapQuote = null;
                      _swapError = null;
                      _swapFromDecimals = null;
                      _swapToDecimals = null;
                    });
                  },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _swapAmount,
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
              onPressed: _swapBusy
                  ? null
                  : () {
                      final oldFrom = _swapFrom.mint;
                      final oldTo = _swapTo.mint;
                      setState(() {
                        _swapFromMint = oldTo;
                        _swapToMint = oldFrom;
                        _swapQuote = null;
                        _swapError = null;
                        _swapFromDecimals = null;
                        _swapToDecimals = null;
                      });
                    },
              icon: const Icon(Icons.swap_vert, size: 20),
            ),
          ),
          SwapAssetPicker(
            key: ValueKey('sol-swap-to-${to.mint}'),
            initialValue: to.mint,
            decoration: const InputDecoration(
              labelText: 'Receive',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final token in tokens)
                DropdownMenuItem(
                  value: token.mint,
                  child: Text('${token.symbol} · ${token.name}'),
                ),
            ],
            onChanged: _swapBusy
                ? null
                : (value) {
                    if (value == null) return;
                    setState(() {
                      _swapToMint = value;
                      _swapQuote = null;
                      _swapError = null;
                      _swapFromDecimals = null;
                      _swapToDecimals = null;
                    });
                  },
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _swapSlippage,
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
                  '${WalletCore.formatUnits(fromBalance, fromDecimals)} '
                  '${from.symbol}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              TextButton(
                onPressed: _swapBusy
                    ? null
                    : () {
                        var maxAmount = fromBalance;
                        if (from.mint == solanaSolMint) {
                          final fee = BigInt.from(
                            SolanaWallet.transactionFeeLamports,
                          );
                          maxAmount = maxAmount > fee
                              ? maxAmount - fee
                              : BigInt.zero;
                        }
                        _swapAmount.text = WalletCore.formatUnits(
                          maxAmount,
                          fromDecimals,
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
            _swapQuoteDetails(quote, from, to),
          ],
          const SizedBox(height: 8),
          Text(
            'Network fee is at least 0.000005 SOL; Jupiter may add a priority '
            'fee. Output ATA rent and temporary wrapped-SOL rent are checked '
            'at review. A signature is not final confirmation.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget _swapQuoteDetails(
    JupiterQuote quote,
    SolanaToken from,
    SolanaToken to,
  ) {
    final fromDecimals = _swapFromDecimals ?? from.decimals;
    final toDecimals = _swapToDecimals ?? to.decimals;
    final impactPercent = quote.priceImpact * 100;
    final impactColor = impactPercent >= 5
        ? Colors.redAccent
        : impactPercent >= 1
        ? Colors.orange
        : Theme.of(context).colorScheme.onSurfaceVariant;
    final host = Uri.tryParse(quote.endpoint)?.host ?? quote.endpoint;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _swapKv(
            'You pay',
            _formatSwapAmount(quote.inAmount, fromDecimals, from.symbol),
          ),
          _swapKv(
            'Quoted receive',
            _formatSwapAmount(quote.outAmount, toDecimals, to.symbol),
          ),
          _swapKv(
            'Minimum received',
            _formatSwapAmount(quote.minimumReceived, toDecimals, to.symbol),
          ),
          _swapKv(
            'Slippage',
            '${(quote.slippageBps / 100).toStringAsFixed(2)}%',
          ),
          _swapKv(
            'Price impact',
            '${impactPercent.toStringAsFixed(4)}%',
            valueColor: impactColor,
          ),
          _swapKv('Route', quote.routePlan.map((hop) => hop.label).join(' → ')),
          _swapKv('Jupiter quote host', host),
          if (quote.contextSlot != null)
            _swapKv('Quote slot', '${quote.contextSlot}'),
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
          width: 150,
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

  List<SolanaToken> get _swapTokens {
    final tokens = <SolanaToken>[solanaSolToken];
    final seen = <String>{solanaSolMint};
    for (final token in appState.solanaTokens) {
      if (seen.add(token.mint)) tokens.add(token);
    }
    return tokens;
  }

  SolanaToken? _tokenByMint(String mint) {
    for (final token in _swapTokens) {
      if (token.mint == mint) return token;
    }
    return null;
  }

  SolanaToken get _swapFrom => _tokenByMint(_swapFromMint) ?? solanaSolToken;

  SolanaToken get _swapTo {
    final tokens = _swapTokens;
    final from = _swapFrom;
    final selected = _tokenByMint(_swapToMint);
    if (selected != null && selected.mint != from.mint) return selected;
    for (final token in tokens) {
      if (token.mint != from.mint) return token;
    }
    return from;
  }

  BigInt _tokenBalanceFor(String mint) {
    if (mint == solanaSolMint) return _lamports ?? BigInt.zero;
    for (final row in _tokenBalances) {
      if (row.token.mint == mint) return row.amount;
    }
    return BigInt.zero;
  }

  int _displayDecimalsFor(SolanaToken token) {
    if (token.mint == solanaSolMint) return 9;
    if (_swapQuote?.inputMint == token.mint && _swapFromDecimals != null) {
      return _swapFromDecimals!;
    }
    if (_swapQuote?.outputMint == token.mint && _swapToDecimals != null) {
      return _swapToDecimals!;
    }
    return token.decimals;
  }

  String _formatSwapAmount(BigInt amount, int decimals, String symbol) =>
      '${WalletCore.formatUnits(amount, decimals)} $symbol';

  void _clearSwapQuote() {
    if (_swapQuote == null && _swapError == null) return;
    setState(() {
      _swapQuote = null;
      _swapError = null;
      _swapFromDecimals = null;
      _swapToDecimals = null;
    });
  }

  int _swapSlippageBps() {
    final text = _swapSlippage.text.trim();
    if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text)) {
      throw const SolanaWalletException(
        'Slippage must be a percentage with at most two decimal places.',
      );
    }
    final percent = double.tryParse(text);
    if (percent == null || percent.isNaN || percent < 0 || percent > 100) {
      throw const SolanaWalletException(
        'Slippage must be between 0% and 100%.',
      );
    }
    final bps = (percent * 100).round();
    if (bps < 0 || bps > 10000) {
      throw const SolanaWalletException(
        'Slippage must be between 0% and 100%.',
      );
    }
    return bps;
  }

  Future<int> _resolveSwapDecimals(SolanaToken token) async {
    if (token.mint == solanaSolMint) return 9;
    final service = _service;
    if (service == null) {
      throw const SolanaWalletException('Solana RPC is not ready.');
    }
    return service.mintDecimals(token.mint);
  }

  Future<void> _getSwapQuote() async {
    final account = _account;
    final jupiter = _jupiter;
    if (account == null || jupiter == null || _swapBusy || _sending) return;
    setState(() {
      _swapBusy = true;
      _swapError = null;
      _swapQuote = null;
    });
    try {
      final from = _swapFrom;
      final to = _swapTo;
      if (from.mint == to.mint) {
        throw const SolanaWalletException(
          'Choose two different Solana assets to swap.',
        );
      }
      final fromDecimals = await _resolveSwapDecimals(from);
      final toDecimals = await _resolveSwapDecimals(to);
      final amount = _parseTokenAmount(_swapAmount.text, fromDecimals);
      if (amount <= BigInt.zero) {
        throw const SolanaWalletException('Enter an amount above zero.');
      }
      final balance = _tokenBalanceFor(from.mint);
      if (balance < amount) {
        throw SolanaWalletException(
          'Insufficient ${from.symbol} balance for this swap.',
        );
      }
      if (from.mint == solanaSolMint &&
          balance < amount + BigInt.from(SolanaWallet.transactionFeeLamports)) {
        throw const SolanaWalletException(
          'SOL balance cannot cover the swap amount and the network fee.',
        );
      }
      final slippageBps = _swapSlippageBps();
      final quote = await jupiter.quote(
        inputMint: from.mint,
        outputMint: to.mint,
        amount: amount,
        slippageBps: slippageBps,
      );
      if (!mounted) return;
      setState(() {
        _swapQuote = quote;
        _swapFromDecimals = fromDecimals;
        _swapToDecimals = toDecimals;
        _swapError = null;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _swapError = '$error');
      }
    } finally {
      if (mounted) setState(() => _swapBusy = false);
    }
  }

  Future<void> _executeSwap() async {
    final quote = _swapQuote;
    final account = _account;
    final service = _service;
    final jupiter = _jupiter;
    if (quote == null ||
        account == null ||
        service == null ||
        jupiter == null ||
        _swapBusy ||
        _sending) {
      return;
    }
    final from = _tokenByMint(quote.inputMint);
    final to = _tokenByMint(quote.outputMint);
    if (from == null || to == null) {
      showError(context, 'The selected swap token is no longer configured.');
      return;
    }
    setState(() {
      _swapBusy = true;
      _swapError = null;
    });
    try {
      final fromDecimals =
          _swapFromDecimals ?? await _resolveSwapDecimals(from);
      final toDecimals = _swapToDecimals ?? await _resolveSwapDecimals(to);
      final fresh = await jupiter.quote(
        inputMint: quote.inputMint,
        outputMint: quote.outputMint,
        amount: quote.inAmount,
        slippageBps: quote.slippageBps,
      );
      if (!mounted) return;
      setState(() {
        _swapQuote = fresh;
        _swapFromDecimals = fromDecimals;
        _swapToDecimals = toDecimals;
      });
      final inputBalance = _tokenBalanceFor(fresh.inputMint);
      if (fresh.inputMint == solanaSolMint) {
        if ((_lamports ?? BigInt.zero) < fresh.inAmount) {
          throw const SolanaWalletException(
            'Insufficient SOL balance for this swap.',
          );
        }
      } else if (inputBalance < fresh.inAmount) {
        throw SolanaWalletException(
          'Insufficient ${from.symbol} balance for this swap.',
        );
      }
      final plan = await jupiter.swap(
        quote: fresh,
        userPublicKey: account.address,
      );
      final tx = SolanaVersionedTransaction.parse(plan.base64Transaction);
      if (tx.version != 0) {
        throw const SolanaWalletException(
          'Jupiter returned an unsupported transaction version.',
        );
      }
      if (tx.feePayerAddress != account.address) {
        throw const SolanaWalletException(
          'Jupiter transaction fee payer is not this wallet.',
        );
      }
      if (tx.signatureCount != 1 || tx.header.requiredSignatures != 1) {
        throw const SolanaWalletException(
          'Jupiter transaction does not have exactly one required signature.',
        );
      }
      if (!tx.isUnsigned) {
        throw const SolanaWalletException(
          'Jupiter transaction is already signed; refusing to sign again.',
        );
      }
      if (tx.instructions.isEmpty) {
        throw const SolanaWalletException(
          'Jupiter transaction has no instructions.',
        );
      }

      final baseFee = BigInt.from(SolanaWallet.transactionFeeLamports);
      final priority = BigInt.from(plan.prioritizationFeeLamports ?? 0);
      BigInt outputAtaRent = BigInt.zero;
      if (fresh.outputMint != solanaSolMint) {
        final ata = SolanaWallet.associatedTokenAddress(
          owner: account.address,
          mint: fresh.outputMint,
        ).address;
        if (!await service.accountExists(ata)) {
          outputAtaRent = await service.minimumBalanceForRentExemption(165);
        }
      }
      BigInt tempWsolRent = BigInt.zero;
      if (fresh.inputMint == solanaSolMint) {
        tempWsolRent = await service.minimumBalanceForRentExemption(165);
      }
      final inputSol = fresh.inputMint == solanaSolMint
          ? fresh.inAmount
          : BigInt.zero;
      final totalSol =
          inputSol + baseFee + priority + outputAtaRent + tempWsolRent;
      final solBalance = _lamports ?? BigInt.zero;
      if (solBalance < totalSol) {
        throw SolanaWalletException(
          'SOL balance cannot cover the amount, network fee, priority fee and '
          'rent (${SolanaWallet.formatSol(totalSol)} SOL required).',
        );
      }

      if (!mounted) return;
      final reviewSession = appState.signingSessionGeneration;
      final reviewMnemonic = appState.mnemonic;
      final host = Uri.tryParse(plan.endpoint)?.host ?? plan.endpoint;
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Review Jupiter swap'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_spec.name} · ${_spec.isTestnet ? 'DEVNET' : 'MAINNET'}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'You pay: '
                    '${_formatSwapAmount(fresh.inAmount, fromDecimals, from.symbol)}',
                  ),
                  Text(
                    'Quoted receive: '
                    '${_formatSwapAmount(fresh.outAmount, toDecimals, to.symbol)}',
                  ),
                  Text(
                    'Minimum received: '
                    '${_formatSwapAmount(fresh.minimumReceived, toDecimals, to.symbol)}',
                  ),
                  Text(
                    'Slippage: ${(fresh.slippageBps / 100).toStringAsFixed(2)}%',
                  ),
                  Text(
                    'Price impact: '
                    '${(fresh.priceImpact * 100).toStringAsFixed(4)}%',
                  ),
                  Text(
                    'Route: '
                    '${fresh.routePlan.map((hop) => hop.label).join(' → ')}',
                  ),
                  Text('Jupiter host: $host'),
                  const SizedBox(height: 8),
                  Text('Fee payer: ${tx.feePayerAddress}'),
                  Text(
                    'Transaction: v${tx.version}, '
                    '${tx.signatureCount} signature, unsigned: '
                    '${tx.isUnsigned ? 'yes' : 'no'}',
                  ),
                  Text(
                    'Static keys: ${tx.staticAccountKeys.length} · '
                    'instructions: ${tx.instructions.length} · '
                    'address lookups: ${tx.addressTableLookups.length}',
                  ),
                  if (plan.lastValidBlockHeight != null)
                    Text(
                      'Last valid block height: ${plan.lastValidBlockHeight}',
                    ),
                  Text(
                    'Base network fee: ${SolanaWallet.formatSol(baseFee)} SOL',
                  ),
                  Text(
                    'Jupiter priority fee: ${SolanaWallet.formatSol(priority)} SOL',
                  ),
                  if (outputAtaRent > BigInt.zero)
                    Text(
                      'Output ATA rent: '
                      '${SolanaWallet.formatSol(outputAtaRent)} SOL',
                    ),
                  if (tempWsolRent > BigInt.zero)
                    Text(
                      'Temporary wrapped-SOL rent (returned): '
                      '${SolanaWallet.formatSol(tempWsolRent)} SOL',
                    ),
                  Text(
                    'Total SOL required: '
                    '${SolanaWallet.formatSol(totalSol)} SOL',
                  ),
                  Text(
                    'SOL balance: ${SolanaWallet.formatSol(solBalance)} SOL',
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Jupiter may route through intermediate tokens. The quote '
                    'can change, but the minimum received is enforced by the '
                    'transaction slippage threshold. The wallet signs the exact '
                    'v0 message locally; a signature is not final confirmation. '
                    'If the blockhash expires, cancel and request a new quote.',
                    style: TextStyle(fontSize: 12),
                  ),
                  if (fresh.priceImpact >= 0.01) ...[
                    const SizedBox(height: 8),
                    Text(
                      'High price impact: '
                      '${(fresh.priceImpact * 100).toStringAsFixed(4)}%. '
                      'Review the route and amount before signing.',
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
      if (approved != true || !mounted) return;
      final held = await showHoldToConfirm(
        context,
        title: 'Sign and broadcast Jupiter swap?',
        message:
            'This signs exactly the Solana v0 transaction shown. Releasing '
            'early cancels; nothing is signed or sent.',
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
      final signed = tx.signForFeePayer(account: account);
      final signature = await service.sendRawTransaction(
        signed.base64Transaction,
      );
      if (signature != signed.signature) {
        throw StateError(
          'The Solana RPC returned signature $signature but the locally '
          'signed transaction is ${signed.signature}. Verify the transaction '
          'in an explorer before retrying.',
        );
      }
      if (!mounted) return;
      setState(() {
        _lastSignature = signature;
        _lastConfirmed = false;
      });
      showInfo(
        context,
        'Jupiter swap broadcast accepted. Signature: $signature',
      );
      final confirmed = await service.waitConfirmed(signature);
      if (!mounted) return;
      setState(() => _lastConfirmed = confirmed);
      if (!confirmed) {
        showError(
          context,
          'Not confirmed within 90 seconds. Check the signature before retrying.',
        );
      } else {
        showInfo(context, 'Jupiter swap confirmed. Signature: $signature');
      }
      _swapAmount.clear();
      setState(() {
        _swapQuote = null;
        _swapError = null;
        _swapFromDecimals = null;
        _swapToDecimals = null;
      });
      await _refresh();
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _swapBusy = false);
    }
  }

  Future<void> _sendToken(SolanaTokenBalance row) async {
    final account = _account;
    final service = _service;
    if (account == null || service == null || _sending || _swapBusy) return;
    final to = TextEditingController();
    final amount = TextEditingController();
    String? inputError;
    final input =
        await showDialog<
          ({
            String recipient,
            BigInt amount,
            String ata,
            bool createAta,
            BigInt rentLamports,
          })
        >(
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
                    TextField(
                      controller: to,
                      decoration: const InputDecoration(
                        labelText: 'Recipient Solana address',
                        border: OutlineInputBorder(),
                      ),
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
                      'If the recipient has no Associated Token Account, one '
                      'is created in the same transaction. The rent-exempt '
                      'amount is charged in addition to the network fee.',
                      style: TextStyle(
                        fontSize: 11.5,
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
                  onPressed: () async {
                    final recipient = to.text.trim();
                    if (!SolanaWallet.isValidAddress(recipient)) {
                      setDialogState(
                        () => inputError = 'Enter a valid Solana address.',
                      );
                      return;
                    }
                    BigInt raw;
                    try {
                      raw = _parseTokenAmount(amount.text, row.token.decimals);
                    } catch (e) {
                      setDialogState(() => inputError = '$e');
                      return;
                    }
                    if (raw <= BigInt.zero) {
                      setDialogState(
                        () => inputError = 'Enter an amount above zero.',
                      );
                      return;
                    }
                    if (raw > row.amount) {
                      setDialogState(
                        () => inputError =
                            'Amount exceeds the loaded token balance.',
                      );
                      return;
                    }
                    late final String ata;
                    late final bool createAta;
                    BigInt rent = BigInt.zero;
                    try {
                      ata = SolanaWallet.associatedTokenAddress(
                        owner: recipient,
                        mint: row.token.mint,
                      ).address;
                      createAta = !(await service.accountExists(ata));
                      if (createAta) {
                        rent = await service.minimumBalanceForRentExemption(
                          165,
                        );
                      }
                    } catch (e) {
                      if (dialogContext.mounted) {
                        setDialogState(
                          () =>
                              inputError = 'Could not check the token ATA: $e',
                        );
                      }
                      return;
                    }
                    if (!dialogContext.mounted) return;
                    final solBalance = _lamports;
                    final cost = SolanaWallet.tokenSendSolCost(
                      rentLamports: rent,
                      createAta: createAta,
                    );
                    if (solBalance == null ||
                        !SolanaWallet.canPayTokenSend(
                          solBalance: solBalance,
                          rentLamports: rent,
                          createAta: createAta,
                        )) {
                      setDialogState(
                        () => inputError =
                            'SOL balance cannot cover the network fee and ATA '
                            'rent (${SolanaWallet.formatSol(cost)} SOL).',
                      );
                      return;
                    }
                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext, (
                        recipient: recipient,
                        amount: raw,
                        ata: ata,
                        createAta: createAta,
                        rentLamports: rent,
                      ));
                    }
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
    final feeLamports = BigInt.from(SolanaWallet.transactionFeeLamports);
    final totalSol = SolanaWallet.tokenSendSolCost(
      rentLamports: input.rentLamports,
      createAta: input.createAta,
    );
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
                '${_spec.name} · ${_spec.isTestnet ? 'DEVNET' : 'MAINNET'}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text('Token: ${row.token.symbol} · ${row.token.name}'),
              Text('From: ${account.address}'),
              Text('To: ${input.recipient}'),
              Text('Destination ATA: ${input.ata}'),
              Text(
                'Amount: '
                '${WalletCore.formatUnits(input.amount, row.token.decimals)} '
                '${row.token.symbol}',
              ),
              Text(
                input.createAta
                    ? 'The recipient ATA does not exist and will be created in '
                          'the same transaction.'
                    : 'The recipient ATA already exists; no rent is charged.',
              ),
              Text('Network fee: ${SolanaWallet.formatSol(feeLamports)} SOL'),
              Text(
                'ATA rent: ${SolanaWallet.formatSol(input.rentLamports)} SOL',
              ),
              Text('Total SOL cost: ${SolanaWallet.formatSol(totalSol)} SOL'),
              Text(
                'SOL balance: '
                '${_lamports == null ? '—' : '${SolanaWallet.formatSol(_lamports!)} SOL'}',
              ),
              const SizedBox(height: 8),
              const Text(
                'The transaction signs locally and is broadcast as a legacy '
                'Solana message. A signature is not final confirmation.',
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
      message: input.createAta
          ? 'This signs the exact SPL ATA creation and transfer shown. '
                'Releasing early cancels; nothing is signed or sent.'
          : 'This signs the exact SPL transfer shown. Releasing early '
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
    setState(() => _sending = true);
    try {
      final blockhash = await service.latestBlockhash();
      final plan = SolanaWallet.buildTokenTransfer(
        from: account,
        sourceTokenAccount: row.tokenAccount,
        destinationTokenAccount: input.ata,
        destinationOwner: input.recipient,
        mint: row.token.mint,
        amount: input.amount,
        blockhash: blockhash,
        createDestinationAta: input.createAta,
      );
      final signature = await service.sendTransfer(plan);
      if (!mounted) return;
      showInfo(
        context,
        'Broadcast accepted${plan.createdAta ? ' (ATA create + transfer)' : ''}. '
        'Signature: $signature',
      );
      final confirmed = await service.waitConfirmed(signature);
      if (!mounted) return;
      if (!confirmed) {
        showError(
          context,
          'Not confirmed within 90 seconds. Check the signature before retrying.',
        );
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
      throw const SolanaWalletException('Invalid token amount.');
    }
    final parts = text.split('.');
    final fraction = parts.length == 1
        ? ''
        : parts[1].padRight(decimals, '0').substring(0, decimals);
    return BigInt.parse(parts[0]) * BigInt.from(10).pow(decimals) +
        BigInt.parse(fraction.isEmpty ? '0' : fraction);
  }

  Widget _sendCard(SolanaAccount? account) => InfoCard(
    key: _sendKey,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Send SOL',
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
            labelText: 'Destination Solana address',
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
            labelText: 'Amount (SOL)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Balance: '
          '${_lamports == null ? '—' : '${SolanaWallet.formatSol(_lamports!)} SOL'}'
          ' · network fee 0.000005 SOL',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: account == null || _sending || _swapBusy ? null : _send,
          icon: const Icon(Icons.send),
          label: Text(_sending ? 'Sending…' : 'Review and send'),
        ),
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
            IconButton(
              tooltip: 'Refresh activity',
              onPressed: _refresh,
              icon: const Icon(Icons.refresh, size: 18),
            ),
          ],
        ),
        if (_history.isEmpty)
          Text(
            'No transactions found for this address yet.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12.5,
            ),
          )
        else
          for (final row in _history)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(
                row.failed ? Icons.error_outline : Icons.check_circle_outline,
                color: row.failed ? Colors.redAccent : Colors.green,
                size: 20,
              ),
              title: Text(
                '${row.signature.substring(0, 12)}…',
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
              subtitle: Text(
                '${row.failed ? 'Failed' : 'Confirmed'} · slot ${row.slot}'
                '${row.blockTime == null ? '' : ' · ${row.blockTime!.toLocal()}'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                tooltip: 'Open in explorer',
                icon: const Icon(Icons.open_in_new, size: 18),
                onPressed: () => launchUrl(
                  Uri.parse(_spec.explorerTx(row.signature)),
                  mode: LaunchMode.externalApplication,
                ),
              ),
            ),
        if (_lastSignature != null) ...[
          const SizedBox(height: 8),
          Text(
            'Last transaction: ${_lastConfirmed ? 'confirmed' : 'pending'}',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    ),
  );

  Widget _privateKeyCard(SolanaAccount account) => InfoCard(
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
          'it can spend the funds.',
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

  Future<void> _showPrivateKey(SolanaAccount account) async {
    final understood = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Show Solana private key?'),
        content: const Text(
          'This key controls the SOL and tokens on this address. Make sure '
          'nobody can see your screen. Never send it to anyone.',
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
        title: const Text('Solana private key (hex)'),
        content: SizedBox(
          width: 520,
          child: SelectableText(
            hex,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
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
}
