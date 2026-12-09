import 'dart:async';

import 'package:blockchain_utils/blockchain_utils.dart' show BytesUtils;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../tron/tron_service.dart';
import '../tron/tron_token.dart';
import '../tron/tron_wallet.dart';
import '../wallet_core.dart';
import '../widgets/hold_to_confirm.dart';
import 'common.dart';

/// Which part of the native Tron wallet a tab should show. The standalone page
/// shows all sections; the Shell embeds one section per tab.
enum TronSection { all, overview, wallet, send, activity }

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
  final _sendKey = GlobalKey();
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
        _loading = false;
        _error = 'The wallet session changed. Re-derive this Tron account.';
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
    if (account == null || service == null || _sending) return;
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
            ],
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
            ...widget.footer,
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
          Text(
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
          const Text(
            'Balances are read directly from each token contract. A token is '
            'only listed after its name, symbol and decimals were verified '
            'on-chain. USDT is built in on mainnet; add other TRC20 contracts '
            'in Settings.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 11.5),
          ),
          const SizedBox(height: 6),
          if (_tokenBalances.isEmpty)
            Text(
              tokens.isEmpty
                  ? 'No TRC20 tokens are enabled for this network. Add a '
                        'contract in Settings.'
                  : 'No TRC20 balances loaded yet.',
              style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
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
                subtitle: Text(
                  'TRC20 · ${shortAddress(row.token.contract)}',
                  style: const TextStyle(fontSize: 11),
                ),
                trailing: TextButton(
                  onPressed: row.amount > BigInt.zero
                      ? () => _sendToken(row)
                      : null,
                  child: const Text('Send'),
                ),
              ),
        ],
      ),
    );
  }

  Future<void> _sendToken(TronTokenBalance row) async {
    final account = _account;
    final service = _service;
    if (account == null || service == null || _sending) return;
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
                  style: const TextStyle(
                    fontSize: 11,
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
          style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
        ),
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
        if (_lastTxId != null) ...[
          const SizedBox(height: 8),
          SelectableText(
            'Last signed TxID: $_lastTxId',
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
          ),
          Text(
            _lastConfirmed ? 'Solidified' : 'Confirmation pending or unknown',
            style: const TextStyle(fontSize: 11, color: Color(0xFF6E6E6E)),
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
          const Text(
            'No confirmed TRX transactions found for this address yet.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12.5),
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
          style: const TextStyle(
            color: Color(0xFF6E6E6E),
            fontSize: 11.5,
            fontFamily: 'monospace',
          ),
        ),
        Text(
          'Explorer: ${_spec.explorerBase}',
          style: const TextStyle(
            color: Color(0xFF6E6E6E),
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
