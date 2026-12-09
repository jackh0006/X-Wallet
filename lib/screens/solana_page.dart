import 'dart:async';

import 'package:blockchain_utils/blockchain_utils.dart' show BytesUtils;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../solana/solana_service.dart';
import '../solana/solana_token.dart';
import '../solana/solana_wallet.dart';
import '../wallet_core.dart';
import '../widgets/hold_to_confirm.dart';
import 'common.dart';

enum SolanaSection { all, overview, wallet, send, activity }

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
  SolanaAccount? _account;
  BigInt? _lamports;
  List<SolanaHistoryRow> _history = const [];
  List<SolanaTokenBalance> _tokenBalances = const [];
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
    appState.addListener(_onAppStateChanged);
    _derive();
  }

  @override
  void dispose() {
    appState.removeListener(_onAppStateChanged);
    _service?.dispose();
    _destination.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _onAppStateChanged() {
    if (!mounted) return;
    if (!appState.unlocked || appState.signingSessionGeneration != _session) {
      setState(() {
        _account = null;
        _lamports = null;
        _history = const [];
        _error = 'The wallet session changed. Re-derive this account.';
      });
      return;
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
    if (account == null || service == null || _sending) return;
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
            ],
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
            ...widget.footer,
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
          Text(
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
          const Text(
            'USDT and USDC use SPL token accounts. If the recipient has no '
            'Associated Token Account yet, the wallet creates it in the same '
            'transaction and charges the rent-exempt amount shown at review '
            'in addition to the network fee.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 11.5),
          ),
          const SizedBox(height: 6),
          if (_tokenBalances.isEmpty)
            const Text(
              'No token balances loaded yet.',
              style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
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
                subtitle: Text(
                  row.hasAccount
                      ? 'SPL token account ready'
                      : 'No token account yet',
                  style: const TextStyle(fontSize: 11),
                ),
                trailing: TextButton(
                  onPressed: row.hasAccount ? () => _sendToken(row) : null,
                  child: const Text('Send'),
                ),
              ),
        ],
      ),
    );
  }

  Future<void> _sendToken(SolanaTokenBalance row) async {
    final account = _account;
    final service = _service;
    if (account == null || service == null || _sending) return;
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
                    const Text(
                      'If the recipient has no Associated Token Account, one '
                      'is created in the same transaction. The rent-exempt '
                      'amount is charged in addition to the network fee.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF6E6E6E),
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
          style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: account == null || _sending ? null : _send,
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
          const Text(
            'No transactions found for this address yet.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12.5),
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
            style: const TextStyle(fontSize: 12, color: Color(0xFF6E6E6E)),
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
          style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 12.5),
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
