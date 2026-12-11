import 'dart:async';

import 'package:blockchain_utils/blockchain_utils.dart' show BytesUtils;
import 'package:flutter/material.dart';

import '../app_state.dart';
import '../price_service.dart';
import '../wallet_core.dart';
import '../xrp/xrp_service.dart';
import '../xrp/xrp_wallet.dart';
import '../widgets/hold_to_confirm.dart';
import 'common.dart';
import 'xrp_assets_dex_panel.dart';

/// Native XRP Ledger wallet. XRP is not an EVM chain: it has account
/// sequences, reserves, drops and a native DEX, so it has its own page and
/// signing path rather than being forced through the EVM screens.
/// Which part of the native XRP wallet a tab should show. The standalone page
/// shows all sections; the Shell embeds one section per tab.
enum XrpSection { all, overview, wallet, send, activity, swap }

class XrpPage extends StatefulWidget {
  const XrpPage({
    super.key,
    this.initialNetwork = XrpNetwork.mainnet,
    this.embedded = false,
    this.section = XrpSection.all,
    this.footer = const [],
  });

  final XrpNetwork initialNetwork;
  final bool embedded;
  final XrpSection section;

  /// Extra cards the Wallet tab appends after the native sections (saved
  /// wallets, private-key backup). Kept inside the same scroll view.
  final List<Widget> footer;

  @override
  State<XrpPage> createState() => _XrpPageState();
}

class _XrpPageState extends State<XrpPage> {
  late XrpNetwork _network;
  final _passphrase = TextEditingController();
  final _destination = TextEditingController();
  final _destinationTag = TextEditingController();
  final _sendKey = GlobalKey();
  final _amount = TextEditingController();
  XrpService? _service;
  XrpAccount? _account;
  XrpAccountInfo? _info;
  XrpFees? _fees;
  List<XrpHistoryRow> _history = const [];
  bool _loading = false;
  bool _sending = false;
  String? _error;
  String? _lastHash;
  int _accountGeneration = 0;
  String? _derivedMnemonic;
  int _derivedSession = 0;
  bool _importedKey = false;

  XrpNetworkSpec get _spec =>
      appState.effectiveXrpNetwork(XrpNetworks.spec(_network));

  bool get _showOverview =>
      widget.section == XrpSection.all || widget.section == XrpSection.overview;
  bool get _showSend =>
      widget.section == XrpSection.all || widget.section == XrpSection.send;
  bool get _showActivity =>
      widget.section == XrpSection.all ||
      widget.section == XrpSection.activity ||
      widget.section == XrpSection.wallet;
  bool get _showDex =>
      widget.section == XrpSection.all ||
      widget.section == XrpSection.wallet ||
      widget.section == XrpSection.swap;

