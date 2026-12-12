import 'dart:async';

import '../localized_text.dart';

import '../app_state.dart';
import '../networks.dart';
import '../models.dart';
import '../widgets/network_badge.dart';
import 'common.dart';
import 'solana_page.dart';
import 'ton_page.dart';
import 'tron_page.dart';
import 'utxo_page.dart';
import 'xrp_page.dart';
import 'receipt_page.dart';

/// One clean place for everything this device sent or is still waiting on.
///
/// Receipts are encrypted at rest. Pending transactions contain only public
/// transaction data. Nothing here is fetched from a third party unless the
/// user asks for an explorer lookup from the receipt detail.
class ActivityPage extends StatefulWidget {
  const ActivityPage({super.key});

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage>
    with AutomaticKeepAliveClientMixin {
  List<LocalReceipt>? _receipts;
  bool _loading = true;
  int _filter = 0; // 0 all, 1 pending, 2 done, 3 failed
  String? _dataKey;
  String? _uiKey;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    appState.addListener(_onStateChanged);
    _dataKey = _currentDataKey();
    _uiKey = _currentUiKey();
    _load();
  }

  @override
  void dispose() {
    appState.removeListener(_onStateChanged);
    super.dispose();
  }

  String _currentDataKey() =>
      '${appState.unlocked}|${appState.address}|${appState.dataRevision}';

  String _currentUiKey() =>
      '${_currentDataKey()}|${appState.pendingTxs.length}';

  void _onStateChanged() {
    if (!mounted) return;
    final uiKey = _currentUiKey();
    if (uiKey != _uiKey) {
      _uiKey = uiKey;
      setState(() {});
    }
    final key = _currentDataKey();
    if (key == _dataKey) return;
    _dataKey = key;
    unawaited(_load());
  }

