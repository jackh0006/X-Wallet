import 'dart:async';

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../networks.dart';
import '../net/native_node_log.dart';
import '../price_service.dart';
import '../solana/solana_service.dart';
import '../solana/solana_wallet.dart';
import '../ton/ton_service.dart';
import '../ton/ton_wallet.dart';
import '../tron/tron_service.dart';
import '../tron/tron_wallet.dart';
import '../utxo/utxo_network.dart';
import '../utxo/utxo_service.dart';
import '../utxo/utxo_wallet.dart';
import '../wallet_core.dart';
import '../xrp/xrp_service.dart';
import '../xrp/xrp_wallet.dart';
import 'common.dart';

/// Compact Home summary for a native network. It shows the same real account
/// the Wallet tab uses, plus a single on-demand balance fetch. It never polls.
class NativeHomeCard extends StatefulWidget {
  const NativeHomeCard({super.key, required this.network});

  final WalletNetwork network;

  @override
  State<NativeHomeCard> createState() => _NativeHomeCardState();
}

class _NativeHomeCardState extends State<NativeHomeCard> {
  String? _address;
  BigInt? _balance;
  bool _loading = false;
  String? _error;
  int _session = 0;

  @override
  void initState() {
    super.initState();
    appState.addListener(_onStateChanged);
    _derive();
  }

  @override
  void dispose() {
    appState.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    if (!mounted) return;
    if (!appState.unlocked || appState.signingSessionGeneration != _session) {
      setState(() {
        _address = null;
        _balance = null;
        _error = null;
        _loading = false;
      });
      return;
    }
  }

  void _derive() {
    final phrase = appState.mnemonic;
    final imported = appState.privateKey;
    if ((phrase == null || phrase.isEmpty) && imported == null) {
      setState(() => _error = 'Unlock a wallet to see this network.');
      return;
    }
    try {
      final network = widget.network;
      final String address;
      if (network.isUtxo) {
        final spec = appState.effectiveUtxoNetwork(network.utxo!);
        address = (phrase != null && phrase.isNotEmpty)
            ? UtxoWallet.derive(
                phrase: phrase,
                network: spec,
                kind: UtxoAddressKind.p2wpkh,
              ).address
            : UtxoWallet.fromHex(
                privateKeyHex: WalletCore.privateKeyHex(imported!),
                network: spec,
                kind: UtxoAddressKind.p2wpkh,
              ).address;
      } else if (network.isXrp) {
        final spec = appState.effectiveXrpNetwork(network.xrp!);
        address = (phrase != null && phrase.isNotEmpty)
            ? XrpWallet.derive(phrase: phrase, network: spec).address
            : XrpWallet.fromPrivateKeyHex(
                privateKeyHex: WalletCore.privateKeyHex(imported!),
                network: spec,
              ).address;
      } else if (network.isTron) {
        final spec = appState.effectiveTronNetwork(network.tron!);
        address = (phrase != null && phrase.isNotEmpty)
            ? TronWallet.derive(phrase: phrase, network: spec).address
            : TronWallet.fromPrivateKeyHex(
                privateKeyHex: WalletCore.privateKeyHex(imported!),
                network: spec,
              ).address;
      } else if (network.isTon) {
        final spec = appState.effectiveTonNetwork(network.ton!);
        address = (phrase != null && phrase.isNotEmpty)
            ? TonWallet.derive(phrase: phrase, network: spec).address
            : TonWallet.fromPrivateKeyHex(
                privateKeyHex: WalletCore.privateKeyHex(imported!),
                network: spec,
              ).address;
      } else {
        final spec = appState.effectiveSolanaNetwork(network.solana!);
        address = (phrase != null && phrase.isNotEmpty)
            ? SolanaWallet.derive(phrase: phrase, network: spec).address
            : SolanaWallet.fromPrivateKeyBytes(
                privateKey: imported!.privateKey,
                network: spec,
              ).address;
      }
      _session = appState.signingSessionGeneration;
      setState(() {
        _address = address;
        _balance = null;
        _error = null;
      });
      if (appState.coldMode) return;
      unawaited(_refresh());
    } catch (error) {
      setState(() => _error = '$error');
    }
  }

