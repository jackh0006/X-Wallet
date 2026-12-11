import 'dart:async';

import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../price_service.dart';
import '../utxo/utxo_network.dart';
import '../utxo/utxo_service.dart';
import '../utxo/utxo_transaction.dart';
import '../utxo/utxo_logos.dart';
import '../utxo/utxo_wallet.dart';
import '../wallet_core.dart';
import 'common.dart';

/// Which part of a native UTXO wallet a tab should show. The standalone page
/// shows all sections; the Shell embeds one section per tab so choosing a
/// network never opens a separate screen.
enum UtxoSection { all, overview, wallet, send, activity }

/// Bitcoin / Litecoin / Dogecoin workspace. EVM chains stay on the existing
/// Wallet/Send screens; this widget never pretends the protocols are the same.
class UtxoPage extends StatefulWidget {
  const UtxoPage({
    super.key,
    this.initialNetwork,
    this.embedded = false,
    this.section = UtxoSection.all,
    this.footer = const [],
  });

  final UtxoNetworkSpec? initialNetwork;
  final bool embedded;
  final UtxoSection section;

  /// Extra cards the Wallet tab appends after the native sections (saved
  /// wallets, private-key backup). Kept inside the same scroll view so the
  /// page stays one list.
  final List<Widget> footer;

  @override
  State<UtxoPage> createState() => _UtxoPageState();
}

class _UtxoPageState extends State<UtxoPage> {
  late UtxoNetworkSpec _network;
  late UtxoAddressKind _kind;
  UtxoAccount? _account;
  UtxoAccount? _change;
  List<Utxo> _utxos = const [];
  bool _loading = false;
  String? _error;
  String? _lastTxid;
  UtxoTransactionStatus? _lastStatus;
  List<UtxoHistoryRow> _history = const [];
  bool _historyLoading = false;
  String? _historyError;
  final _to = TextEditingController();
  final _amount = TextEditingController();
  final _feeRate = TextEditingController(text: '2');

  final _sendKey = GlobalKey();
  int _derivedSession = 0;
  bool _importedKey = false;

  UtxoService get _service =>
      UtxoService(killSwitch: () => appState.networkKillSwitch);

  @override
  void initState() {
    super.initState();
    _network = appState.effectiveUtxoNetwork(
      widget.initialNetwork ?? UtxoNetworks.btcMainnet,
    );
    _kind = _network.addressKinds.contains(UtxoAddressKind.p2wpkh)
        ? UtxoAddressKind.p2wpkh
        : _network.addressKinds.first;
    final savedKind = appState.rawUtxoKindFor(
      'utxo:${_network.key}',
      appState.address ?? '',
    );
    if ((appState.mnemonic == null || appState.mnemonic!.isEmpty) &&
        appState.privateKey != null &&
        savedKind != null) {
      for (final kind in _network.addressKinds) {
        if (kind.name == savedKind) {
          _kind = kind;
          break;
        }
      }
    }
    appState.addListener(_onAppStateChanged);
    _derive();
  }

  void _onAppStateChanged() {
    if (!mounted) return;
    if (!appState.unlocked ||
        appState.signingSessionGeneration != _derivedSession) {
      setState(() {
        _account = null;
        _change = null;
        _utxos = const [];
        _history = const [];
        _error = 'The wallet session changed. Re-derive this account.';
      });
    }
  }

  @override
  void dispose() {
    appState.removeListener(_onAppStateChanged);
    _to.dispose();
    _amount.dispose();
    _feeRate.dispose();
    super.dispose();
  }

  String get _glyph => switch (_network.chain) {
    UtxoChain.bitcoin => '₿',
    UtxoChain.litecoin => 'Ł',
    UtxoChain.dogecoin => 'Ð',
  };

  bool get _showOverview =>
      widget.section == UtxoSection.all ||
      widget.section == UtxoSection.overview ||
      widget.section == UtxoSection.wallet;
  bool get _showSend =>
      widget.section == UtxoSection.all || widget.section == UtxoSection.send;
  bool get _showActivity =>
      widget.section == UtxoSection.all ||
      widget.section == UtxoSection.activity ||
      widget.section == UtxoSection.wallet;