  Widget _nativeActivityTab(WalletNetwork active) {
    final revision = appState.nativeEndpointRevision;
    final child = active.isUtxo
        ? UtxoPage(
            key: ValueKey('activity-utxo-${active.key}-$revision'),
            initialNetwork: active.utxo,
            embedded: true,
            section: UtxoSection.activity,
          )
        : active.isXrp
        ? XrpPage(
            key: ValueKey('activity-xrp-${active.key}-$revision'),
            initialNetwork: active.xrp!.network,
            embedded: true,
            section: XrpSection.activity,
          )
        : active.isTron
        ? TronPage(
            key: ValueKey('activity-tron-${active.key}-$revision'),
            initialNetwork: active.tron!.network,
            embedded: true,
            section: TronSection.activity,
          )
        : active.isTon
        ? TonPage(
            key: ValueKey('activity-ton-${active.key}-$revision'),
            initialNetwork: active.ton!.network,
            embedded: true,
            section: TonSection.activity,
          )
        : SolanaPage(
            key: ValueKey('activity-sol-${active.key}-$revision'),
            initialNetwork: active.solana!.network,
            embedded: true,
            section: SolanaSection.activity,
          );
    return Scaffold(
      appBar: AppBar(title: const Text('Activity')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 4),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Everything you sent, in one place.',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
                Text(
                  '${active.shortName} · '
                  '${active.isTestnet ? 'TESTNET' : 'MAINNET'}',
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }

  Future<void> _load() async {
    if (!mounted) return;
    if (!appState.activeNetwork.isEvm) {
      setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    final receipts = await appState.loadLocalReceipts();
    if (!mounted) return;
    setState(() {
      _receipts = receipts;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final active = appState.activeNetwork;
    if (!active.isEvm) return _nativeActivityTab(active);
    final scheme = Theme.of(context).colorScheme;
    final pending = appState.pendingTxs;
    final receipts = _receipts ?? const <LocalReceipt>[];
    final rows = <_ActivityRow>[
      for (final tx in pending) _ActivityRow.pending(tx),
      for (final receipt in receipts) _ActivityRow.receipt(receipt),
    ]..sort((a, b) => b.time.compareTo(a.time));
    final filtered = switch (_filter) {
      1 => rows.where((row) => row.pending != null).toList(),
      2 => rows.where((row) => row.receipt?.status == 'success').toList(),
      3 => rows.where((row) => row.receipt?.status != 'success').toList(),
      _ => rows,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Activity'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: NetworkBadge(
                            network: appState.rpc.network,
                            compact: true,
                          ),
                        ),
                      ),
                      if (_receipts != null) ...[
                        const SizedBox(width: 8),
                        Text(
                          '${_receipts!.length} saved',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Everything you sent, in one place.',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _filterChip('All', 0, rows.length),
                  _filterChip(
                    'Pending',
                    1,
                    rows.where((r) => r.pending != null).length,
                  ),
                  _filterChip(
                    'Done',
                    2,
                    rows.where((r) => r.receipt?.status == 'success').length,
                  ),
                  _filterChip(
                    'Failed',
                    3,
                    rows
                        .where(
                          (r) =>
                              r.receipt != null &&
                              r.receipt!.status != 'success',
                        )
                        .length,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_loading)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 60),
                  child: Center(
                    child: Text(
                      'Loading activity…',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                )
              else if (filtered.isEmpty)
                _emptyCard()
              else
                for (final row in filtered) _activityTile(row),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filterChip(String label, int value, int count) {
    return ChoiceChip(
      label: Text('$label${count == 0 ? '' : ' $count'}'),
      selected: _filter == value,
      onSelected: (_) => setState(() => _filter = value),
    );
  }

  Widget _emptyCard() {
    return InfoCard(
      child: EmptyState(
        icon: Icons.receipt_long_outlined,
        title: 'No activity yet',
        message:
            'When you send the native coin or a token, its status and receipt '
            'appear here — offline, on this device.',
        action: OutlinedButton.icon(
          onPressed: () => appState.focusTab(2),
          icon: const Icon(Icons.send_outlined, size: 18),
          label: const Text('Send something'),
        ),
      ),
    );
  }

  Future<void> _checkPending(PendingTx tx) async {
    final confirmed = await appState.checkPendingTx(tx.hash);
    if (!mounted) return;
    if (confirmed) {
      showInfo(context, 'Confirmed on-chain. The waiting row was removed.');
      return;
    }
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Not confirmed yet'),
        content: Text(
          'No receipt was found for:\n\n${tx.hash}\n\n'
          'You can retry the exact saved signed bytes. This cannot create a '
          'second payment: the hash and nonce stay the same. Discarding the '
          'row does not cancel anything on-chain.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('keep'),
            child: const Text('Keep waiting'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('discard'),
            child: const Text('Discard row'),
          ),
          FilledButton(
            onPressed: tx.rawHex == null || tx.rawHex!.isEmpty
                ? null
                : () => Navigator.of(dialogContext).pop('retry'),
            child: const Text('Retry broadcast'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'retry') {
      try {
        final ok = await appState.retryPendingBroadcast(tx.hash);
        if (!mounted) return;
        if (ok) {
          showInfo(
            context,
            'The same signed transaction was rebroadcast. Check it again in '
            'a few seconds.',
          );
        } else {
          showError(
            context,
            'This row has no saved signed bytes. Do not resend a new payment '
            'until you check the hash on an explorer.',
          );
        }
      } catch (error) {
        if (mounted) showError(context, error);
      }
      return;
    }
    if (action == 'discard') {
      await appState.removePendingTx(tx.hash);
      if (mounted) {
        showInfo(
          context,
          'Waiting row discarded. The transaction was not cancelled.',
        );
      }
    }
  }

  Widget _activityTile(_ActivityRow row) {
    final scheme = Theme.of(context).colorScheme;
    final receipt = row.receipt;
    final pending = row.pending;
    final symbol =
        receipt?.assetSymbol ??
        pending?.assetSymbol ??
        appState.rpc.chain.nativeSymbol;
    final amount = receipt?.amountHuman ?? pending?.amountHuman ?? '—';
    final isPending = pending != null;
    final unknown =
        pending != null &&
        (pending.status == 'unknown' || pending.status == 'signed');
    final failed = receipt != null && receipt.status != 'success';
    final status = unknown
        ? 'Unconfirmed'
        : isPending
        ? 'Pending'
        : failed
        ? 'Failed'
        : 'Done';
    final color = unknown
        ? scheme.error
        : isPending
        ? const Color(0xFFB45309)
        : failed
        ? scheme.error
        : const Color(0xFF15803D);
    final icon = unknown
        ? Icons.help_outline_rounded
        : isPending
        ? Icons.schedule_rounded
        : failed
        ? Icons.error_outline_rounded
        : Icons.check_circle_outline_rounded;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: color, size: 22),
        ),
        title: Text(
          '$amount $symbol',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          unknown
              ? 'Broadcast result unknown — check before resending'
              : isPending
              ? 'Waiting for confirmation'
              : '${row.timeLabel} · ${receipt!.confirmations} confirmation'
                    '${receipt.confirmations == 1 ? '' : 's'}',
          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                status,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (receipt != null) ...[
              const SizedBox(height: 4),
              const Icon(Icons.chevron_right_rounded, size: 18),
            ],
            if (unknown) ...[
              const SizedBox(height: 4),
              TextButton.icon(
                onPressed: () => _checkPending(pending),
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: const Icon(Icons.fact_check_outlined, size: 16),
                label: const Text('Check', style: TextStyle(fontSize: 12)),
              ),
            ],
          ],
        ),
        onTap: receipt == null
            ? null
            : () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ReceiptPage(receipt: receipt),
                ),
              ),
      ),
    );
  }
}

class _ActivityRow {
  _ActivityRow.pending(PendingTx tx)
    : pending = tx,
      receipt = null,
      time =
          DateTime.tryParse(tx.sentAt) ??
          DateTime.fromMillisecondsSinceEpoch(0);

  _ActivityRow.receipt(LocalReceipt value)
    : pending = null,
      receipt = value,
      time =
          DateTime.tryParse(value.savedAt) ??
          DateTime.fromMillisecondsSinceEpoch(0);

  final PendingTx? pending;
  final LocalReceipt? receipt;
  final DateTime time;

  String get timeLabel {
    final local = time.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }
}