  Future<void> _refresh() async {
    final address = _address;
    if (address == null || _loading) return;
    if (appState.showUsd) unawaited(PriceService.instance.refresh());
    if (appState.coldMode) {
      setState(() {
        _error = 'Cold-signer mode blocks network requests.';
        _balance = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final network = widget.network;
      BigInt balance;
      if (network.isUtxo) {
        final spec = appState.effectiveUtxoNetwork(network.utxo!);
        final utxos = await UtxoService(
          killSwitch: () => appState.networkKillSwitch,
        ).fetchUtxos(spec, address);
        balance = BigInt.from(
          utxos
              .where((utxo) => utxo.confirmed)
              .fold<int>(0, (sum, utxo) => sum + utxo.valueSatoshi),
        );
      } else if (network.isXrp) {
        final spec = appState.effectiveXrpNetwork(network.xrp!);
        final service = XrpService(
          network: spec,
          killSwitch: () => appState.networkKillSwitch,
        );
        try {
          final info = await service.accountInfo(address);
          balance = info.balanceDrops;
        } finally {
          service.dispose();
        }
      } else if (network.isTron) {
        final spec = appState.effectiveTronNetwork(network.tron!);
        final service = TronService(
          network: spec,
          killSwitch: () => appState.networkKillSwitch,
        );
        try {
          final info = await service.accountInfo(address);
          balance = info.balanceSun;
        } finally {
          service.dispose();
        }
      } else if (network.isTon) {
        final spec = appState.effectiveTonNetwork(network.ton!);
        final service = TonService(
          network: spec,
          killSwitch: () => appState.networkKillSwitch,
        );
        try {
          final info = await service.accountInfo(address);
          balance = info.balanceNano;
        } finally {
          service.dispose();
        }
      } else {
        final spec = appState.effectiveSolanaNetwork(network.solana!);
        final service = SolanaService(
          network: spec,
          killSwitch: () => appState.networkKillSwitch,
        );
        try {
          balance = await service.balance(address);
        } finally {
          service.dispose();
        }
      }
      if (!mounted) return;
      setState(() {
        _balance = balance;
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

  String get _symbol => widget.network.symbol;

  String? get _formatted {
    final balance = _balance;
    if (balance == null) return null;
    final decimals = widget.network.isUtxo
        ? 8
        : (widget.network.isSolana || widget.network.isTon)
        ? 9
        : 6;
    return '${WalletCore.formatUnits(balance, decimals)} $_symbol';
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.network;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1E1B12), Color(0xFF0A0A0A)],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipOval(
                child: Image.asset(
                  active.logoAsset,
                  width: 42,
                  height: 42,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.public, color: Colors.white, size: 32),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      active.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${active.familyLabel} · $_symbol',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.7),
                        fontSize: 11.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    StatusPill(
                      active.isTestnet ? 'TESTNET' : 'MAINNET',
                      compact: true,
                      color: active.isTestnet
                          ? const Color(0xFFF9A825)
                          : const Color(0xFF4CAF50),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Refresh balance',
                onPressed: _loading ? null : _refresh,
                icon: const Icon(Icons.refresh, color: Colors.white70),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _loading
                  ? 'Loading…'
                  : (_formatted ??
                        (appState.networkKillSwitch
                            ? 'Network disabled'
                            : '—')),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.6,
              ),
            ),
          ),
          const SizedBox(height: 4),
          NativeUsdText(
            raw: _balance,
            decimals: widget.network.isUtxo
                ? 8
                : (widget.network.isSolana || widget.network.isTon)
                ? 9
                : 6,
            symbol: _symbol,
            testnet: widget.network.isTestnet,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 13,
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
            ),
          ],
          if (_address != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(
                          _address!,
                          maxLines: 1,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontFamily: 'monospace',
                            fontSize: 11.5,
                          ),
                        ),
                        Text(
                          appState.hasVault
                              ? '${appState.activeVaultLabel} · wallet open'
                              : 'Session wallet · no vault',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy address',
                    onPressed: () => copyText(context, _address!, 'Address'),
                    icon: const Icon(
                      Icons.copy,
                      size: 16,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          QuickActionGrid(
            onDark: true,
            actions: [
              QuickAction(
                label: 'Wallet',
                icon: Icons.account_balance_wallet,
                primary: true,
                onPressed: () => appState.focusTab(1),
              ),
              QuickAction(
                label: 'Send',
                icon: Icons.send,
                onPressed: () => appState.focusTab(2),
              ),
              QuickAction(
                label: 'Receive',
                icon: Icons.qr_code_2,
                onPressed: () {
                  final address = _address;
                  if (address != null) showQrDialog(context, address);
                },
              ),
              QuickAction(
                label: 'Swap',
                icon: Icons.swap_horiz,
                onPressed: () => appState.focusTab(4),
              ),
              QuickAction(
                label: 'Activity',
                icon: Icons.receipt_long,
                onPressed: () => appState.focusTab(3),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Node: ${appState.nativeEndpointFor(active)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.5),
              fontSize: 10.5,
            ),
          ),
          Text(
            appState.networkKillSwitch
                ? 'Network kill switch is ON; balance stays local.'
                : 'One request when opened or refreshed. Tor/proxy and '
                      'cold-mode rules apply.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.5),
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows real, in-memory request metadata for the active native network.
class NativeHomeNodeLog extends StatelessWidget {
  const NativeHomeNodeLog({super.key, required this.network});
  final WalletNetwork network;

  @override
  Widget build(BuildContext context) {
    final chain = network.isUtxo
        ? network.utxo!.key
        : network.isXrp
        ? network.xrp!.key
        : network.isSolana
        ? network.solana!.key
        : network.isTron
        ? network.tron!.key
        : network.ton!.key;
    final scheme = Theme.of(context).colorScheme;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardTitle(
            'Live node log',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                NativeNodeTestButton(network: network),
                TextButton(
                  onPressed: () => appState.focusTab(5),
                  child: const Text('Settings'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          AnimatedBuilder(
            animation: NativeNodeLog.instance,
            builder: (context, _) {
              final entries = NativeNodeLog.instance.forChain(chain, limit: 5);
              if (entries.isEmpty) {
                return Text(
                  'No node requests yet.',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                );
              }
              return Column(
                children: [
                  for (final entry in entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Icon(
                            entry.ok
                                ? Icons.check_circle_outline
                                : Icons.error_outline,
                            size: 16,
                            color: entry.ok ? Colors.green : scheme.error,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              entry.method,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            '${entry.latencyMs} ms',
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Direct node probe on Home, matching the BNB/ETH node card action.
class NativeNodeTestButton extends StatefulWidget {
  const NativeNodeTestButton({super.key, required this.network});
  final WalletNetwork network;

  @override
  State<NativeNodeTestButton> createState() => _NativeNodeTestButtonState();
}

class _NativeNodeTestButtonState extends State<NativeNodeTestButton> {
  bool _testing = false;

  Future<void> _run() async {
    setState(() => _testing = true);
    try {
      final network = widget.network;
      String detail;
      if (network.isUtxo) {
        final spec = appState.effectiveUtxoNetwork(network.utxo!);
        final probe = await UtxoService(
          killSwitch: () => appState.networkKillSwitch,
        ).testNode(spec);
        detail = '${probe.latencyMs} ms · block ${probe.height ?? '?'}';
      } else if (network.isXrp) {
        final spec = appState.effectiveXrpNetwork(network.xrp!);
        final service = XrpService(
          network: spec,
          killSwitch: () => appState.networkKillSwitch,
        );
        try {
          final probe = await service.testNode();
          detail = '${probe.latencyMs} ms · ${probe.serverState}';
        } finally {
          service.dispose();
        }
      } else if (network.isSolana) {
        final spec = appState.effectiveSolanaNetwork(network.solana!);
        final service = SolanaService(
          network: spec,
          killSwitch: () => appState.networkKillSwitch,
        );
        try {
          final probe = await service.testNode();
          detail = '${probe.latencyMs} ms';
        } finally {
          service.dispose();
        }
      } else if (network.isTron) {
        final spec = appState.effectiveTronNetwork(network.tron!);
        final service = TronService(
          network: spec,
          killSwitch: () => appState.networkKillSwitch,
        );
        try {
          final probe = await service.testNode();
          detail = '${probe.latencyMs} ms · block ${probe.blockNumber}';
        } finally {
          service.dispose();
        }
      } else {
        final spec = appState.effectiveTonNetwork(network.ton!);
        final service = TonService(
          network: spec,
          killSwitch: () => appState.networkKillSwitch,
        );
        try {
          final probe = await service.testNode();
          detail = '${probe.latencyMs} ms';
        } finally {
          service.dispose();
        }
      }
      if (mounted) showInfo(context, '${network.shortName} node: $detail');
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: _testing ? null : _run,
    child: Text(_testing ? 'Testing…' : 'Test node'),
  );
}