  @override
  void initState() {
    super.initState();
    _network = widget.initialNetwork;
    _service = XrpService(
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
    _passphrase.dispose();
    _destination.dispose();
    _destinationTag.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _onAppStateChanged() {
    if (!mounted) return;
    if (!appState.unlocked ||
        appState.mnemonic != _derivedMnemonic ||
        appState.signingSessionGeneration != _derivedSession) {
      setState(() {
        _account = null;
        _info = null;
        _fees = null;
        _history = const [];
        _error =
            'The wallet session changed. Reopen XRP to derive the account '
            'for the active wallet.';
      });
      return;
    }
    setState(() {});
  }

  void _derive() {
    final phrase = appState.mnemonic;
    final imported = appState.privateKey;
    if ((phrase == null || phrase.isEmpty) && imported == null) {
      setState(() {
        _account = null;
        _importedKey = false;
        _error =
            'Unlock a wallet with a recovery phrase or a private key to use '
            'XRP.';
      });
      return;
    }
    try {
      final account = (phrase != null && phrase.isNotEmpty)
          ? XrpWallet.derive(
              phrase: phrase,
              passphrase: _passphrase.text,
              network: _spec,
            )
          : XrpWallet.fromPrivateKeyHex(
              privateKeyHex: WalletCore.privateKeyHex(imported!),
              network: _spec,
            );
      _importedKey = imported != null && (phrase == null || phrase.isEmpty);
      _accountGeneration++;
      _derivedMnemonic = phrase;
      _derivedSession = appState.signingSessionGeneration;
      setState(() {
        _account = account;
        _info = null;
        _fees = null;
        _history = const [];
        _error = null;
        _lastHash = null;
        _loading = false;
      });
      unawaited(_refresh());
    } catch (error) {
      setState(() => _error = error.toString());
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
        service.fees(),
        service.history(account.address),
      ]);
      if (!mounted || generation != _accountGeneration) return;
      setState(() {
        _info = results[0] as XrpAccountInfo;
        _fees = results[1] as XrpFees;
        _history = results[2] as List<XrpHistoryRow>;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _accountGeneration) return;
      setState(() {
        _loading = false;
        _error = error
            .toString()
            .replaceFirst('Exception: ', '')
            .replaceFirst('RPCError: ', '');
      });
    }
  }

  BigInt _spendableDrops() {
    final info = _info;
    final fees = _fees;
    if (info == null || fees == null) return BigInt.zero;
    final reserve =
        fees.baseReserveDrops +
        fees.ownerReserveDrops * BigInt.from(info.ownerCount);
    final available = info.balanceDrops - reserve;
    return available.isNegative ? BigInt.zero : available;
  }

  Future<void> _send() async {
    final account = _account;
    final service = _service;
    if (account == null || service == null || _sending) return;
    final reviewSession = appState.signingSessionGeneration;
    final reviewMnemonic = appState.mnemonic;
    BigInt amount;
    try {
      amount = XrpWallet.parseXrp(_amount.text);
    } catch (error) {
      showError(context, error);
      return;
    }
    if (amount <= BigInt.zero) {
      showError(context, 'Enter an amount above zero.');
      return;
    }
    final destinationInput = _destination.text.trim();
    if (destinationInput.isEmpty) {
      showError(context, 'Enter a destination address.');
      return;
    }
    if (_info == null || _fees == null) {
      showError(context, 'Refresh the XRP account first.');
      return;
    }
    final spendable = _spendableDrops();
    if (amount > spendable) {
      showError(
        context,
        'Amount exceeds the spendable balance after the XRP reserve '
        '(${XrpWallet.formatXrp(spendable)} XRP available).',
      );
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final (destination, xTag) = XrpWallet.parseDestination(
        destinationInput,
        _spec,
      );
      final destinationInfo = await service.accountInfo(destination);
      final fees = await service.fees();
      if (!destinationInfo.exists && amount < fees.baseReserveDrops) {
        throw StateError(
          'This XRP account does not exist yet. Funding it requires at least '
          '${XrpWallet.formatXrp(fees.baseReserveDrops)} XRP.',
        );
      }
      final prepared = await service.preparePayment(
        account: account,
        destinationInput: destinationInput,
        amountDrops: amount,
        destinationTagInput: _destinationTag.text,
      );
      final maxSpend = amount + prepared.feeDrops;
      if (maxSpend > spendable) {
        throw StateError(
          'Amount plus the network fee exceeds the spendable balance after '
          'the XRP reserve.',
        );
      }
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Review XRP payment'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'You pay: ${XrpWallet.formatXrp(amount)} XRP',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                const Text('Destination (verify every character):'),
                SelectableText(
                  destination,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
                if (prepared.transaction.destinationTag != null)
                  Text(
                    'Destination tag: ${prepared.transaction.destinationTag}',
                  ),
                Text('Network: ${_spec.name}'),
                Text(
                  'Network fee: ${XrpWallet.formatXrp(prepared.feeDrops)} XRP',
                ),
                Text('Sequence: ${prepared.sequence}'),
                Text('Last valid ledger: ${prepared.lastLedgerSequence}'),
                Text(
                  'Destination exists: ${destinationInfo.exists ? 'yes' : 'no, it will be funded'}',
                ),
                if (xTag != null) Text('Tag carried by the X-address: $xTag'),
                const SizedBox(height: 8),
                const Text(
                  'XRP payments are irreversible. Confirm the destination and '
                  'tag independently.',
                  style: TextStyle(color: Colors.redAccent, fontSize: 12),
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
      if (confirmed != true || !mounted) return;
      final held = await showHoldToConfirm(
        context,
        title: 'Hold to send XRP',
        message:
            'This signs the exact XRP payment shown. Releasing early cancels; '
            'nothing is signed or sent.',
        label: 'Hold to send',
      );
      if (!held || !mounted) return;
      if (!appState.unlocked ||
          appState.coldMode ||
          appState.appLocked ||
          appState.signingSessionGeneration != reviewSession ||
          appState.mnemonic != reviewMnemonic) {
        throw StateError('The wallet session changed before signing.');
      }
      final (hash, result) = await service.signAndSubmit(
        prepared: prepared,
        account: account,
      );
      if (!mounted) return;
      if (!result.isSuccess) {
        throw StateError(
          'The XRP Ledger refused the transaction: ${result.engineResult} '
          '${result.engineResultMessage}',
        );
      }
      setState(() => _lastHash = hash);
      showInfo(context, 'XRP payment submitted: $hash');
      _amount.clear();
      _destination.clear();
      _destinationTag.clear();
      unawaited(_waitAndRefresh(hash));
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _waitAndRefresh(String hash) async {
    final service = _service;
    if (service == null) return;
    final result = await service.waitValidated(hash);
    if (!mounted) return;
    if (result == null) {
      showInfo(
        context,
        'Still waiting for a validated ledger. Check the hash before retrying.',
      );
    } else {
      showInfo(
        context,
        result.meta?.transactionResult == 'tesSUCCESS'
            ? 'XRP payment validated.'
            : 'XRP transaction validated but did not succeed.',
      );
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final account = _account;
    final liveInfo = _info;
    final liveFees = _fees;
    final content = SafeArea(
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          children: [
            if ((appState.mnemonic == null || appState.mnemonic!.isEmpty) &&
                appState.privateKey == null) ...[
              _notice(
                'Recovery phrase required',
                'XRP is derived from the wallet recovery phrase. Open a '
                    'wallet that was created or imported with a phrase.',
              ),
              if (_showOverview) ...widget.footer,
            ] else ...[
              if (_showOverview) _heroCard(account),
              if (_showOverview && _importedKey) ...[
                const SizedBox(height: 14),
                InfoCard(
                  child: Text(
                    'Private-key wallet: this XRP account is derived from the '
                    'imported secp256k1 key at path '
                    '${account?.path ?? 'imported-private-key'}. Back up the '
                    'private key; there is no recovery phrase for this wallet.',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
              if (_showOverview) const SizedBox(height: 14),
              if (_showOverview && !_importedKey) _passphraseCard(),
              if (_showOverview) ...widget.footer,
              if (_showOverview && _showSend) const SizedBox(height: 14),
              if (_showSend) _sendCard(account),
              if (_showSend && _showActivity) const SizedBox(height: 14),
              if (_showActivity) _historyCard(),
              if (widget.section == XrpSection.swap &&
                  (account == null || liveInfo == null || liveFees == null))
                InfoCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _loading
                            ? 'Loading XRP account and network fees…'
                            : _error ?? 'XRP account and network fees are required to trade.',
                      ),
                      if (!_loading && account != null)
                        TextButton(
                          onPressed: _refresh,
                          child: const Text('Retry'),
                        ),
                    ],
                  ),
                ),
              if (_showDex &&
                  account != null &&
                  liveInfo != null &&
                  liveFees != null) ...[
                const SizedBox(height: 14),
                XrpAssetsDexPanel(
                  key: ValueKey(
                    'xrp-dex-${account.address}-${_spec.key}-'
                    '$_accountGeneration',
                  ),
                  service: _service!,
                  account: account,
                  info: liveInfo,
                  fees: liveFees,
                  onRefresh: _refresh,
                ),
              ],
            ],
            if (_showOverview && account != null) ...[
              const SizedBox(height: 14),
              _privateKeyCard(),
            ],
            if (_showOverview) const SizedBox(height: 14),
            if (_showOverview)
              InfoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'XRP specifics',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'XRP uses drops (1 XRP = 1,000,000 drops), a reserve, '
                      'account sequences and optional destination tags. The '
                      'reserve and fee are read live from the XRP Ledger. '
                      'This page never treats XRP as an EVM token.',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    if (!widget.embedded) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('XRP'),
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

  Widget _privateKeyCard() {
    final account = _account;
    if (account == null) return const SizedBox.shrink();
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Private key backup',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 6),
          Text(
            'Export the 32-byte secp256k1 key for this XRP account. The '
            'optional BIP39 passphrase is already applied to the account above.',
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
  }

  Future<void> _showPrivateKey(XrpAccount account) async {
    final understood = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Show XRP private key?'),
        content: const Text(
          'This key controls the XRP account shown on this page. Make sure '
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
    final hex = BytesUtils.toHexString(account.privateKey.toBytes());
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('XRP private key (hex)'),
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

  Widget _notice(String title, String message) => InfoCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Icons.currency_exchange, size: 40),
        const SizedBox(height: 10),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 13,
          ),
        ),
      ],
    ),
  );

  Widget _heroCard(XrpAccount? account) {
    final balance = _info?.balanceDrops;
    final spendable = _spendableDrops();
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0B2A4A), Color(0xFF06111F)],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF3B82F6).withValues(alpha: 0.18),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Image.asset(
                'assets/tokens/xrp.png',
                width: 38,
                height: 38,
                errorBuilder: (_, _, _) =>
                    const Icon(Icons.currency_exchange, color: Colors.white),
              ),
              const SizedBox(width: 10),
              const Text(
                'XRP',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Text(
                _spec.isTestnet ? 'TESTNET' : 'MAINNET',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.75),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _loading && _info == null
                  ? 'Loading…'
                  : balance == null
                  ? '—'
                  : '${XrpWallet.formatXrp(balance)} XRP',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 34,
                height: 1.05,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
              ),
            ),
          ),
          const SizedBox(height: 4),
          NativeUsdText(
            raw: balance,
            decimals: 6,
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
                : 'Spendable after reserve: ${XrpWallet.formatXrp(spendable)} XRP',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.72),
              fontSize: 12.5,
            ),
          ),
          const SizedBox(height: 12),
          if (account != null) ...[
            SelectableText(
              account.address,
              style: const TextStyle(
                color: Colors.white,
                fontFamily: 'monospace',
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 10),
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
                        color: Colors.white.withValues(alpha: 0.5),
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
                        color: Colors.white.withValues(alpha: 0.5),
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

  Widget _passphraseCard() => InfoCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'BIP39 passphrase',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          'Only if your wallet uses a 25th-word passphrase. It is kept in '
          'memory for this session and never written to disk.',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _passphrase,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(labelText: 'Passphrase (optional)'),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: OutlinedButton.icon(
            onPressed: _derive,
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('Derive XRP account'),
          ),
        ),
      ],
    ),
  );

  Widget _sendCard(XrpAccount? account) => InfoCard(
    key: _sendKey,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Send XRP',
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
            labelText: 'Destination address (r… or X…)',
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _destinationTag,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Destination tag (optional)',
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Amount in XRP'),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            TextButton(
              onPressed: _info == null
                  ? null
                  : () {
                      _amount.text = XrpWallet.formatXrp(_spendableDrops());
                    },
              child: const Text('Max after reserve'),
            ),
            const Spacer(),
            Text(
              _info == null
                  ? 'Balance unavailable'
                  : 'Balance: ${XrpWallet.formatXrp(_info!.balanceDrops)} XRP',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 6),
          Text(
            _error!,
            style: TextStyle(
              color: Theme.of(context).colorScheme.error,
              fontSize: 12,
            ),
          ),
        ],
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: account == null || _sending ? null : _send,
          icon: _sending
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.send),
          label: Text(_sending ? 'Sending…' : 'Review and send'),
        ),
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

  Widget _historyCard() => InfoCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              'Recent XRP activity',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const Spacer(),
            if (_loading)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (_history.isEmpty)
          Text(
            'No XRP activity found for this account.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          )
        else
          for (final row in _history) _historyTile(row),
      ],
    ),
  );

  Widget _historyTile(XrpHistoryRow row) {
    final icon = switch (row.direction) {
      'in' => Icons.south_west,
      'out' => Icons.north_east,
      _ => Icons.swap_horiz,
    };
    final amount = row.amountDrops == null
        ? ''
        : '${XrpWallet.formatXrp(row.amountDrops!)} XRP';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(icon, size: 20),
      title: Text(
        '${row.type}${amount.isEmpty ? '' : ' · $amount'}',
        style: const TextStyle(fontSize: 13),
      ),
      subtitle: Text(
        '${row.hash.substring(0, 12)}… · ledger ${row.ledgerIndex ?? '—'} · '
        '${row.success ? 'success' : 'not successful'}${row.validated ? '' : ' · unvalidated'}',
        style: const TextStyle(fontSize: 11),
      ),
      trailing: IconButton(
        tooltip: 'Copy hash',
        icon: const Icon(Icons.copy, size: 15),
        onPressed: () => copyText(context, row.hash, 'XRP hash'),
      ),
    );
  }
}