  Widget _heroCard(UtxoAccount? account) {
    final colors = switch (_network.chain) {
      UtxoChain.bitcoin => const [Color(0xFFF7931A), Color(0xFFB45309)],
      UtxoChain.litecoin => const [Color(0xFF345D9D), Color(0xFF1E3A8A)],
      UtxoChain.dogecoin => const [Color(0xFFC2A633), Color(0xFF7C5E10)],
    };
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  shape: BoxShape.circle,
                ),
                child: Image.asset(
                  UtxoLogos.assetFor(_network.chain),
                  width: 30,
                  height: 30,
                  errorBuilder: (_, _, _) => Text(
                    _glyph,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _network.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${_network.shortName} · '
                        '${_network.isTestnet ? 'TESTNET' : 'MAINNET'}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              account == null
                  ? 'Unlock a wallet to receive ${_network.nativeSymbol}'
                  : '${WalletCore.formatUnits(BigInt.from(_balanceSatoshi), 8)} ${_network.nativeSymbol}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
          ),
          const SizedBox(height: 4),
          NativeUsdText(
            raw: account == null ? null : BigInt.from(_balanceSatoshi),
            decimals: 8,
            symbol: _network.nativeSymbol,
            testnet: _network.isTestnet,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            account == null
                ? 'Derived locally from your recovery phrase.'
                : account.address,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.82),
              fontFamily: 'monospace',
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black87,
                  ),
                  onPressed: account == null
                      ? null
                      : () => showQrDialog(context, account.address),
                  icon: const Icon(Icons.qr_code),
                  label: const Text('Receive'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    backgroundColor: Colors.black.withValues(alpha: 0.22),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: account == null
                      ? null
                      : () {
                          // In the global workspace the send form lives on
                          // the Send tab, not below the overview.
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
                  icon: const Icon(Icons.send),
                  label: const Text('Send'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _derive() {
    final phrase = appState.mnemonic;
    final imported = appState.privateKey;
    if ((phrase == null || phrase.isEmpty) && imported == null) {
      setState(() {
        _account = null;
        _change = null;
        _importedKey = false;
        _error =
            'Unlock a wallet with a recovery phrase or a private key first. '
            'A raw private key is used for the address type you choose.';
      });
      return;
    }
    try {
      late final UtxoAccount account;
      late final UtxoAccount change;
      if (phrase != null && phrase.isNotEmpty) {
        account = UtxoWallet.derive(
          phrase: phrase,
          network: _network,
          kind: _kind,
        );
        change = UtxoWallet.derive(
          phrase: phrase,
          network: _network,
          kind: _kind,
          change: true,
        );
        _importedKey = false;
      } else {
        account = UtxoWallet.fromHex(
          privateKeyHex: WalletCore.privateKeyHex(imported!),
          network: _network,
          kind: _kind,
        );
        // A raw key has no separate change branch; change returns to the same
        // address, which is standard for single-key wallets.
        change = account;
        _importedKey = true;
      }
      _derivedSession = appState.signingSessionGeneration;
      setState(() {
        _account = account;
        _change = change;
        _utxos = const [];
        _history = const [];
        _error = null;
        _lastTxid = null;
        _lastStatus = null;
      });
      if (_showActivity) unawaited(_loadHistory());
      if (_showOverview) unawaited(_refresh());
    } catch (error) {
      setState(() => _error = '$error');
    }
  }

  Future<void> _loadHistory() async {
    final account = _account;
    if (account == null) return;
    if (mounted) {
      setState(() {
        _historyLoading = true;
        _historyError = null;
      });
    }
    try {
      final rows = await _service.fetchHistory(_network, account.address);
      if (mounted) setState(() => _history = rows);
    } catch (error) {
      if (mounted) setState(() => _historyError = '$error');
    } finally {
      if (mounted) setState(() => _historyLoading = false);
    }
  }

  Widget _privateKeyCard() {
    final account = _account;
    if (account == null) return const SizedBox.shrink();
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Private key backup'),
          const SizedBox(height: 6),
          Text(
            'Export the WIF for the ${_network.shortName} address above '
            '(${account.addressType}). Anyone with it can spend the funds.',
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

  Future<void> _showPrivateKey(UtxoAccount account) async {
    final understood = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Show ${_network.shortName} private key?'),
        content: const Text(
          'This WIF controls the address shown on this page. Make sure nobody '
          'can see your screen. Never send it to a website, support agent or '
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
    try {
      final wif = UtxoWallet.exportWif(
        account.privateKey,
        _network,
        compressed: account.compressed,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('WIF · ${_network.shortName}'),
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
                  wif,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                ),
              ],
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () => copyText(dialogContext, wif, 'Private key'),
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
    } catch (error) {
      if (mounted) showError(context, '$error');
    }
  }

  Widget _historyCard() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: SectionTitle('Activity')),
              if (_historyLoading)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                IconButton(
                  tooltip: 'Refresh activity',
                  onPressed: _loadHistory,
                  icon: const Icon(Icons.refresh, size: 18),
                ),
            ],
          ),
          const SizedBox(height: 4),
          if (_historyError != null)
            Text(
              _historyError!,
              style: const TextStyle(color: Color(0xFFEF5350), fontSize: 12.5),
            )
          else if (!_historyLoading && _history.isEmpty)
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
                  row.received ? Icons.south_west : Icons.north_east,
                  size: 20,
                  color: row.received
                      ? const Color(0xFF43A047)
                      : const Color(0xFFEF5350),
                ),
                title: Text(
                  '${row.received ? '+' : ''}'
                  '${WalletCore.formatUnits(row.deltaSatoshi.abs(), 8)} '
                  '${_network.nativeSymbol}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${row.confirmed ? 'Confirmed${row.blockHeight > 0 ? ' · block ${row.blockHeight}' : ''}' : 'Unconfirmed'}'
                  '${row.time == null ? '' : ' · ${row.time!.toLocal()}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: 'Open in explorer',
                  icon: const Icon(Icons.open_in_new, size: 18),
                  onPressed: () => launchUrl(
                    Uri.parse(_network.explorerTx(row.txid)),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Future<void> _refresh() async {
    final account = _account;
    if (account == null) return;
    if (appState.showUsd) unawaited(PriceService.instance.refresh());
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final utxos = await _service.fetchUtxos(_network, account.address);
      if (!mounted) return;
      setState(() => _utxos = utxos);
      if (_showActivity) await _loadHistory();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int get _balanceSatoshi => _utxos
      .where((utxo) => utxo.confirmed)
      .fold(0, (sum, utxo) => sum + utxo.valueSatoshi);

  Future<void> _reviewAndSend() async {
    final account = _account;
    final change = _change;
    if (account == null || change == null) {
      setState(() => _error = 'Derive an account first.');
      return;
    }
    if (_utxos.isEmpty) {
      setState(() => _error = 'Refresh the UTXO list first.');
      return;
    }
    BigInt amount;
    int feeRate;
    try {
      amount = BtcUtils.toSatoshi(_amount.text.trim());
      feeRate = int.parse(_feeRate.text.trim());
    } catch (_) {
      setState(() => _error = 'Enter a valid amount and fee rate.');
      return;
    }
    if (amount > BigInt.from(0x7fffffffffffffff)) {
      setState(() => _error = 'Amount is too large.');
      return;
    }
    try {
      final plan = UtxoTransactionEngine.planAndSign(
        account: account,
        changeAccount: change,
        recipient: _to.text.trim(),
        amountSatoshi: amount.toInt(),
        feeRateSatPerVbyte: feeRate,
        available: _utxos,
      );
      if (!mounted) return;
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Review UTXO transaction'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${_network.shortName} · '
                    '${_network.isTestnet ? 'TESTNET' : 'MAINNET'}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text('Network: ${_network.name} (${_network.chain.name})'),
                  Text('From: ${account.address}'),
                  Text('To: ${plan.recipient}'),
                  Text(
                    'Amount: ${WalletCore.formatUnits(BigInt.from(plan.amountSatoshi), 8)} ${_network.nativeSymbol}',
                  ),
                  Text(
                    'Network fee: ${WalletCore.formatUnits(BigInt.from(plan.feeSatoshi), 8)} ${_network.nativeSymbol}',
                  ),
                  Text(
                    'Change: ${WalletCore.formatUnits(BigInt.from(plan.changeSatoshi), 8)} ${_network.nativeSymbol}',
                  ),
                  Text(
                    'Total debit: ${WalletCore.formatUnits(BigInt.from(plan.totalDebitSatoshi), 8)} ${_network.nativeSymbol}',
                  ),
                  Text('Estimated size: ${plan.vsize} vB'),
                  Text('Address type: ${account.addressType}'),
                  const SizedBox(height: 10),
                  const Text(
                    'The wallet signs exactly these decoded fields. Verify the '
                    'recipient and amount before approving.',
                    style: TextStyle(fontWeight: FontWeight.w600),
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
              child: const Text('Sign and broadcast'),
            ),
          ],
        ),
      );
      if (approved != true) return;
      setState(() => _loading = true);
      final txid = await _service.broadcast(_network, plan.rawHex);
      if (!mounted) return;
      setState(() {
        _lastTxid = txid;
        _lastStatus = null;
        _loading = false;
      });
      showInfo(context, 'Broadcast accepted by the node. TxID: $txid');
      await _refresh();
      await _checkStatus(txid);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = '$error';
          _loading = false;
        });
      }
    }
  }

  Future<void> _checkStatus(String txid) async {
    try {
      final status = await _service.transactionStatus(_network, txid);
      if (mounted) setState(() => _lastStatus = status);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = _account;
    final content = SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          if (_showOverview)
            InfoCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionTitle('UTXO chain'),
                  const SizedBox(height: 8),
                  Text(
                    'Bitcoin, Litecoin and Dogecoin use UTXOs, not accounts. '
                    'Keys are derived locally with the correct coin type and '
                    'network prefixes. MAINNET means real funds.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<UtxoAddressKind>(
                    initialValue: _kind,
                    decoration: const InputDecoration(
                      labelText: 'Address type',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final kind in _network.addressKinds)
                        DropdownMenuItem(
                          value: kind,
                          child: Text(switch (kind) {
                            UtxoAddressKind.p2pkh => 'Legacy P2PKH',
                            UtxoAddressKind.p2shP2wpkh =>
                              'Nested SegWit P2SH-P2WPKH',
                            UtxoAddressKind.p2wpkh => 'Native SegWit P2WPKH',
                            UtxoAddressKind.p2tr => 'Taproot P2TR',
                          }),
                        ),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        _kind = value;
                        _account = null;
                        _change = null;
                        _utxos = const [];
                      });
                      _derive();
                    },
                  ),
                  if (_network.isLitecoin)
                    Container(
                      margin: const EdgeInsets.only(top: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0x33F9A825),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'MWEB is NOT supported. This wallet handles transparent '
                        'Litecoin only. Do not send MWEB funds to these '
                        'addresses. Use Litecoin Core or a wallet with MWEB '
                        'support for MWEB.',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  if (_network.isTestnet)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'TESTNET — these coins have no ordinary monetary value.',
                        style: TextStyle(
                          color: Color(0xFFF9A825),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (_showOverview) const SizedBox(height: 14),
          if (_error != null)
            InfoCard(
              child: Text(
                _error!,
                style: const TextStyle(color: Color(0xFFEF5350)),
              ),
            ),
          if (_error != null) const SizedBox(height: 14),
          if (_importedKey) ...[
            InfoCard(
              child: Text(
                'Private-key wallet: this account is derived from the '
                'imported secp256k1 key. Change returns to the same '
                '${_network.shortName} address. Back up the private key; '
                'there is no recovery phrase for this wallet.',
                style: const TextStyle(fontSize: 12.5),
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (_showOverview) _heroCard(_account),
          if (_showOverview) const SizedBox(height: 14),
          if (account != null && _showOverview)
            InfoCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionTitle('Receive'),
                  const SizedBox(height: 6),
                  SelectableText(
                    account.address,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${account.addressType} · ${account.path}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () =>
                            copyText(context, account.address, 'Address'),
                        icon: const Icon(Icons.copy, size: 16),
                        label: const Text('Copy'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => showQrDialog(context, account.address),
                        icon: const Icon(Icons.qr_code, size: 16),
                        label: const Text('QR'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _loading ? null : _refresh,
                        icon: const Icon(Icons.refresh, size: 16),
                        label: const Text('Refresh UTXOs'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _loading
                        ? 'Checking the chain…'
                        : 'Confirmed balance: '
                              '${WalletCore.formatUnits(BigInt.from(_balanceSatoshi), 8)} '
                              '${_network.nativeSymbol}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Text(
                    '${_utxos.length} UTXO(s) · kill switch '
                    '${appState.networkKillSwitch ? 'ON' : 'off'}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                  if (_lastTxid != null) ...[
                    const SizedBox(height: 8),
                    Text('Last TxID: $_lastTxid'),
                    if (_lastStatus != null)
                      Text(
                        _lastStatus!.confirmed
                            ? 'Confirmed in block ${_lastStatus!.blockHeight}'
                            : 'Not yet confirmed in a block',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () => _checkStatus(_lastTxid!),
                          child: const Text('Check confirmations'),
                        ),
                        TextButton(
                          onPressed: () => launchUrl(
                            Uri.parse(_network.explorerTx(_lastTxid!)),
                            mode: LaunchMode.externalApplication,
                          ),
                          child: const Text('Open in explorer'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          if (_showOverview) ...widget.footer,
          if (_showSend) const SizedBox(height: 14),
          if (_showSend)
            InfoCard(
              key: _sendKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionTitle('Send ${_network.nativeSymbol}'),
                  const SizedBox(height: 8),
                  const SendSteps(),
                  const SizedBox(height: 8),
                  SendFromRow(address: account?.address),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _to,
                    decoration: const InputDecoration(
                      labelText: 'Recipient address',
                      border: OutlineInputBorder(),
                    ),
                    autocorrect: false,
                    enableSuggestions: false,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Amount (${_network.nativeSymbol})',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _feeRate,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Fee rate (sat/vB)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Confirmed balance: '
                    '${WalletCore.formatUnits(BigInt.from(_balanceSatoshi), 8)} '
                    '${_network.nativeSymbol}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton.icon(
                        onPressed: _loading ? null : _refresh,
                        icon: const Icon(Icons.refresh, size: 16),
                        label: const Text('Refresh UTXOs'),
                      ),
                      if (account != null)
                        TextButton.icon(
                          onPressed: () =>
                              copyText(context, account.address, 'Address'),
                          icon: const Icon(Icons.copy, size: 16),
                          label: const Text('Copy my address'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  FilledButton.icon(
                    onPressed: _loading ? null : _reviewAndSend,
                    icon: const Icon(Icons.send),
                    label: const Text('Review and send'),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Only confirmed UTXOs are spent. Change is paid to the '
                    'next internal address. Dust change is added to the fee. '
                    'A broadcast response is not final confirmation.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          if (_showActivity) ...[const SizedBox(height: 14), _historyCard()],
          if (_showOverview && account != null) ...[
            const SizedBox(height: 14),
            _privateKeyCard(),
          ],
        ],
      ),
    );
    if (!widget.embedded) {
      return Scaffold(
        appBar: AppBar(title: Text(_network.name)),
        body: content,
      );
    }
    return content;
  }
}
