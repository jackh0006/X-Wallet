import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';

import '../localized_text.dart';

import 'package:url_launcher/url_launcher.dart';

import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, rootBundle;

import '../app_state.dart';
import '../chain_policy.dart';
import '../app_version.dart';
import '../models.dart';
import '../networks.dart';
import '../platform_files.dart';
import '../price_service.dart';
import '../net/native_node_log.dart';
import '../net/privacy_client.dart';
import '../security.dart';
import '../solana/solana_service.dart';
import '../solana/solana_token.dart';
import '../storage.dart';
import '../token_logos.dart';
import '../token_registry.dart';
import '../ton/ton_service.dart';
import '../ton/ton_token.dart';
import '../ton/ton_wallet.dart';
import '../tron/tron_service.dart';
import '../tron/tron_token.dart';
import '../tron/tron_wallet.dart';
import '../utxo/utxo_service.dart';
import '../wallet_core.dart';
import '../xrp/xrp_service.dart';
import 'backup_quiz_dialog.dart';
import 'cold_wallet_dialogs.dart';
import 'common.dart';
import 'inspect_page.dart';
import 'donations_dialog.dart';
import 'logs_page.dart';
import 'networks_page.dart';
import 'pattern_dialogs.dart';
import 'privacy_dialogs.dart';

/// Describes when the global-route test does not represent the selected node.
String privacyNodeRouteDisclosure(RpcNode? node, String inheritedDescription) {
  if (node == null || node.transport == NodeTransport.inherit) {
    return inheritedDescription;
  }
  final label = switch (node.transport) {
    NodeTransport.direct => 'direct HTTPS',
    NodeTransport.tor => 'Tor',
    NodeTransport.customProxy => 'custom SOCKS5 proxy',
    NodeTransport.httpConnect => 'HTTP CONNECT proxy',
    NodeTransport.inherit => 'global',
  };
  return 'The selected node has its own $label route. '
      'This global-route IP test does not measure that node’s route; '
      'a direct override may reveal your real IP.';
}

/// Labels the route actually selected for a node, including global proxy priority.
String privacyNodeTransportLabel(
  RpcNode node,
  GlobalProxyConfig proxy,
  bool torEnabled,
) {
  final direct = switch (Uri.tryParse(node.url)?.scheme.toLowerCase()) {
    'https' => 'Direct HTTPS',
    'http' => 'Direct HTTP',
    _ => 'Direct (invalid URL)',
  };
  if (node.transport != NodeTransport.inherit) {
    return switch (node.transport) {
      NodeTransport.direct => direct,
      NodeTransport.tor => 'Tor (SOCKS5)',
      NodeTransport.customProxy => 'Custom SOCKS5 proxy',
      NodeTransport.httpConnect => 'HTTP CONNECT proxy',
      NodeTransport.inherit => 'Inherit (global)',
    };
  }
  if (proxy.type != ProxyType.none) {
    return proxy.enabled
        ? '${proxy.type.label} (global)'
        : '${proxy.type.label} (incomplete; blocked)';
  }
  return torEnabled ? 'Tor (SOCKS5)' : direct;
}

class _NativeProbeResult {
  const _NativeProbeResult(this.latencyMs, this.detail);
  final int latencyMs;
  final String detail;
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _rpcController = TextEditingController();
  final _nativeRpcController = TextEditingController();
  String? _nativeRpcKey;
  bool _nativeSpeedBusy = false;
  Timer? _nativeLiveTimer;
  String? _nativeLiveKey;
  String? _nativeLiveUrl;
  NativeSpeedTestSummary? _nativeSpeedSummary;
  String? _nativeSpeedKey;
  final _newTokenAddress = TextEditingController();
  final _solMint = TextEditingController();
  final _solSymbol = TextEditingController();
  final _solName = TextEditingController();
  final _tronContract = TextEditingController();
  final _tonJettonMaster = TextEditingController();
  final _maxPerTxController = TextEditingController();
  final _allowlistController = TextEditingController();
  final _networkKey = GlobalKey();
  final _nodesKey = GlobalKey();
  final _tokensKey = GlobalKey();
  final _spendingKey = GlobalKey();
  final _securityKey = GlobalKey();
  final _appearanceKey = GlobalKey();
  final _privacyKey = GlobalKey();
  final _vaultsKey = GlobalKey();
  final _aboutKey = GlobalKey();

  /// §10e trusted signing-list sources, loaded from assets/token_sources.json.
  List<Map<String, dynamic>> _tokenSources = const [];

  @override
  void initState() {
    super.initState();
    _rpcController.text = appState.rpc.configuredRpc;
    _syncNativeRpcController();
    _maxPerTxController.text = WalletCore.formatEther(
      appState.spendingPolicy.maxPerTxWei,
    );
    _allowlistController.text = appState.spendingPolicy.allowlist.join('\n');
    appState.addListener(_onStateChanged);
    _loadTokenSources();
  }

  void _onStateChanged() {
    if (!mounted) return;
    if (_nativeLiveTimer != null &&
        (appState.tab != 4 ||
            appState.activeNetwork.key != _nativeLiveKey ||
            appState.networkKillSwitch ||
            appState.coldMode)) {
      _stopNativeLive();
    }
    _syncNativeRpcController();
    setState(() {});
  }

  void _syncNativeRpcController() {
    final active = appState.activeNetwork;
    if (active.isEvm) return;
    if (_nativeRpcKey == active.key) return;
    _nativeRpcKey = active.key;
    _nativeRpcController.text = appState.nativeEndpointFor(active);
  }

  Future<void> _loadTokenSources() async {
    try {
      final raw = await rootBundle.loadString('assets/token_sources.json');
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        setState(() {
          _tokenSources = [
            for (final entry in decoded)
              if (entry is Map<String, dynamic>) entry,
          ];
        });
      }
    } catch (_) {
      // The shipped file is broken or missing — the section shows empty and
      // the build-time checker script is the thing to fix, not the wallet.
    }
  }

  @override
  void dispose() {
    _nativeLiveTimer?.cancel();
    appState.removeListener(_onStateChanged);
    _rpcController.dispose();
    _nativeRpcController.dispose();
    _newTokenAddress.dispose();
    _solMint.dispose();
    _solSymbol.dispose();
    _solName.dispose();
    _tronContract.dispose();
    _tonJettonMaster.dispose();
    _maxPerTxController.dispose();
    _allowlistController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _quickJumpCard(),
              const SizedBox(height: 18),
              KeyedSubtree(key: _networkKey, child: _networkSection()),
              const SizedBox(height: 18),
              _rpcSection(),
              const SizedBox(height: 18),
              KeyedSubtree(key: _nodesKey, child: _nodesSection()),
              const SizedBox(height: 18),
              KeyedSubtree(key: _tokensKey, child: _tokensSection()),
              const SizedBox(height: 18),
              _historyKeySection(),
              const SizedBox(height: 18),
              _priceSection(),
              const SizedBox(height: 18),
              KeyedSubtree(key: _vaultsKey, child: _vaultsSection()),
              const SizedBox(height: 18),
              _storageSection(),
              const SizedBox(height: 18),
              KeyedSubtree(key: _spendingKey, child: _spendingSafetySection()),
              const SizedBox(height: 18),
              KeyedSubtree(key: _securityKey, child: _securitySection()),
              const SizedBox(height: 18),
              _walletModeSection(),
              const SizedBox(height: 18),
              _selectionModeSection(),
              const SizedBox(height: 18),
              KeyedSubtree(key: _appearanceKey, child: _appearanceSection()),
              const SizedBox(height: 18),
              KeyedSubtree(key: _privacyKey, child: _privacySection()),
              const SizedBox(height: 18),
              _networkPrivacySection(),
              const SizedBox(height: 18),
              _autoLockSection(),
              const SizedBox(height: 18),
              _highValueSection(),
              const SizedBox(height: 18),
              _eraseSection(),
              const SizedBox(height: 18),
              KeyedSubtree(key: _aboutKey, child: _aboutSection()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickJumpCard() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Quick settings'),
          const SizedBox(height: 6),
          const Text(
            'Tap a group to jump to it.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _jumpChip('Networks', _networkKey),
              _jumpChip('Nodes', _nodesKey),
              _jumpChip('Tokens', _tokensKey),
              _jumpChip('Vaults', _vaultsKey),
              _jumpChip('Spending safety', _spendingKey),
              _jumpChip('Security', _securityKey),
              _jumpChip('Appearance', _appearanceKey),
              _jumpChip('Privacy', _privacyKey),
              _jumpChip('About', _aboutKey),
            ],
          ),
        ],
      ),
    );
  }

  Widget _jumpChip(String label, GlobalKey key) {
    return ActionChip(
      label: Text(label),
      onPressed: () {
        final target = key.currentContext;
        if (target == null) return;
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 250),
          alignment: 0.05,
        );
      },
    );
  }

  Widget _privacySection() {
    final proxy = appState.globalProxy;
    final route = appState.torEnabled
        ? 'Tor via ${appState.torHost}:${appState.torPort}'
        : (proxy.type != ProxyType.none
              ? proxy.description
              : 'Direct HTTPS (no proxy)');

    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('Privacy route'),
          const SizedBox(height: 8),
          const Text(
            'Exactly one route is active for every RPC and explorer request. '
            'There is no direct fallback: if the selected route is down, '
            'requests fail instead of revealing your IP address.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
          ),
          const SizedBox(height: 10),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Network kill switch'),
            subtitle: const Text(
              'Blocks every RPC, explorer and price request. Nothing is sent '
              'until you turn it off. This is a real fail-closed switch, not '
              'a cosmetic label.',
            ),
            value: appState.networkKillSwitch,
            onChanged: (value) async {
              await appState.setNetworkKillSwitch(value);
              if (!mounted) return;
              setState(() {});
              showInfo(
                context,
                value
                    ? 'Network kill switch ON. All wallet requests are blocked.'
                    : 'Network kill switch OFF. The selected privacy route is active again.',
              );
            },
          ),
          if (appState.networkKillSwitch)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0x33D32F2F),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'KILL SWITCH ACTIVE — no balance, fee, history, price or '
                'broadcast request can leave this device.',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
              ),
            ),
          if (Platform.isAndroid) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0x22F0B90B),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Tor on Android uses Orbot',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Install Orbot, turn on its VPN/proxy, keep SOCKS on '
                    '127.0.0.1:9050, then choose External SOCKS in Tor '
                    'settings. X Wallet never starts a hidden Tor process on '
                    'Android and never falls back to a direct connection.',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      if (!allowExternalNetwork(context)) return;
                      final opened = await launchUrl(
                        Uri.parse('https://orbot.app/'),
                        mode: LaunchMode.externalApplication,
                      );
                      if (!opened && mounted) {
                        showError(context, 'Could not open the Orbot page.');
                      }
                    },
                    icon: const Icon(Icons.open_in_new, size: 17),
                    label: const Text('Open Orbot guide'),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              appState.torEnabled || appState.proxyEnabled
                  ? Icons.vpn_lock
                  : Icons.public,
              color: appState.torEnabled || appState.proxyEnabled
                  ? const Color(0xFFF0B90B)
                  : Color(0xFF6E6E6E),
            ),
            title: const Text('Active route'),
            subtitle: Text(route, style: const TextStyle(fontSize: 12)),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: () async {
                  final changed = await showProxySettingsDialog(context);
                  if (changed && mounted) setState(() {});
                },
                icon: const Icon(Icons.route),
                label: const Text('Custom proxy…'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final changed = await showTorSettingsDialog(context);
                  if (changed && mounted) setState(() {});
                },
                icon: const Icon(Icons.travel_explore),
                label: const Text('Tor & bridges…'),
              ),
              if (proxy.type != ProxyType.none)
                TextButton(
                  onPressed: () async {
                    await appState.disableProxy();
                    try {
                      await appState.rpc.connect();
                    } catch (_) {}
                    if (mounted) setState(() {});
                  },
                  child: const Text('Disable proxy'),
                ),
              if (appState.torEnabled)
                TextButton(
                  onPressed: () async {
                    await appState.setTorEnabled(false);
                    try {
                      await appState.rpc.connect();
                    } catch (_) {}
                    if (mounted) setState(() {});
                  },
                  child: const Text('Disable Tor'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Custom proxy: SOCKS5, SOCKS5h, or HTTP CONNECT, with domain/IP '
            'hosts, custom ports and optional authentication. Tor: use an '
            'existing Tor/Orbot SOCKS port or let the app start a managed '
            'Tor daemon with obfs4, Snowflake, WebTunnel, meek or custom '
            'bridge lines.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
          ),
        ],
      ),
    );
  }

  /// Network Privacy screen (spec §6/§7) — shows exactly what each party
  /// can and cannot see based on the ACTIVE transport configuration.
  Widget _networkPrivacySection() {
    final route = appState
        .rpc
        .routeDescription; // e.g. "Direct HTTPS" / "Tor via 127.0.0.1:9050"

    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('Network Privacy — what they see'),
          const SizedBox(height: 8),
          Text(
            'Your current route: $route',
            style: const TextStyle(
              color: Color(0xFFF0B90B),
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 14),
          _privacyCard(
            title: 'Your ISP / DPI (internet provider, firewalls)',
            canSee: [
              'Your connection endpoint, traffic volume and timing.',
              'DNS queries or destination information, depending on the route.',
            ],
            cannotSee: [
              'Validated HTTPS encrypts request contents in transit.',
              'Tor or a proxy can conceal some destinations; verify the actual node route and DNS behavior.',
            ],
          ),
          const SizedBox(height: 10),
          _privacyCard(
            title: 'The RPC node (the door you chose)',
            canSee: [
              'The IP address used by the selected node route.',
              'Every RPC call: balances, nonces, gas price, broadcasts.',
              'Linkage of addresses you query in the same circuit/connection.',
              'Timing and request patterns.',
            ],
            cannotSee: [
              'The wallet signs locally and does not intentionally include keys or seed in RPC calls.',
              'TLS characteristics, timing and other metadata can still fingerprint a client.',
            ],
          ),
          const SizedBox(height: 10),
          _privacyCard(
            title: 'Everyone on the blockchain (public forever)',
            canSee: [
              'Your addresses, amounts, timestamps — forever.',
              'Token transfers, contract interactions.',
              'Gas paid, nonce, block position.',
            ],
            cannotSee: [
              'Identity is not a blockchain field, but transactions can be linked to people or IP addresses by other information.',
            ],
          ),
          const SizedBox(height: 14),
          ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0x33FF6B6B),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.redAccent),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.redAccent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'A node can override the global route. Tor or a proxy '
                      'does not guarantee anonymity; check the selected node, '
                      'DNS behavior and external browser separately.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          OutlinedButton.icon(
            onPressed: () => _showRawRequestExample(context),
            icon: const Icon(Icons.code_outlined),
            label: const Text(
              'View example raw request (what the node actually receives)',
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _testPrivacyRoute,
            icon: const Icon(Icons.visibility_outlined),
            label: const Text('Test privacy route — who sees what'),
          ),
        ],
      ),
    );
  }

  /// Returns the public IP exactly as an outside service sees it on the
  /// currently configured route. This is the IP the RPC/explorer can see.
  Future<String> _publicIpThroughRoute() async {
    if (appState.coldMode || appState.rpc.offline) {
      throw StateError('Cold-signer mode blocks network requests.');
    }
    final client = createRpcClient();
    try {
      final response = await client
          .get(Uri.parse('https://api.ipify.org?format=json'))
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) {
        return 'unavailable (HTTP ${response.statusCode})';
      }
      final decoded = jsonDecode(response.body);
      final ip = decoded is Map ? '${decoded['ip'] ?? ''}'.trim() : '';
      return ip.isEmpty ? 'unavailable (empty response)' : ip;
    } catch (error) {
      return 'unavailable ($error)';
    } finally {
      client.close();
    }
  }

  Future<String> _runPrivacyRouteTest() async {
    if (appState.coldMode || appState.rpc.offline) {
      throw StateError('Cold-signer mode blocks network requests.');
    }
    final proxy = appState.globalProxy;
    final tor = proxy.type == ProxyType.none && appState.torEnabled;
    if (proxy.type != ProxyType.none && !proxy.enabled) {
      throw StateError(
        'The selected proxy is incomplete; requests are blocked.',
      );
    }
    final config = tor
        ? GlobalProxyConfig(
            type: ProxyType.socks5h,
            host: appState.torHost,
            port: appState.torPort,
          )
        : proxy;
    final started = DateTime.now();
    final publicIp = await _publicIpThroughRoute();
    try {
      if (tor || proxy.enabled) {
        final message = await probeProxyRoute(
          config,
          appState.rpc.configuredRpc,
        );
        final elapsed = DateTime.now().difference(started).inMilliseconds;
        return '$message\nPublic IP seen by the outside service: $publicIp\n'
            'Latency: $elapsed ms';
      }
      await appState.rpc.connect();
      final elapsed = DateTime.now().difference(started).inMilliseconds;
      return 'Direct HTTPS reached the node. Chain ID: ${appState.rpc.chainId}\n'
          'Public IP seen by the outside service: $publicIp\n'
          'Latency: $elapsed ms';
    } catch (error) {
      final elapsed = DateTime.now().difference(started).inMilliseconds;
      return 'Test failed after $elapsed ms: $error\n'
          'Public IP seen by the outside service: $publicIp';
    }
  }

  String _privacyRouteReport(String testResult) {
    final proxy = appState.globalProxy;
    final tor = proxy.type == ProxyType.none && appState.torEnabled;
    final upstream = appState.torUpstream;
    final chain = appState.torChainDepth;
    final route = tor
        ? 'Managed/external Tor${upstream.enabled ? ' after ${upstream.description}' : ''}${chain > 1 ? ' · chain depth $chain' : ''}'
        : proxy.type != ProxyType.none && !proxy.enabled
        ? '${proxy.type.label} — incomplete; requests blocked'
        : proxy.enabled
        ? proxy.description
        : 'Direct HTTPS';

    final isp = tor
        ? (upstream.enabled
              ? 'Can see a connection to the configured upstream and traffic timing.'
              : 'Can see a connection to a Tor guard and traffic timing.')
        : proxy.type != ProxyType.none && !proxy.enabled
        ? 'No connection is made while the proxy configuration is incomplete.'
        : proxy.enabled
        ? 'Can see a connection to the proxy; local DNS or other traffic may reveal destinations.'
        : 'May see the RPC destination and traffic timing.';
    final vps = tor && upstream.enabled
        ? 'Your upstream provider can see your connection and the Tor guard destination; encrypted traffic still exposes timing.'
        : 'No configured Tor upstream is active for this route.';
    final guard = tor
        ? 'The guard sees the connecting IP. The exit can see the destination and timing; HTTPS, when used, protects request contents in transit.'
        : 'No Tor guard is used in this route.';
    var node = tor
        ? 'The RPC node sees the Tor exit IP, RPC calls and address query linkage. Wallet requests are not intended to include keys or seed.'
        : proxy.type != ProxyType.none && !proxy.enabled
        ? 'No request is sent while the proxy configuration is incomplete.'
        : proxy.enabled
        ? 'The RPC node sees the IP used by the proxy, RPC calls and address query linkage. The proxy may use your own IP. Wallet requests are not intended to include keys or seed.'
        : 'The RPC node sees your real IP, RPC calls and address query linkage. Wallet requests are not intended to include keys or seed.';
    final selectedUrl = appState.rpc.activeRpc.isNotEmpty
        ? appState.rpc.activeRpc
        : appState.rpc.configuredRpc;
    final selected = appState.nodes
        .where((n) => n.url == selectedUrl)
        .firstOrNull;
    node = privacyNodeRouteDisclosure(selected, node);
    final chainView =
        'On-chain data includes addresses, amounts, timestamps and contract calls. Network observers can still associate activity with an IP address.';

    return 'Global route: $route\n\n'
        'REAL TEST RESULT\n$testResult\n\n'
        'WHAT EACH PARTY SEES\n'
        '• Your ISP / DPI: $isp\n'
        '• Your VPN/VPS: $vps\n'
        '• Tor guard/exit: $guard\n'
        '• RPC node: $node\n'
        '• Public blockchain: $chainView\n\n'
        'The public IP above is what the lookup service saw on the global route. '
        'A node-specific override can use a different route.';
  }

  Future<void> _testPrivacyRoute() async {
    if (appState.coldMode || appState.rpc.offline) {
      showInfo(context, 'Cold-signer mode blocks network requests.');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Privacy route test'),
        content: SizedBox(
          width: 640,
          child: FutureBuilder<String>(
            future: _runPrivacyRouteTest(),
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Testing the real route…'),
                );
              }
              final report = _privacyRouteReport(
                snapshot.data ?? 'No result: ${snapshot.error}',
              );
              return SingleChildScrollView(
                child: SelectableText(
                  report,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showRawRequestExample(BuildContext context) {
    final example = {
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'eth_getBalance',
      'params': ['0x1234...your_address...', 'latest'],
    };
    final pretty = const JsonEncoder.withIndent('  ').convert(example);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Example raw request (balance check)'),
        content: SingleChildScrollView(
          child: SelectableText(
            pretty,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          TextButton(
            onPressed: () {
              copyText(ctx, pretty, 'Raw request');
              Navigator.pop(ctx);
            },
            child: const Text('Copy'),
          ),
        ],
      ),
    );
  }

  /// A card summarizing observations and limits, not a privacy guarantee.
  Widget _privacyCard({
    required String title,
    required List<String> canSee,
    required List<String> cannotSee,
  }) {
    final color = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: color.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'May observe:',
            style: TextStyle(color: color.error, fontSize: 12),
          ),
          const SizedBox(height: 4),
          for (final item in canSee)
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 2),
              child: Text(
                '• $item',
                style: TextStyle(color: color.onSurfaceVariant, fontSize: 12),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'Protection and limits:',
            style: TextStyle(color: color.tertiary, fontSize: 12),
          ),
          const SizedBox(height: 4),
          for (final item in cannotSee)
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 2),
              child: Text(
                '• $item',
                style: TextStyle(color: color.onSurfaceVariant, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _setAutoLockEnabled(bool value) async {
    if (!value) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Turn Auto-lock off?'),
          content: const Text(
            'This turns locking off for BOTH the app and the wallet. There '
            'will be no idle lock, no background lock and no lock screen. '
            'The unlock secret is stored encrypted by this device key so the '
            'next start also opens directly.\n\n'
            'Anyone with access to this operating-system account can open the '
            'wallet and spend funds. This is less secure than a password or '
            'pattern. Enable it again to restore locking.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Keep locking'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Turn off anyway'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    await appState.setAutoLockEnabled(value);
    if (mounted) setState(() {});
  }

  Widget _highValueSection() {
    final enabled = appState.highValueMode;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('High-value custody'),
          const SizedBox(height: 8),
          const Text(
            'This is a watch-only coordinator mode for an independently held '
            'offline signer. It is NOT hardware-backed or threshold custody, '
            'and it cannot convert an existing single-key address into either.',
            style: TextStyle(fontSize: 13, height: 1.35),
          ),
          const SizedBox(height: 6),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Watch-only coordinator mode'),
            subtitle: Text(
              enabled
                  ? 'On — this device will not load, reveal or sign with a '
                        'private key. Use the Cold signer for approval.'
                  : 'Off — ordinary software wallet. Turn this on only after '
                        'moving the funds to an address whose signer is held '
                        'separately.',
            ),
            value: enabled,
            onChanged: (value) async {
              try {
                await appState.setHighValueMode(value);
                if (mounted) setState(() {});
              } catch (error) {
                if (mounted) showError(context, error);
              }
            },
            secondary: const Icon(Icons.shield_outlined),
          ),
          if (enabled)
            const Text(
              'The online device is watch-only. Verify every recipient, chain '
              'and amount on the offline signer display; this app cannot prove '
              'what that independent device showed.',
              style: TextStyle(fontSize: 12, height: 1.35),
            ),
        ],
      ),
    );
  }

  Widget _autoLockSection() {
    const choices = <int, String>{
      0: 'When app leaves foreground',
      60: '1 minute',
      300: '5 minutes',
      900: '15 minutes',
      1800: '30 minutes',
    };
    final enabled = appState.autoLockEnabled;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('Auto-lock'),
          const SizedBox(height: 8),
          Text(
            'Applies to both the app and the wallet. A fresh unlock always '
            'gets a short grace period, so the wallet cannot lock in the same '
            'moment you open it.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 13,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 6),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Auto-lock active'),
            subtitle: Text(
              enabled
                  ? 'Idle/background locking is on.'
                  : 'Off — no lock, password or pattern is required, even '
                        'after a restart.',
            ),
            value: enabled,
            onChanged: _setAutoLockEnabled,
          ),
          if (!enabled)
            Text(
              'Security warning: anyone using this OS account can open and '
              'spend from the wallet. Turn Auto-lock back on to restore the '
              'app/wallet lock.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
          if (enabled) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                for (final entry in choices.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: appState.autoLockSeconds == entry.key,
                    onSelected: (_) async {
                      await appState.setAutoLockSeconds(entry.key);
                      setState(() {});
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<bool> _confirmWipeOptIn() async {
    final vaultAccounts = appState.vaultAccountsCache;
    if (appState.hasVault && vaultAccounts == null) {
      if (mounted) {
        showError(
          context,
          'Unlock the vault first so every saved account can be listed before '
          'you opt in to destructive erase.',
        );
      }
      return false;
    }
    final accounts = <String>[
      for (final account in vaultAccounts ?? const <dynamic>[])
        '${account.label} · ${shortAddress(account.address)}',
      if (appState.address != null &&
          !(vaultAccounts ?? const <dynamic>[]).any(
            (account) =>
                account.address.toLowerCase() ==
                appState.address!.toLowerCase(),
          ))
        'Active wallet · ${shortAddress(appState.address!)}',
    ];
    if (accounts.isEmpty) {
      if (mounted) {
        showError(context, 'Open a wallet before enabling destructive erase.');
      }
      return false;
    }
    var acknowledged = false;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setState) => AlertDialog(
          title: const Text('Enable destructive erase?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'After 10 wrong pattern/PIN attempts the vault, lock and '
                  'device key will be deleted. Funds can only be recovered '
                  'from independent backups. A mnemonic quiz for one account '
                  'does not prove an imported private key is backed up.',
                ),
                const SizedBox(height: 10),
                ...accounts.map((line) => Text('• $line')),
                const SizedBox(height: 10),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: acknowledged,
                  onChanged: (value) =>
                      setState(() => acknowledged = value == true),
                  title: const Text(
                    'I have independent, tested recovery material for every '
                    'account listed above.',
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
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
              onPressed: acknowledged
                  ? () => Navigator.pop(dialogContext, true)
                  : null,
              child: const Text('Enable erase'),
            ),
          ],
        ),
      ),
    );
    return result == true;
  }

  Widget _eraseSection() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('Erase all data'),
          const SizedBox(height: 8),
          const Text(
            'Deletes the encrypted vault, the PIN, the device-bound key and every '
            'preference, then resets this app to first-run state. Funds can only be '
            'recovered with your 24-word backup phrase. Overwriting files on flash '
            'storage is best-effort; the security of erase comes from deleting the '
            'device-bound key, which leaves every encrypted byte permanently unreadable.',
            style: TextStyle(color: Colors.orange, fontSize: 13),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xffB71C1C),
              foregroundColor: Colors.white,
            ),
            onPressed: () => _confirmErase(context),
            icon: const Icon(Icons.local_fire_department),
            label: const Text('Erase everything…'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmErase(BuildContext context) async {
    final confirmed = await promptText(
      context,
      title: 'Erase all data?',
      label: 'Type ERASE to confirm',
      validator: (v) => v.trim() == 'ERASE' ? null : 'Type ERASE exactly.',
    );
    if (confirmed == null || !context.mounted) return;
    final leftovers = await appState.eraseAll();
    if (!context.mounted) return;
    if (leftovers.isEmpty) {
      showInfo(context, 'All local data erased. The wallet is reset.');
    } else {
      // Never claim success while something survived on disk — say exactly
      // what remained and how to retry.
      await showMessage(
        context,
        'Erase finished with problems',
        'These items could not be removed:\n\n'
            '${leftovers.join('\n')}\n\n'
            'Close any other copies of the app and press Erase again; if it '
            'persists, check file permissions in the app data folder.',
      );
    }
  }

  Widget _networkSection() {
    final active = appState.activeNetwork;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('Networks'),
          const SizedBox(height: 8),
          const Text(
            'Choose the network you want to use. The choice is global: Wallet, '
            'Send, Activity, nodes and fees all switch to it. EVM chains share '
            'the EVM engine; Bitcoin, Litecoin, Dogecoin, XRP, Solana, Tron and '
            'TON keep their own addresses and transaction formats in the same '
            'screens.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
          ),
          const SizedBox(height: 10),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: ClipOval(
              child: Image.asset(
                active.logoAsset,
                width: 34,
                height: 34,
                errorBuilder: (_, _, _) => const Icon(Icons.public, size: 30),
              ),
            ),
            title: Text(active.name),
            subtitle: Text(
              active.isEvm
                  ? 'EVM · chain ${active.evmChain!.chainId} · ${active.symbol}'
                        '${active.isTestnet ? ' · TESTNET' : ' · MAINNET'}'
                  : '${active.familyLabel} · ${active.symbol}'
                        '${active.isTestnet ? ' · TESTNET' : ' · MAINNET'}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const NetworksPage()),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const NetworksPage()),
              ),
              icon: const Icon(Icons.public, size: 18),
              label: const Text('Choose network'),
            ),
          ),
          if (ChainPolicy.testnetOnly) ...[
            const SizedBox(height: 8),
            const Text(
              'This build is testnet-only. Mainnet networks are disabled and '
              'cannot be enabled from a restored configuration.',
              style: TextStyle(color: Color(0xFFF0B90B), fontSize: 13),
            ),
          ],
        ],
      ),
    );
  }

  Widget _rpcSection() {
    if (!appState.activeNetwork.isEvm) return const SizedBox.shrink();
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('RPC node (HTTPS only)'),
          const SizedBox(height: 8),
          const Text(
            'Used for balances, nonce, fees, receipts, and broadcast. Chain ID is re-verified before use.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _rpcController,
            decoration: InputDecoration(
              labelText: tr(context, 'https://node.example'),
              border: OutlineInputBorder(),
            ),
            autocorrect: false,
            enableSuggestions: false,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final url = _rpcController.text.trim();
                  if (!url.startsWith('https://')) {
                    showError(context, 'Use an HTTPS URL.');
                    return;
                  }
                  await appState.setRpc(url);
                  if (mounted) showInfo(context, 'RPC updated.');
                },
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save RPC'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final url = _rpcController.text.trim();
                  final rows = await appState.rpc.testNodeDeep(
                    url,
                    expectedNetwork: appState.rpc.network,
                  );
                  if (!mounted) return;
                  await _showNodeChecklist(
                    context,
                    Uri.tryParse(url)?.host ?? url,
                    rows,
                    onUse: () => appState.setRpc(url),
                    useNote: 'Now talking through $url.',
                  );
                },
                icon: const Icon(Icons.check_circle_outline),
                label: const Text('Test'),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  _rpcController.text = appState.rpc.configuredRpc;
                  showInfo(context, 'Reset to default.');
                },
                icon: const Icon(Icons.restore),
                label: const Text('Reset'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _nativeRpcSection(WalletNetwork active) {
    final isUtxo = active.isUtxo;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            '${active.shortName} ${isUtxo ? 'indexer' : 'RPC node'} '
            '(HTTPS only)',
          ),
          const SizedBox(height: 8),
          Text(
            isUtxo
                ? 'Used for balance, UTXO lookup, fee estimates, broadcast and '
                      'address history on ${active.name}.'
                : 'Used for account info, fees, signing inputs, submit and '
                      'history on ${active.name}.',
            style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
          ),
          const SizedBox(height: 6),
          Text(
            'The endpoint sees the public address you query and your IP '
            'address. It never sees the recovery phrase or private keys. '
            '${appState.networkKillSwitch ? 'The network kill switch is ON: no request can leave the device.' : 'Tor, proxy, cold-mode and kill-switch rules apply exactly as on EVM networks.'}',
            style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _nativeRpcController,
            decoration: const InputDecoration(
              labelText: 'https://node.example',
              border: OutlineInputBorder(),
            ),
            autocorrect: false,
            enableSuggestions: false,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  if (appState.networkKillSwitch) {
                    showInfo(
                      context,
                      'The network kill switch is on. No request was sent.',
                    );
                    return;
                  }
                  if (appState.coldMode) {
                    showInfo(
                      context,
                      'Cold-signer mode blocks network requests. No request '
                      'was sent.',
                    );
                    return;
                  }
                  try {
                    final probe = await _probeNativeNode(
                      active,
                      _nativeRpcController.text.trim(),
                    );
                    if (mounted) {
                      showInfo(
                        context,
                        'Node answered in ${probe.latencyMs} ms'
                        '${probe.detail.isEmpty ? '' : ' · ${probe.detail}'}.',
                      );
                    }
                  } catch (error) {
                    if (mounted) showError(context, error);
                  }
                },
                icon: const Icon(Icons.network_check),
                label: const Text('Test node'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  try {
                    await appState.setNativeEndpoint(
                      active,
                      _nativeRpcController.text,
                    );
                    if (mounted) {
                      showInfo(context, '${active.shortName} node saved.');
                    }
                  } catch (error) {
                    if (mounted) showError(context, error);
                  }
                },
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save node'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  await appState.resetNativeEndpoint(active);
                  _nativeRpcKey = null;
                  _syncNativeRpcController();
                  if (mounted) {
                    showInfo(context, 'Back to the built-in endpoint.');
                  }
                },
                icon: const Icon(Icons.restore),
                label: const Text('Reset'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Explorer: ${appState.nativeExplorerFor(active)}',
            style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
          ),
          if (ChainPolicy.testnetOnly && !active.isTestnet) ...[
            const SizedBox(height: 8),
            const Text(
              'This build is testnet-only. MAINNET cannot be used.',
              style: TextStyle(color: Color(0xFFF0B90B), fontSize: 12.5),
            ),
          ],
        ],
      ),
    );
  }

  String _nativeLogChain(WalletNetwork active) => active.isUtxo
      ? active.utxo!.key
      : active.isXrp
      ? active.xrp!.key
      : active.isSolana
      ? active.solana!.key
      : active.isTron
      ? active.tron!.key
      : active.ton!.key;

  String _nativeLogTime(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}:'
      '${value.second.toString().padLeft(2, '0')}';

  /// One probe against the URL currently in the field. It is used by the
  /// Test node button and by the three sequential speed probes. It never
  /// runs in cold mode or while the kill switch is on.
  Future<_NativeProbeResult> _probeNativeNode(
    WalletNetwork active,
    String url,
  ) async {
    if (appState.networkKillSwitch) {
      throw StateError('The network kill switch is on: no request was sent.');
    }
    if (appState.coldMode) {
      throw StateError('Cold-signer mode blocks network requests.');
    }
    if (!nativeProbeUrlAllowed(url)) {
      throw StateError('Use an HTTPS URL.');
    }
    if (active.isUtxo) {
      final spec = appState
          .effectiveUtxoNetwork(active.utxo!)
          .copyWith(indexerBase: url);
      final probe = await UtxoService(
        killSwitch: () => appState.networkKillSwitch,
      ).testNode(spec);
      return _NativeProbeResult(
        probe.latencyMs,
        probe.height == null ? '' : 'block ${probe.height}',
      );
    }
    if (active.isXrp) {
      final spec = appState
          .effectiveXrpNetwork(active.xrp!)
          .copyWith(rpcUrl: url);
      final service = XrpService(
        network: spec,
        killSwitch: () => appState.networkKillSwitch,
      );
      try {
        final probe = await service.testNode();
        return _NativeProbeResult(probe.latencyMs, probe.serverState);
      } finally {
        service.dispose();
      }
    }
    if (active.isTron) {
      final spec = appState
          .effectiveTronNetwork(active.tron!)
          .copyWith(rpcUrl: url);
      final service = TronService(
        network: spec,
        killSwitch: () => appState.networkKillSwitch,
      );
      try {
        final probe = await service.testNode();
        return _NativeProbeResult(
          probe.latencyMs,
          'block ${probe.blockNumber}',
        );
      } finally {
        service.dispose();
      }
    }
    if (active.isTon) {
      final spec = appState
          .effectiveTonNetwork(active.ton!)
          .copyWith(rpcUrl: url);
      final service = TonService(
        network: spec,
        killSwitch: () => appState.networkKillSwitch,
      );
      try {
        final probe = await service.testNode();
        return _NativeProbeResult(
          probe.latencyMs,
          'masterchain ${probe.blockSeqno}',
        );
      } finally {
        service.dispose();
      }
    }
    final spec = appState
        .effectiveSolanaNetwork(active.solana!)
        .copyWith(rpcUrl: url);
    final service = SolanaService(
      network: spec,
      killSwitch: () => appState.networkKillSwitch,
    );
    try {
      final probe = await service.testNode();
      return _NativeProbeResult(probe.latencyMs, '');
    } finally {
      service.dispose();
    }
  }

  void _stopNativeLive() {
    _nativeLiveTimer?.cancel();
    _nativeLiveTimer = null;
    _nativeLiveKey = null;
    _nativeLiveUrl = null;
  }

  void _startNativeLive(WalletNetwork active) {
    if (appState.networkKillSwitch || appState.coldMode) {
      showInfo(context, 'Network access is blocked. No request was sent.');
      return;
    }
    final url = _nativeRpcController.text.trim();
    if (!nativeProbeUrlAllowed(url)) {
      showInfo(context, 'Use an HTTPS URL or a local HTTP URL.');
      return;
    }
    setState(() {
      _nativeLiveKey = active.key;
      _nativeLiveUrl = url;
      _nativeLiveTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (!mounted) return;
        if (appState.tab != 4 ||
            appState.activeNetwork.key != _nativeLiveKey ||
            appState.networkKillSwitch ||
            appState.coldMode ||
            _nativeRpcController.text.trim() != _nativeLiveUrl) {
          setState(_stopNativeLive);
          return;
        }
        unawaited(_runNativeSpeedTest(active, silent: true));
      });
    });
    unawaited(_runNativeSpeedTest(active, silent: true));
  }

  Future<void> _runNativeSpeedTest(
    WalletNetwork active, {
    bool silent = false,
  }) async {
    if (_nativeSpeedBusy) return;
    if (appState.networkKillSwitch) {
      showInfo(context, 'The network kill switch is on. No request was sent.');
      return;
    }
    if (appState.coldMode) {
      showInfo(
        context,
        'Cold-signer mode blocks network requests. No request was sent.',
      );
      return;
    }
    final url = _nativeRpcController.text.trim();
    setState(() {
      _nativeSpeedBusy = true;
      _nativeSpeedSummary = null;
      _nativeSpeedKey = active.key;
    });
    final latencies = <int>[];
    var lastError = '';
    try {
      for (var attempt = 0; attempt < 3; attempt++) {
        if (!mounted) return;
        if (silent &&
            (_nativeLiveTimer == null ||
                appState.tab != 4 ||
                appState.activeNetwork.key != active.key ||
                _nativeRpcController.text.trim() != url ||
                appState.networkKillSwitch ||
                appState.coldMode)) {
          if (mounted) setState(() => _nativeSpeedBusy = false);
          return;
        }
        try {
          final probe = await _probeNativeNode(active, url);
          latencies.add(probe.latencyMs);
        } catch (error) {
          lastError = '$error';
        }
        if (attempt < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
      }
      final summary = NativeSpeedTestSummary.fromLatencies(
        latencies,
        attempts: 3,
      );
      if (!mounted) return;
      setState(() {
        _nativeSpeedBusy = false;
        _nativeSpeedSummary = summary;
      });
      if (silent) return;
      if (summary.successes == 0) {
        showError(
          context,
          lastError.isEmpty ? 'No probe succeeded.' : lastError,
        );
      } else {
        showInfo(
          context,
          '${summary.successes}/3 succeeded · '
          'min ${summary.minMs} ms · avg ${summary.avgMs} ms · '
          'max ${summary.maxMs} ms.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _nativeSpeedBusy = false);
        if (!silent) showError(context, error);
      }
    }
  }

  Widget _nativeNodeActivityCard(WalletNetwork active) {
    final chain = _nativeLogChain(active);
    final summary = _nativeSpeedKey == active.key ? _nativeSpeedSummary : null;
    final scheme = Theme.of(context).colorScheme;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Recent node requests'),
          Text(
            'Last 10 requests for ${active.shortName}. Metadata only: time, '
            'method, latency and result. No URLs, addresses, keys or request '
            'bodies are stored.',
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          AnimatedBuilder(
            animation: NativeNodeLog.instance,
            builder: (context, _) {
              final entries = NativeNodeLog.instance.forChain(chain, limit: 10);
              if (entries.isEmpty) {
                return Text(
                  'No requests recorded yet.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onSurfaceVariant,
                  ),
                );
              }
              return Column(
                children: [for (final entry in entries) _nativeLogRow(entry)],
              );
            },
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => NativeNodeLog.instance.clearChain(chain),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Clear log'),
              ),
              FilledButton.icon(
                onPressed: _nativeSpeedBusy
                    ? null
                    : () => _runNativeSpeedTest(active),
                icon: _nativeSpeedBusy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.speed, size: 18),
                label: Text(_nativeSpeedBusy ? 'Testing…' : 'Speed test'),
              ),
              OutlinedButton.icon(
                onPressed: _nativeLiveTimer == null
                    ? () => _startNativeLive(active)
                    : () => setState(_stopNativeLive),
                icon: Icon(
                  _nativeLiveTimer == null ? Icons.play_arrow : Icons.stop,
                ),
                label: Text(
                  _nativeLiveTimer == null
                      ? 'Start live test'
                      : 'Stop live test',
                ),
              ),
            ],
          ),
          if (_nativeLiveTimer != null)
            Text(
              'Live test: up to three probes every 15 seconds.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          if (summary != null) ...[
            const SizedBox(height: 8),
            Text(
              summary.successes == 0
                  ? '0/3 probes succeeded. Check the endpoint and try again.'
                  : '3 sequential probes · ${summary.successes}/3 succeeded · '
                        'min ${summary.minMs} ms · avg ${summary.avgMs} ms · '
                        'max ${summary.maxMs} ms',
              style: TextStyle(
                fontSize: 12.5,
                color: summary.successes == 0 ? scheme.error : scheme.onSurface,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _nativeLogRow(NativeNodeLogEntry entry) {
    final scheme = Theme.of(context).colorScheme;
    final color = entry.ok ? const Color(0xFF4CAF50) : scheme.error;
    final time = _nativeLogTime(entry.timestamp);
    return Semantics(
      container: true,
      label:
          '${entry.ok ? 'OK' : 'Failed'}, ${entry.method}, '
          '${entry.latencyMs} milliseconds, $time',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Icon(
                entry.ok ? Icons.check_circle_outline : Icons.error_outline,
                size: 16,
                color: color,
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 58,
                child: Text(
                  time,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  entry.method,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${entry.latencyMs} ms',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(width: 6),
              Text(
                entry.ok ? 'OK' : 'FAIL',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _nodesSection() {
    final active = appState.activeNetwork;
    if (!active.isEvm) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _nativeRpcSection(active),
          const SizedBox(height: 14),
          _nativeNodeActivityCard(active),
        ],
      );
    }
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('RPC nodes'),
          const SizedBox(height: 8),
          const Text(
            'These nodes answer balance, block and history requests. Each one '
            'is pinned to one chain: BNB mainnet/testnet or Ethereum '
            'mainnet/Sepolia. A BNB node is never used as an Ethereum node. '
            'Toggle a node off to stop using it. List order is priority order; '
            'use the arrow actions to move a node.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
          ),
          const SizedBox(height: 6),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Use only this node (strict)'),
            subtitle: Text(
              appState.strictNodeMode
                  ? 'Every network request goes to the selected node only. '
                        'There is no fallback. If it is unavailable, nothing '
                        'is sent.'
                  : 'The selected node is preferred, but built-in public nodes '
                        'may be used to check fees and receipts.',
              style: const TextStyle(fontSize: 12),
            ),
            value: appState.strictNodeMode,
            onChanged: (value) => appState.setStrictNodeMode(value),
            secondary: Icon(
              Icons.looks_one_outlined,
              color: appState.strictNodeMode
                  ? const Color(0xFFF0B90B)
                  : Color(0xFF808080),
            ),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Allow public HTTP RPC (insecure)'),
            subtitle: const Text(
              'Off by default. HTTPS, localhost/LAN and .onion HTTP do not '
              'need this. A public http:// node sends requests in the clear; '
              'use it only on a trusted network.',
              style: TextStyle(fontSize: 12),
            ),
            value: appState.allowInsecureHttp,
            onChanged: (value) async {
              await appState.setAllowInsecureHttp(value);
              if (mounted) setState(() {});
            },
            secondary: Icon(
              Icons.http,
              color: appState.allowInsecureHttp
                  ? const Color(0xFFF0B90B)
                  : const Color(0xFF808080),
            ),
          ),
          const SizedBox(height: 6),
          if (appState.currentNetworkNodes.isEmpty)
            const Text(
              'No saved nodes for this network. The default public node is '
              'used until you add one.',
              style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
            )
          else
            for (var i = 0; i < appState.nodes.length; i++)
              if (appState.nodes[i].network == appState.rpc.network)
                _nodeRow(index: i, node: appState.nodes[i]),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _addNodeFlow,
                icon: const Icon(Icons.add),
                label: const Text('Add node…'),
              ),
              OutlinedButton.icon(
                onPressed: _importNodesFlow,
                icon: const Icon(Icons.move_to_inbox_outlined),
                label: const Text('Import nodes…'),
              ),
              OutlinedButton.icon(
                onPressed: _exportNodesFlow,
                icon: const Icon(Icons.drive_file_move_outlined),
                label: const Text('Export nodes'),
              ),
              OutlinedButton.icon(
                onPressed: _confirmResetNodes,
                icon: const Icon(Icons.restart_alt),
                label: const Text('Reset to official list'),
              ),
            ],
          ),
          if (appState.nodes.length - appState.currentNetworkNodes.length > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${appState.nodes.length - appState.currentNetworkNodes.length} '
                'more node(s) belong to the other network. Switch networks to '
                'see them.',
                style: const TextStyle(color: Color(0xFF808080), fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _addNodeFlow() async {
    final label = await promptText(
      context,
      title: 'Add node',
      label: 'Friendly name (e.g. My home node)',
    );
    if (label == null || !mounted) return;
    final url = await promptText(
      context,
      title: 'Add node',
      label: 'Address — https:// (http:// needs opt-in for public hosts)',
      validator: (v) =>
          nodeUrlAllowed(
            v.trim(),
            allowPublicHttp: AppStorage.allowInsecureHttp,
          )
          ? null
          : 'Use HTTPS, localhost/LAN HTTP, or enable public HTTP in Settings '
                'first.',
    );
    if (url == null || !mounted) return;
    if (!appState.isNodeWarned(url.trim())) {
      final understood = await confirmDialog(
        context,
        title: 'What this node can see',
        message:
            'A node you add can see your IP address (unless you route through '
            'Tor) and every request you send it, including balances, fees and '
            'blocks. It can associate those requests with one another.\n'
            'It cannot see your keys, recovery phrase, password or signed '
            'transaction until you broadcast one.\n'
            'This notice will not be shown again for this address.',
        confirmLabel: 'I understand',
      );
      if (!understood) return;
      await appState.markNodeWarned(url.trim());
    }
    try {
      await appState.addNode(label.trim(), url.trim());
      if (mounted) {
        showInfo(
          context,
          'Saved "${label.trim()}". Test it before trusting it.',
        );
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  /// §10d import: paste a JSON node list; safe URLs only, duplicates skipped,
  /// anything malformed refuses the WHOLE import (fail closed).
  Future<void> _importNodesFlow() async {
    final raw = await promptText(
      context,
      title: 'Import doors',
      label: 'Paste the JSON node list',
      keyboardType: TextInputType.url,
    );
    if (raw == null || raw.trim().isEmpty || !mounted) return;
    try {
      final added = await appState.importNodes(raw.trim());
      if (mounted) {
        showInfo(
          context,
          added == 0
              ? 'Nothing new — every door in that list was already saved.'
              : '$added door(s) imported.',
        );
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  /// §10d export: the book holds no secrets, so the JSON goes to the
  /// clipboard with a plain-words heads-up.
  Future<void> _exportNodesFlow() async {
    if (appState.nodes.isEmpty) {
      showInfo(context, 'The phone book is empty — nothing to export.');
      return;
    }
    final json = appState.exportNodesJson();
    if (!mounted) return;
    final understood = await confirmDialog(
      context,
      title: 'Export doors',
      message:
          'Names and public addresses only — the phone book holds no secrets. '
          'The list goes to the clipboard as JSON; paste it into a file or '
          'another device\'s import dialog.',
      confirmLabel: 'Copy JSON',
    );
    if (!understood || !mounted) return;
    await copyText(context, json, 'Node list');
  }

  Future<void> _confirmResetNodes() async {
    final confirmed = await promptText(
      context,
      title: 'Reset node list?',
      label: 'Type RESET to confirm',
      validator: (v) => v.trim() == 'RESET' ? null : 'Type RESET exactly.',
    );
    if (confirmed == null || !mounted) return;
    await appState.resetNodesToDefaults();
    if (mounted) showInfo(context, 'Back to the official doors.');
  }

  /// The §10d "Full test" dialog: every checklist item with ✔/⚠ and what was
  /// actually seen. Blocking rows (address policy / answers / right chain)
  /// gate the use button; the rest explain themselves as warnings. A test
  /// never sends anything. [onUse] is what "Use this door" does (activate a
  /// book entry, or connect to a hand-typed URL); null hides the button.
  Future<void> _showNodeChecklist(
    BuildContext dialogContext,
    String label,
    List<NodeCheckRow> rows, {
    Future<void> Function()? onUse,
    String useNote = 'Now talking through that door.',
  }) {
    final blocking = rows
        .where(
          (r) =>
              !r.ok &&
              (r.label == 'Right chain' ||
                  r.label == 'Answers at all' ||
                  r.label == 'Address policy'),
        )
        .toList();
    return showDialog<bool>(
      context: dialogContext,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          blocking.isEmpty
              ? '✅ Checklist on $label'
              : '🛑 $label cannot be trusted',
        ),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    '${row.ok ? '✅' : '⚠️'} ${row.label} — ${row.detail}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: row.ok ? Color(0xFF6E6E6E) : Colors.orangeAccent,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                blocking.isEmpty
                    ? '⚠ marks are warnings, not blockers — each one explains '
                          'itself above. Tests never send anything: the broadcast '
                          'probe uses a deliberately invalid payload.'
                    : 'Fix the blocking check or pick another door — the wallet '
                          'refuses to use a door that is not on our chain or will '
                          'not answer.',
                style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
              ),
              ..._transportNote(),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              final report = StringBuffer()
                ..writeln('Node test: $label')
                ..writeln('Result: ${blocking.isEmpty ? 'PASS' : 'BLOCKED'}')
                ..writeln('');
              for (final row in rows) {
                report.writeln('${row.ok ? 'PASS' : 'WARN'} — ${row.label}');
                report.writeln('  ${row.detail}');
              }
              Clipboard.setData(ClipboardData(text: report.toString()));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Full node test report copied.')),
              );
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy full report'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
          if (blocking.isEmpty && onUse != null)
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Use this door'),
            ),
        ],
      ),
    ).then((use) async {
      if (use == true && onUse != null) {
        try {
          await onUse();
          if (mounted) showInfo(context, useNote);
        } catch (error) {
          if (mounted) showError(context, error);
        }
      }
    });
  }

  List<Widget> _transportNote() => [
    const SizedBox(height: 6),
    Text(
      appState.rpc.routeDescription,
      style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
    ),
  ];

  /// One phone-book row: status, name, host, an on/off switch (a disabled
  /// door is never asked anything), and the actions (test / edit / use /
  /// remove / move up / move down).
  Widget _nodeRow({required int index, required RpcNode node}) {
    final active = appState.isNodeActive(node);
    final transportLabel = _transportLabel(node);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        active
            ? Icons.check_circle
            : node.enabled
            ? Icons.router
            : Icons.link_off,
        color: active
            ? const Color(0xFFF0B90B)
            : node.enabled
            ? Color(0xFF808080)
            : Color(0xFF8E8E8E),
      ),
      title: Text(
        node.label,
        style: TextStyle(
          color: node.enabled
              ? Theme.of(context).colorScheme.onSurface
              : const Color(0xFF808080),
          decoration: node.enabled ? null : TextDecoration.lineThrough,
        ),
      ),
      subtitle: Text(
        '${Uri.tryParse(node.url)?.host ?? node.url}'
        '${active ? ' — active' : ''}'
        '${node.enabled ? '' : ' — disabled'}'
        '\nTransport: $transportLabel',
        style: TextStyle(
          color: active && node.enabled
              ? Theme.of(context).colorScheme.onSurface
              : const Color(0xFF6E6E6E),
          fontSize: 12,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Per-node transport selector
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: DropdownButton<NodeTransport>(
              value: node.transport,
              underline: Container(),
              dropdownColor: Theme.of(context)
                  .colorScheme
                  .surfaceContainerHighest,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 12,
              ),
              icon: const Icon(
                Icons.arrow_drop_down,
                color: Color(0xFF6E6E6E),
                size: 20,
              ),
              items: NodeTransport.values
                  .map(
                    (t) => DropdownMenuItem(
                      value: t,
                      child: Text(_transportLabelFromEnum(t)),
                    ),
                  )
                  .toList(),
              onChanged: (value) async {
                if (value == null) return;
                if (value == NodeTransport.customProxy ||
                    value == NodeTransport.httpConnect) {
                  // These routes are unusable without an endpoint. Ask for it
                  // now instead of leaving a fail-closed node behind.
                  await _editNodeTransport(index, node, preset: value);
                } else {
                  await appState.setNodeTransport(index, value);
                }
                if (context.mounted) setState(() {});
              },
            ),
          ),
          const SizedBox(width: 8),
          Transform.scale(
            scale: 0.72,
            child: Switch(
              value: node.enabled,
              activeThumbColor: const Color(0xFFF0B90B),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: (value) => appState.setNodeEnabled(index, value),
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (choice) async {
              switch (choice) {
                case 'activate':
                  final ok = await promptText(
                    context,
                    title: 'Use this node for everything?',
                    label: 'Type USE to confirm',
                    validator: (v) =>
                        v.trim() == 'USE' ? null : 'Type USE exactly.',
                  );
                  if (ok == null || !mounted) return;
                  try {
                    await appState.activateNode(node);
                    if (mounted) {
                      showInfo(context, 'Switched to ${node.label}.');
                    }
                  } catch (error) {
                    if (mounted) showError(context, error);
                  }
                  break;
                case 'test':
                  final rows = await appState.rpc.testNodeDeep(
                    node.url,
                    expectedNetwork: node.network,
                  );
                  if (!mounted) return;
                  await _showNodeChecklist(
                    context,
                    Uri.tryParse(node.url)?.host ?? node.url,
                    rows,
                    onUse: () => appState.activateNode(node),
                    useNote: 'Switched to ${node.label}.',
                  );
                  break;
                case 'up':
                  await appState.moveNode(index, -1);
                  break;
                case 'down':
                  await appState.moveNode(index, 1);
                  break;
                case 'edit':
                  final label = await promptText(
                    context,
                    title: 'Edit node',
                    label: 'Friendly name',
                    initialValue: node.label,
                    validator: (v) =>
                        v.trim().isEmpty ? 'Name required.' : null,
                  );
                  if (label == null || !mounted) return;
                  final url = await promptText(
                    context,
                    title: 'Edit node',
                    label: 'Address (https://; HTTP needs opt-in for public hosts)',
                    initialValue: node.url,
                    validator: (v) =>
                        nodeUrlAllowed(
                          v.trim(),
                          allowPublicHttp: AppStorage.allowInsecureHttp,
                        )
                        ? null
                        : 'Use HTTPS, localhost/LAN HTTP, or enable public '
                              'HTTP in Settings first.',
                  );
                  if (url == null || !mounted) return;
                  try {
                    await appState.editNode(index, label.trim(), url.trim());
                    if (mounted) {
                      showInfo(context, 'Phone book updated.');
                    }
                  } catch (error) {
                    if (mounted) showError(context, error);
                  }
                  break;
                case 'transport':
                  await _editNodeTransport(index, node);
                  break;
                case 'proxy':
                  await _editNodeTransport(
                    index,
                    node,
                    preset:
                        node.transport == NodeTransport.customProxy ||
                            node.transport == NodeTransport.httpConnect
                        ? node.transport
                        : NodeTransport.customProxy,
                  );
                  break;
                case 'auth':
                  await _editNodeAuth(index, node);
                  break;
                case 'pinning':
                  await _editNodePinning(index, node);
                  break;
                case 'selection':
                  await _editNodeSelection(index, node);
                  break;
                case 'remove':
                  final ok = await promptText(
                    context,
                    title: 'Remove "${node.label}"?',
                    label: 'Type DELETE to confirm',
                    validator: (v) =>
                        v.trim() == 'DELETE' ? null : 'Type DELETE exactly.',
                  );
                  if (ok == null || !mounted) return;
                  try {
                    await appState.deleteNode(index);
                    if (mounted) {
                      showInfo(context, '"${node.label}" removed.');
                    }
                  } catch (error) {
                    if (mounted) showError(context, error);
                  }
                  break;
              }
            },
            itemBuilder: (dialogContext) => const [
              PopupMenuItem(
                value: 'activate',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.push_pin_outlined),
                  title: Text('Use this door'),
                ),
              ),
              PopupMenuItem(
                value: 'test',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.checklist),
                  title: Text('Full test'),
                ),
              ),
              PopupMenuItem(
                value: 'up',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.arrow_upward),
                  title: Text('Move up'),
                ),
              ),
              PopupMenuItem(
                value: 'down',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.arrow_downward),
                  title: Text('Move down'),
                ),
              ),
              PopupMenuItem(
                value: 'edit',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.edit_outlined),
                  title: Text('Edit'),
                ),
              ),
              PopupMenuItem(
                value: 'transport',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.router),
                  title: Text('Change transport…'),
                ),
              ),
              PopupMenuItem(
                value: 'proxy',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.route),
                  title: Text('Proxy settings…'),
                ),
              ),
              PopupMenuItem(
                value: 'auth',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.security),
                  title: Text('Authentication (Bearer/Basic)'),
                ),
              ),
              PopupMenuItem(
                value: 'pinning',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.fingerprint),
                  title: Text('Certificate pinning (SPKI)'),
                ),
              ),
              PopupMenuItem(
                value: 'selection',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.tune),
                  title: Text('Selection mode / use for…'),
                ),
              ),
              PopupMenuItem(
                value: 'remove',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.delete_outline),
                  title: Text('Remove'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _testToken() async {
    final raw = _newTokenAddress.text.trim();
    if (!WalletCore.isValidAddress(raw)) {
      showError(context, 'Enter a valid contract address.');
      return;
    }
    final started = DateTime.now();
    final lines = <String>[
      'Token contract: $raw',
      'Network: ${appState.rpc.network} · chain ${appState.rpc.chainId}',
      'Started: ${started.toIso8601String()}',
      '',
    ];
    TokenInfo? meta;
    try {
      meta = await appState.rpc.tokenMeta(raw);
      lines
        ..add('Contract responded: YES')
        ..add('Symbol: ${meta.symbol}')
        ..add('Name: ${meta.name}')
        ..add('Decimals: ${meta.decimals}')
        ..add('Contract address normalized: ${meta.address}');
      final wallet = appState.address;
      if (wallet != null) {
        final balance = await appState.rpc.getTokenBalance(raw, wallet);
        lines
          ..add('Wallet: $wallet')
          ..add('Raw balance: $balance')
          ..add(
            'Formatted: ${WalletCore.formatUnits(balance, meta.decimals)} ${meta.symbol}',
          );
      } else {
        lines.add('Balance: unavailable (no wallet address is loaded).');
      }
      lines
        ..add('')
        ..add('RESULT: PASS — this is a real ERC-20/BEP-20 contract.');
    } catch (error) {
      lines
        ..add('RESULT: FAIL')
        ..add('Reason: $error');
    }
    final elapsed = DateTime.now().difference(started).inMilliseconds;
    lines.add('Elapsed: $elapsed ms');
    final report = lines.join('\n');
    final token = meta;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(token == null ? 'Token test failed' : 'Token test passed'),
        content: SizedBox(
          width: 620,
          child: SingleChildScrollView(
            child: SelectableText(
              report,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: report));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Full token test log copied.')),
              );
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy log'),
          ),
          if (token != null)
            FilledButton(
              onPressed: () async {
                await appState.addToken(token);
                _newTokenAddress.clear();
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                if (mounted) showInfo(context, '${token.symbol} added.');
              },
              child: const Text('Add this token'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _tokensSection() {
    final active = appState.activeNetwork;
    if (active.isSolana) return _solanaTokensSection(active);
    if (active.isTron) return _tronTokensSection(active);
    if (active.isTon) return _tonTokensSection(active);
    if (!active.isEvm) {
      return InfoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionTitle('Assets'),
            const SizedBox(height: 8),
            Text(
              '${active.name} uses its native asset. The registry below is '
              'currently EVM-only, so no token contract is invented for this '
              'network.',
              style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: ClipOval(
                child: Image.asset(
                  active.logoAsset,
                  width: 34,
                  height: 34,
                  errorBuilder: (_, _, _) => const Icon(Icons.paid, size: 30),
                ),
              ),
              title: Text(active.symbol),
              subtitle: Text('${active.familyLabel} · native asset'),
            ),
          ],
        ),
      );
    }
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('Custom tokens'),
          const SizedBox(height: 8),
          const Text(
            'Adds a token contract address to your balance list. Verified on-chain before saving.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SizedBox(
                width: 260,
                child: TextField(
                  controller: _newTokenAddress,
                  decoration: InputDecoration(
                    labelText: tr(context, 'Contract address'),
                    border: OutlineInputBorder(),
                  ),
                  autocorrect: false,
                  enableSuggestions: false,
                ),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final raw = _newTokenAddress.text.trim();
                  if (!WalletCore.isValidAddress(raw)) {
                    showError(context, 'Enter a valid contract address.');
                    return;
                  }
                  try {
                    final meta = await appState.rpc.tokenMeta(raw);
                    await appState.addToken(meta);
                    _newTokenAddress.clear();
                    if (mounted) {
                      showInfo(context, '${meta.symbol} added.');
                    }
                  } catch (error) {
                    if (mounted) showError(context, error);
                  }
                },
                icon: const Icon(Icons.add),
                label: const Text('Add'),
              ),
              OutlinedButton.icon(
                onPressed: _testToken,
                icon: const Icon(Icons.science_outlined),
                label: const Text('Test token'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final token in appState.customTokens)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: TokenLogo(token: token),
              title: Text(
                '${TokenRegistry.label(token)} · ${token.decimals} decimals',
              ),
              subtitle: Text(shortAddress(token.address)),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline, size: 18),
                onPressed: () {
                  final index = appState.customTokens.indexOf(token);
                  appState.removeToken(index);
                },
              ),
            ),
          const SizedBox(height: 14),
          const Divider(color: Color(0x33808080)),
          const SizedBox(height: 10),
          const Text(
            'Show or hide tokens',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          const Text(
            'Hiding only changes this screen and the send picker; the token '
            'and its on-chain balance stay exactly where they are. The chain '
            'native coin is always shown because it pays network fees.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12.5),
          ),
          for (final token in [
            TokenInfo(
              symbol: appState.rpc.chain.nativeSymbol,
              name: appState.rpc.chain.nativeName,
              address: '',
              decimals: 18,
              network: appState.rpc.network,
              native: true,
            ),
            ...appState.tokensForNetwork,
          ])
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                '${TokenRegistry.of(token).symbol} · ${TokenRegistry.of(token).name}',
              ),
              subtitle: token.native
                  ? const Text('Always shown')
                  : (TokenRegistry.of(token).warning != null
                        ? Text(
                            TokenRegistry.of(token).warning!,
                            style: const TextStyle(color: Colors.orangeAccent),
                          )
                        : Text(shortAddress(token.address))),
              secondary: TokenLogo(token: token, size: 24),
              value: !appState.isTokenHidden(token),
              onChanged: token.native
                  ? null
                  : (visible) => appState.setTokenHidden(token, !visible),
            ),
          const SizedBox(height: 14),
          const Divider(color: Color(0x33808080)),
          const SizedBox(height: 10),
          _tokenSourcesSection(),
        ],
      ),
    );
  }

  /// §10e — where contract addresses may be trusted from: shipped defaults
  /// (assets/token_sources.json), the 3-step checklist, the scam warning,
  /// a one-time notice, and the user's own editable links.
  Widget _tokenSourcesSection() {
    final userLinks = [for (final e in AppStorage.userTokenSources) Map.of(e)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Where to find contract addresses'),
        const SizedBox(height: 8),
        if (!AppStorage.tokenSourcesNoticeSeen) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0x22F0B90B),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'These links are starting points, not blessings: the wallet '
                  'ships them so you do not have to trust a search engine. '
                  'Verify on two of them and the issuer\'s own site before '
                  'adding anything.',
                  style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12.5),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () async {
                      await AppStorage.setTokenSourcesNoticeSeen();
                      setState(() {});
                    },
                    child: const Text(
                      'OK — don\'t show again',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        const Text(
          '① Look the token up on the chain explorer or the issuer\'s OFFICIAL site and '
          'copy the contract address.\n'
          '② Check the name, symbol and logo against the issuer\'s own page.\n'
          '③ Paste the address into the field above — the wallet verifies the '
          'contract on-chain (symbol, decimals, live) before saving it.',
          style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
        ),
        const SizedBox(height: 8),
        const Text(
          '⚠️ Fake "official" sites are the most common way tokens are faked. '
          'When two sources disagree, believe neither — check a third. One '
          'verification in the past is not a promise for the future.',
          style: TextStyle(color: Colors.orangeAccent, fontSize: 13),
        ),
        const SizedBox(height: 8),
        if (_tokenSources.isEmpty)
          const Text(
            '(The shipped source list could not be read from the app bundle — '
            'report this to jackh109867@gmail.com.)',
            style: TextStyle(color: Color(0xFF808080), fontSize: 12.5),
          )
        else
          for (final source in _tokenSources)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(
                Icons.verified_outlined,
                color: Color(0xFFF0B90B),
              ),
              title: Text(
                '${source['name'] ?? ''}',
                style: const TextStyle(fontSize: 14),
              ),
              subtitle: Text(
                '${source['description'] ?? ''}\n${source['url'] ?? ''}',
                style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
              ),
              isThreeLine: true,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: tr(context, 'Open in browser'),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    onPressed: () => _openSourceUrl('${source['url'] ?? ''}'),
                  ),
                  IconButton(
                    tooltip: tr(context, 'Copy link'),
                    icon: const Icon(Icons.copy, size: 18),
                    onPressed: () =>
                        copyText(context, '${source['url'] ?? ''}', 'Link'),
                  ),
                ],
              ),
            ),
        const SizedBox(height: 10),
        Text(
          userLinks.isEmpty
              ? 'Your trusted links: none yet. Add only links you have verified yourself.'
              : 'Your trusted links (add, reorder or remove):',
          style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
        ),
        for (var i = 0; i < userLinks.length; i++)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: const Icon(Icons.person, color: Color(0xFF808080)),
            title: Text(
              userLinks[i]['name'] ?? '',
              style: const TextStyle(fontSize: 14),
            ),
            subtitle: Text(
              userLinks[i]['url'] ?? '',
              style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_upward, size: 16),
                  onPressed: i == 0
                      ? null
                      : () async {
                          final link = userLinks.removeAt(i);
                          userLinks.insert(i - 1, link);
                          await AppStorage.setUserTokenSources(
                            List.of(userLinks),
                          );
                          setState(() {});
                        },
                ),
                IconButton(
                  icon: const Icon(Icons.arrow_downward, size: 16),
                  onPressed: i == userLinks.length - 1
                      ? null
                      : () async {
                          final link = userLinks.removeAt(i);
                          userLinks.insert(i + 1, link);
                          await AppStorage.setUserTokenSources(
                            List.of(userLinks),
                          );
                          setState(() {});
                        },
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 16),
                  onPressed: () async {
                    userLinks.removeAt(i);
                    await AppStorage.setUserTokenSources(List.of(userLinks));
                    setState(() {});
                    if (mounted) showInfo(context, 'Link removed.');
                  },
                ),
              ],
            ),
          ),
        const SizedBox(height: 4),
        OutlinedButton.icon(
          onPressed: () async {
            final name = await promptText(
              context,
              title: 'Add your own link',
              label: 'Name (e.g. Company X token page)',
            );
            if (name == null || name.trim().isEmpty || !mounted) return;
            final url = await promptText(
              context,
              title: 'Add your own link',
              label: 'URL (https:// only)',
              keyboardType: TextInputType.url,
              validator: (v) => v.trim().startsWith('https://')
                  ? null
                  : 'Only https:// links are accepted here.',
            );
            if (url == null || !mounted) return;
            final links = [
              for (final e in AppStorage.userTokenSources) Map.of(e),
            ];
            links.add({'name': name.trim(), 'url': url.trim()});
            await AppStorage.setUserTokenSources(List.of(links));
            setState(() {});
            if (mounted) showInfo(context, 'Link added to your own list.');
          },
          icon: const Icon(Icons.add_link),
          label: const Text('Add your own link…'),
        ),
      ],
    );
  }

  /// Opens a trusted source link on Linux; on other platforms (Android for
  /// now) the link is copied so the user has full control of their browser.
  Future<void> _openSourceUrl(String url) async {
    if (url.isEmpty) return;
    if (!allowExternalNetwork(context)) return;
    if (!url.startsWith('https://')) {
      if (mounted) showInfo(context, 'Only https links can be opened.');
      return;
    }
    try {
      if (Platform.isLinux) {
        await Process.run('xdg-open', [url]);
        if (mounted) showInfo(context, 'Opened $url in your browser.');
      } else {
        final opened = await launchUrl(
          Uri.parse(url),
          mode: LaunchMode.externalApplication,
        );
        if (mounted) {
          showInfo(
            context,
            opened
                ? 'Opened in your browser.'
                : 'Could not open the link. Copy it and paste it manually.',
          );
        }
      }
    } catch (error) {
      if (mounted) showError(context, 'Could not open the link: $error');
    }
  }

  Future<void> _testHistory() async {
    final wallet = appState.address;
    if (wallet == null) {
      showError(context, 'Unlock or load a wallet address first.');
      return;
    }
    if (appState.explorerKey == null) {
      showError(
        context,
        'Add an ${appState.rpc.chain.apiKeyHost} API key first.',
      );
      return;
    }
    final started = DateTime.now();
    try {
      final rows = await appState.rpc.history(wallet);
      final elapsed = DateTime.now().difference(started).inMilliseconds;
      final report = StringBuffer()
        ..writeln('${appState.rpc.chain.apiKeyHost} history test')
        ..writeln('Wallet: $wallet')
        ..writeln(
          'Network: ${appState.rpc.chain.name} (${appState.rpc.chain.chainId})',
        )
        ..writeln('API: ${appState.rpc.chain.apiBase}')
        ..writeln('Rows returned: ${rows.length}')
        ..writeln('Elapsed: $elapsed ms')
        ..writeln('');
      for (final row in rows.take(10)) {
        report
          ..writeln('Tx: ${row.hash}')
          ..writeln('  from: ${row.from}')
          ..writeln('  to: ${row.to}')
          ..writeln('  value (wei): ${row.value}')
          ..writeln('  timestamp: ${row.timestamp}')
          ..writeln('  status: ${row.isError ? 'FAILED' : 'OK'}');
      }
      report.writeln('');
      report.writeln('RESULT: PASS — the API key works and history was read.');
      final text = report.toString();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('History test passed'),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: SelectableText(
                text,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: text));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('History test log copied.')),
                );
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copy log'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) showError(context, 'History test failed: $error');
    }
  }

  Widget _solanaTokensSection(WalletNetwork active) {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('SPL tokens'),
          const SizedBox(height: 8),
          const Text(
            'Add a Solana SPL mint. The mint account is checked on-chain for '
            'its decimals before it is saved. USDT and USDC are built in.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
          ),
          const SizedBox(height: 8),
          for (final token in appState.solanaTokens)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: ClipOval(
                child: Image.asset(
                  token.logoAsset ?? 'assets/tokens/sol.png',
                  width: 28,
                  height: 28,
                  errorBuilder: (_, _, _) => const Icon(Icons.paid, size: 24),
                ),
              ),
              title: Text('${token.symbol} · ${token.name}'),
              subtitle: Text(
                '${token.mint} · ${token.decimals} decimals',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.5),
              ),
            ),
          const SizedBox(height: 8),
          TextField(
            controller: _solMint,
            decoration: const InputDecoration(
              labelText: 'SPL mint address',
              border: OutlineInputBorder(),
            ),
            autocorrect: false,
            enableSuggestions: false,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _solSymbol,
                  decoration: const InputDecoration(
                    labelText: 'Symbol',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _solName,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              final mint = _solMint.text.trim();
              final symbol = _solSymbol.text.trim().toUpperCase();
              final name = _solName.text.trim();
              if (symbol.isEmpty || name.isEmpty) {
                showError(context, 'Enter a symbol and a name.');
                return;
              }
              if (!RegExp(r'^[1-9A-HJ-NP-Za-km-z]{32,44}$').hasMatch(mint)) {
                showError(context, 'Enter a valid SPL mint address.');
                return;
              }
              try {
                final spec = appState.effectiveSolanaNetwork(active.solana!);
                final service = SolanaService(
                  network: spec,
                  killSwitch: () => appState.networkKillSwitch,
                );
                late final int decimals;
                try {
                  decimals = await service.mintDecimals(mint);
                } finally {
                  service.dispose();
                }
                await appState.addSolanaToken(
                  SolanaToken(
                    mint: mint,
                    symbol: symbol,
                    name: name,
                    decimals: decimals,
                  ),
                );
                _solMint.clear();
                _solSymbol.clear();
                _solName.clear();
                if (mounted) showInfo(context, '$symbol added.');
              } catch (error) {
                if (mounted) showError(context, error);
              }
            },
            icon: const Icon(Icons.add, size: 17),
            label: const Text('Add SPL token'),
          ),
        ],
      ),
    );
  }

  Widget _tronTokensSection(WalletNetwork active) {
    final network = appState.effectiveTronNetwork(active.tron!);
    final tokens = appState.tronTokensFor(network);
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('TRC20 tokens'),
          const SizedBox(height: 8),
          const Text(
            'Add a TRC20 contract. Its name, symbol and decimals are read '
            'from the contract before it is saved; no symbol or decimals are '
            'invented. USDT is built in on mainnet. Only add contracts you '
            'trust.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
          ),
          const SizedBox(height: 8),
          if (tokens.isEmpty)
            const Text(
              'No TRC20 tokens are enabled for this network. The built-in '
              'USDT token is mainnet-only; add a Nile contract below if needed.',
              style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
            )
          else
            for (final token in tokens)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: ClipOval(
                  child: token.logoAsset == null
                      ? const Icon(Icons.paid, size: 24)
                      : Image.asset(
                          token.logoAsset!,
                          width: 28,
                          height: 28,
                          errorBuilder: (_, _, _) =>
                              const Icon(Icons.paid, size: 24),
                        ),
                ),
                title: Text('${token.symbol} · ${token.name}'),
                subtitle: Text(
                  '${token.contract} · ${token.decimals} decimals'
                  '${token.isDefault ? ' · built in' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10.5),
                ),
              ),
          const SizedBox(height: 8),
          TextField(
            controller: _tronContract,
            decoration: const InputDecoration(
              labelText: 'TRC20 contract address',
              border: OutlineInputBorder(),
            ),
            autocorrect: false,
            enableSuggestions: false,
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              final contract = _tronContract.text.trim();
              if (!TronWallet.isValidAddress(contract)) {
                showError(context, 'Enter a valid Tron contract address.');
                return;
              }
              if (appState.tronTokens.any((t) => t.contract == contract)) {
                showError(context, 'This TRC20 contract is already listed.');
                return;
              }
              try {
                final service = TronService(
                  network: network,
                  killSwitch: () => appState.networkKillSwitch,
                );
                late final TronToken metadata;
                try {
                  metadata = await service.tokenMetadata(contract);
                } finally {
                  service.dispose();
                }
                await appState.addTronToken(metadata);
                _tronContract.clear();
                if (mounted) showInfo(context, '${metadata.symbol} added.');
              } catch (error) {
                if (mounted) showError(context, error);
              }
            },
            icon: const Icon(Icons.add, size: 17),
            label: const Text('Add TRC20 token'),
          ),
        ],
      ),
    );
  }

  Widget _tonTokensSection(WalletNetwork active) {
    final network = appState.effectiveTonNetwork(active.ton!);
    final tokens = appState.tonTokensFor(network);
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('Jettons'),
          const SizedBox(height: 8),
          const Text(
            'Add a jetton master. Its name, symbol and decimals are read from '
            'the master metadata before it is saved; no symbol or decimals '
            'are invented. USDT is built in on mainnet. Only add masters you '
            'trust.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
          ),
          const SizedBox(height: 8),
          if (tokens.isEmpty)
            const Text(
              'No jettons are enabled for this network. The built-in USDT is '
              'mainnet-only; add a testnet jetton master below if needed.',
              style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
            )
          else
            for (final token in tokens)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: ClipOval(
                  child: token.logoAsset == null
                      ? const Icon(Icons.paid, size: 24)
                      : Image.asset(
                          token.logoAsset!,
                          width: 28,
                          height: 28,
                          errorBuilder: (_, _, _) =>
                              const Icon(Icons.paid, size: 24),
                        ),
                ),
                title: Text('${token.symbol} · ${token.name}'),
                subtitle: Text(
                  '${token.master} · ${token.decimals} decimals'
                  '${token.isDefault ? ' · built in' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10.5),
                ),
              ),
          const SizedBox(height: 8),
          TextField(
            controller: _tonJettonMaster,
            decoration: const InputDecoration(
              labelText: 'Jetton master address',
              border: OutlineInputBorder(),
            ),
            autocorrect: false,
            enableSuggestions: false,
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              final master = _tonJettonMaster.text.trim();
              if (!TonWallet.isValidAddress(master, network)) {
                showError(context, 'Enter a valid TON jetton master address.');
                return;
              }
              if (appState.tonTokens.any((t) => t.master == master)) {
                showError(context, 'This jetton master is already listed.');
                return;
              }
              try {
                final service = TonService(
                  network: network,
                  killSwitch: () => appState.networkKillSwitch,
                );
                late final TonToken metadata;
                try {
                  metadata = await service.jettonMetadata(master);
                } finally {
                  service.dispose();
                }
                await appState.addTonToken(metadata);
                _tonJettonMaster.clear();
                if (mounted) showInfo(context, '${metadata.symbol} added.');
              } catch (error) {
                if (mounted) showError(context, error);
              }
            },
            icon: const Icon(Icons.add, size: 17),
            label: const Text('Add jetton'),
          ),
        ],
      ),
    );
  }

  Widget _historyKeySection() {
    if (!appState.activeNetwork.isEvm) {
      final active = appState.activeNetwork;
      return InfoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionTitle('Transaction history'),
            const SizedBox(height: 8),
            Text(
              active.isTon
                  ? 'History for TON comes from the TonCenter v2 '
                        'getTransactions method on the selected node. No '
                        'explorer API key is needed.'
                  : active.isTron
                  ? 'History for Tron comes from the TronGrid v1 '
                        'accounts/{address}/transactions endpoint on the '
                        'selected node. No explorer API key is needed.'
                  : 'History for ${active.name} comes from the selected '
                        '${active.isUtxo ? 'indexer' : 'RPC node'} and the '
                        'public ledger. No explorer API key is needed for '
                        'this network.',
              style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
            ),
          ],
        ),
      );
    }
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('Transaction history'),
          const SizedBox(height: 8),
          Text(
            'History uses the selected chain explorer API '
            '(${appState.rpc.chain.apiKeyHost}). You need a free API key; the '
            'free tier is enough for normal account history. Each chain keeps '
            'its own key. The key is stored in secure on-device storage and is '
            'never exported with the wallet. Without a key, the wallet still '
            'works; only explorer history is unavailable.',
            style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () {
                  if (!allowExternalNetwork(context)) return;
                  Process.run('xdg-open', [appState.rpc.chain.apiKeyUrl]);
                },
                icon: const Icon(Icons.open_in_new, size: 16),
                label: Text('Open ${appState.rpc.chain.apiKeyHost} API keys'),
              ),
              OutlinedButton.icon(
                onPressed: _testHistory,
                icon: const Icon(Icons.fact_check_outlined, size: 16),
                label: const Text('Test history now'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (appState.explorerKey == null) ...[
            OutlinedButton.icon(
              onPressed: () async {
                final key = await promptText(
                  context,
                  title: '${appState.rpc.chain.apiKeyHost} API key',
                  label: 'API key (hidden)',
                  obscure: true,
                );
                if (key == null || key.isEmpty || !mounted) return;
                await appState.setExplorerKey(appState.rpc.network, key);
                if (!mounted) return;
                showInfo(context, 'API key saved.');
              },
              icon: const Icon(Icons.add),
              label: const Text('Add API key'),
            ),
          ] else ...[
            Text(
              'API key configured (hidden).',
              style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () =>
                  appState.setExplorerKey(appState.rpc.network, null),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Remove API key'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _priceSection() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('USD price source'),
          const SizedBox(height: 8),
          const Text(
            'The provider receives only fixed coin symbols/IDs — never your '
            'address, balance, vault, device model or timezone. Pinning one '
            'provider means the wallet will not silently switch to another.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: appState.priceProvider,
            isExpanded: true,
            menuMaxHeight: 360,
            decoration: const InputDecoration(
              labelText: 'Preferred provider',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final provider in PriceService.providers)
                DropdownMenuItem(
                  value: provider,
                  child: Text(PriceService.providerLabel(provider)),
                ),
            ],
            onChanged: (value) {
              if (value == null) return;
              appState.setPriceProvider(value);
              setState(() {});
            },
          ),
          const SizedBox(height: 8),
          Text(
            'Last update: '
            '${PriceService.instance.fetchedAt?.toLocal().toString() ?? 'not yet'}'
            '${PriceService.instance.stale ? ' (stale)' : ''}'
            '${PriceService.instance.lastError == null ? '' : ' · ${PriceService.instance.lastError}'}',
            style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
          ),
          const SizedBox(height: 10),
          _priceKeyRow('coinmarketcap', 'CoinMarketCap API key'),
          const SizedBox(height: 6),
          _priceKeyRow('coingecko', 'CoinGecko demo API key'),
        ],
      ),
    );
  }

  Widget _priceKeyRow(String provider, String label) {
    return FutureBuilder<String?>(
      future: appState.priceApiKey(provider),
      builder: (context, snapshot) {
        final hasKey = (snapshot.data ?? '').isNotEmpty;
        return Row(
          children: [
            Expanded(
              child: Text(
                hasKey ? '$label configured (hidden).' : '$label optional.',
                style: const TextStyle(
                  color: Color(0xFF6E6E6E),
                  fontSize: 12.5,
                ),
              ),
            ),
            TextButton(
              onPressed: () async {
                final key = await promptText(
                  context,
                  title: label,
                  label: 'API key (hidden)',
                  obscure: true,
                );
                if (key == null || key.isEmpty || !context.mounted) return;
                await appState.setPriceApiKey(provider, key);
                if (!context.mounted) return;
                setState(() {});
                showInfo(context, 'Price API key saved.');
              },
              child: Text(hasKey ? 'Replace' : 'Add'),
            ),
            if (hasKey)
              TextButton(
                onPressed: () async {
                  await appState.setPriceApiKey(provider, null);
                  if (!context.mounted) return;
                  setState(() {});
                  showInfo(context, 'Price API key removed.');
                },
                child: const Text('Remove'),
              ),
          ],
        );
      },
    );
  }

  Widget _appearanceSection() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('Display'),
          const SizedBox(height: 4),
          const Text(
            'Lite mode keeps the same facts and honest states but removes the '
            'pulsing animation and shortens list motion — useful on a weak '
            'device or when animations are distracting.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12.5),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Lite mode'),
            subtitle: const Text(
              'No pulse; static state icons and progress bar',
            ),
            value: appState.liteMode,
            onChanged: appState.setLiteMode,
          ),
          const Divider(height: 24),
          const Text(
            'Theme affects the entire app. AMOLED black saves power on OLED screens.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12.5),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Theme'),
            subtitle: Text(
              _themeLabel(appState.themeModeIndex),
              style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _showThemeDialog(context),
          ),
          const Divider(height: 24),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show USD values'),
            subtitle: const Text(
              'Fetches public prices from CoinMarketCap, CoinGecko, Binance, or '
              'Coinbase. The request contains only fixed coin symbols — never '
              'your address, balance, or wallet.',
            ),
            value: appState.showUsd,
            onChanged: (value) async {
              await appState.setShowUsd(value);
              if (value) {
                unawaited(PriceService.instance.refresh(force: true));
              }
              if (mounted) setState(() {});
            },
          ),
          const Divider(height: 24),
          Text(
            'The app language is English. This keeps wallet and security '
            'instructions exact and avoids partial translations.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }

  String _themeLabel(int index) {
    switch (index) {
      case 1:
        return 'Light';
      case 2:
        return 'Dark';
      case 3:
        return 'AMOLED black';
      default:
        return 'System default';
    }
  }

  Future<void> _showThemeDialog(BuildContext context) async {
    final theme = await showDialog<int>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Select theme'),
        children: [
          RadioGroup<int>(
            groupValue: appState.themeModeIndex,
            onChanged: (value) => Navigator.pop(dialogContext, value),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RadioListTile<int>(
                  title: const Text('System default'),
                  value: 0,
                ),
                RadioListTile<int>(title: const Text('Light'), value: 1),
                RadioListTile<int>(title: const Text('Dark'), value: 2),
                RadioListTile<int>(title: const Text('AMOLED black'), value: 3),
              ],
            ),
          ),
        ],
      ),
    );
    if (theme != null) {
      await appState.setThemeMode(theme);
    }
  }

  Future<String?> _pickBackupPath({required bool save}) async {
    final home = Platform.environment['HOME'] ?? '';
    try {
      final result = await Process.run('zenity', [
        '--file-selection',
        if (save) '--save',
        if (save) '--confirm-overwrite',
        if (save) '--filename=$home/x-wallet-backup.bnb',
      ]);
      if (result.exitCode == 0) {
        final path = '${result.stdout}'.trim();
        if (path.isNotEmpty) return path;
      }
    } catch (_) {
      // Fall through to a typed path.
    }
    if (!mounted) return null;
    return promptText(
      context,
      title: save ? 'Backup file path' : 'Backup file to restore',
      label: 'Absolute path',
      hintText: save
          ? '$home/x-wallet-backup.bnb'
          : '$home/x-wallet-backup.bnb',
      validator: (value) => value.trim().isEmpty ? 'Path required' : null,
    );
  }

  Future<void> _exportBackup() async {
    if (PlatformFiles.isAndroid) {
      final password = await promptText(
        context,
        title: 'Export portable backup',
        label: 'Vault password (also protects the backup)',
        obscure: true,
        validator: (value) => value.isEmpty ? 'Password required' : null,
      );
      if (password == null || !mounted) return;
      try {
        final blob = await appState.exportVaultBlob(password);
        final saved = await PlatformFiles.saveText('x-wallet-backup.bnb', blob);
        if (mounted) {
          showInfo(
            context,
            saved ? 'Encrypted backup saved.' : 'Save cancelled.',
          );
        }
      } catch (error) {
        if (mounted) showError(context, 'Backup failed: $error');
      }
      return;
    }
    final path = await _pickBackupPath(save: true);
    if (path == null || !mounted) return;
    final password = await promptText(
      context,
      title: 'Export portable backup',
      label: 'Vault password (also protects the backup)',
      obscure: true,
      validator: (value) => value.isEmpty ? 'Password required' : null,
    );
    if (password == null || !mounted) return;
    try {
      await appState.exportVault(password, path);
      if (mounted) showInfo(context, 'Encrypted backup written to $path.');
    } catch (error) {
      if (mounted) showError(context, 'Backup failed: $error');
    }
  }

  Future<void> _restoreBackup() async {
    String? path;
    File? temporary;
    if (PlatformFiles.isAndroid) {
      final bytes = await PlatformFiles.openBytes();
      if (bytes == null || !mounted) return;
      temporary = File(
        '${Directory.systemTemp.path}/x-wallet-restore-${DateTime.now().microsecondsSinceEpoch}.bnb',
      );
      await temporary.writeAsBytes(bytes, flush: true);
      path = temporary.path;
    } else {
      path = await _pickBackupPath(save: false);
    }
    if (path == null || !mounted) return;
    final password = await promptText(
      context,
      title: 'Restore encrypted backup',
      label: 'Backup password',
      obscure: true,
      validator: (value) => value.isEmpty ? 'Password required' : null,
    );
    if (password == null || !mounted) return;
    final confirmed = await confirmDialog(
      context,
      title: 'Replace the active vault?',
      message:
          'The selected backup is portable and can be restored on any device '
          'with its password. It will replace the active vault only after its '
          'password and integrity are verified. Keep a copy of the current '
          'vault if you are unsure.',
      confirmLabel: 'Restore backup',
    );
    if (!confirmed || !mounted) return;
    try {
      await appState.importVault(
        path,
        password: password,
        confirmReplace: true,
      );
      if (mounted) {
        showInfo(
          context,
          PlatformFiles.isAndroid
              ? 'Backup restored.'
              : 'Backup restored from $path.',
        );
      }
    } catch (error) {
      if (mounted) showError(context, 'Restore failed: $error');
    } finally {
      if (temporary != null && await temporary.exists()) {
        await temporary.delete();
      }
    }
  }

  Future<void> _changeVaultPath() async {
    final path = await promptText(
      context,
      title: 'Move encrypted vault',
      label: 'New absolute vault file path',
      hintText: tr(context, '/home/you/secure/x-wallet-vault.bnb'),
      validator: (value) => value.trim().isEmpty ? 'Path required' : null,
    );
    if (path == null || !mounted) return;
    final password = await promptText(
      context,
      title: 'Confirm vault password',
      label: 'Vault password',
      obscure: true,
      validator: (value) => value.isEmpty ? 'Password required' : null,
    );
    if (password == null || !mounted) return;
    try {
      await appState.moveVault(password, path.trim());
      if (mounted) showInfo(context, 'Vault moved to ${path.trim()}.');
    } catch (error) {
      if (mounted) showError(context, 'Vault move failed: $error');
    }
  }

  Future<void> _resetVaultPath() async {
    try {
      await appState.resetVaultPath();
      if (mounted) showInfo(context, 'Vault location reset to the default.');
    } catch (error) {
      if (mounted) showError(context, 'Could not reset vault location: $error');
    }
  }

  Widget _vaultsSection() {
    final vaults = appState.vaults;
    final scheme = Theme.of(context).colorScheme;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Vaults'),
          const SizedBox(height: 8),
          Text(
            'Each vault is a separate encrypted file with its own password '
            'and its own wallets. Up to ${AppState.maxVaults} vaults are '
            'supported. Switching vaults locks the current session.',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
          ),
          const SizedBox(height: 8),
          if (vaults.isEmpty)
            Text(
              'No vault is registered yet. Create one to get started.',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
            ),
          for (final vault in vaults)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                vault.id == appState.activeVaultId
                    ? Icons.lock_rounded
                    : Icons.lock_outline_rounded,
                color: vault.id == appState.activeVaultId
                    ? scheme.primary
                    : scheme.onSurfaceVariant,
              ),
              title: Text(
                vault.id == appState.activeVaultId
                    ? '${vault.label}  ·  Active'
                    : vault.label,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                vault.file,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11),
              ),
              trailing: PopupMenuButton<String>(
                tooltip: 'Vault actions',
                onSelected: (action) async {
                  switch (action) {
                    case 'switch':
                      await _switchVault(vault);
                    case 'rename':
                      await _renameVault(vault);
                    case 'delete':
                      await _deleteVault(vault);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'switch',
                    child: Text('Switch / unlock'),
                  ),
                  PopupMenuItem(value: 'rename', child: Text('Rename')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: vaults.length >= AppState.maxVaults
                    ? null
                    : _createVault,
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Create vault'),
              ),
              OutlinedButton.icon(
                onPressed: vaults.isEmpty ? null : _changeVaultPassword,
                icon: const Icon(Icons.key, size: 16),
                label: const Text('Change password'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _createVault() async {
    final label = await promptText(
      context,
      title: 'New vault',
      label: 'Vault name',
      initialValue: 'Vault ${appState.vaults.length + 1}',
      validator: (value) => value.trim().isEmpty ? 'Enter a vault name' : null,
    );
    if (label == null || !mounted) return;
    final password = await promptText(
      context,
      title: 'New vault password',
      label: 'Password',
      obscure: true,
      validator: (value) => value.isEmpty ? 'Password required' : null,
    );
    if (password == null || !mounted) return;
    final confirm = await promptText(
      context,
      title: 'Confirm password',
      label: 'Password again',
      obscure: true,
      validator: (value) => value == password ? null : 'Passwords do not match',
    );
    if (confirm == null || !mounted) return;
    try {
      await appState.createVault(label, password);
      if (mounted) {
        showInfo(context, 'Vault "$label" created. Unlock it to add a wallet.');
      }
    } catch (error) {
      if (mounted) showError(context, 'Could not create the vault: $error');
    }
  }

  Future<void> _switchVault(VaultEntry vault) async {
    final password = await promptText(
      context,
      title: 'Unlock "${vault.label}"',
      label: 'Vault password',
      obscure: true,
      validator: (value) => value.isEmpty ? 'Password required' : null,
    );
    if (password == null || !mounted) return;
    try {
      await appState.switchVault(vault.id, password);
      if (mounted) {
        showInfo(context, 'Switched to "${vault.label}".');
      }
    } catch (error) {
      if (mounted) showError(context, 'Could not switch vault: $error');
    }
  }

  Future<void> _renameVault(VaultEntry vault) async {
    final label = await promptText(
      context,
      title: 'Rename vault',
      label: 'Vault name',
      initialValue: vault.label,
      validator: (value) => value.trim().isEmpty ? 'Enter a vault name' : null,
    );
    if (label == null || !mounted) return;
    try {
      await appState.renameVault(vault.id, label);
      if (mounted) showInfo(context, 'Vault renamed.');
    } catch (error) {
      if (mounted) showError(context, 'Could not rename the vault: $error');
    }
  }

  Future<void> _deleteVault(VaultEntry vault) async {
    final confirmed = await confirmDialog(
      context,
      title: 'Delete "${vault.label}"?',
      message:
          'The vault file will be shredded. Only the recovery phrase or a '
          'portable backup can restore it. This cannot be undone.',
      confirmLabel: 'Continue',
    );
    if (!confirmed || !mounted) return;
    final password = await promptText(
      context,
      title: 'Confirm vault password',
      label: 'Vault password',
      obscure: true,
      validator: (value) => value.isEmpty ? 'Password required' : null,
    );
    if (password == null || !mounted) return;
    final typed = await promptText(
      context,
      title: 'Type DELETE to confirm',
      label: 'Confirmation',
      validator: (value) =>
          value.trim() == 'DELETE' ? null : 'Type DELETE exactly',
    );
    if (typed == null || !mounted) return;
    try {
      await appState.deleteVault(vault.id, password);
      if (mounted) showInfo(context, 'Vault "${vault.label}" deleted.');
    } catch (error) {
      if (mounted) showError(context, 'Could not delete the vault: $error');
    }
  }

  Future<void> _changeVaultPassword() async {
    final oldPassword = await promptText(
      context,
      title: 'Change vault password',
      label: 'Current password',
      obscure: true,
      validator: (value) => value.isEmpty ? 'Password required' : null,
    );
    if (oldPassword == null || !mounted) return;
    final newPassword = await promptText(
      context,
      title: 'New vault password',
      label: 'New password',
      obscure: true,
      validator: (value) => value.isEmpty ? 'Password required' : null,
    );
    if (newPassword == null || !mounted) return;
    final confirm = await promptText(
      context,
      title: 'Confirm new password',
      label: 'New password again',
      obscure: true,
      validator: (value) =>
          value == newPassword ? null : 'Passwords do not match',
    );
    if (confirm == null || !mounted) return;
    try {
      await appState.changeVaultPassword(oldPassword, newPassword);
      if (mounted) showInfo(context, 'Vault password changed.');
    } catch (error) {
      if (mounted) {
        showError(context, 'Could not change the vault password: $error');
      }
    }
  }

  Widget _storageSection() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Storage and data'),
          const SizedBox(height: 8),
          Text(
            'The vault, receipts, and activity log are encrypted at rest. '
            'These paths are local to this device and are never uploaded.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 10),
          FutureBuilder<Directory>(
            future: AppStorage.getDataDirectory(),
            builder: (context, dataSnapshot) {
              final dataPath = dataSnapshot.data?.path;
              return FutureBuilder<File>(
                future: AppStorage.vaultFile(),
                builder: (context, vaultSnapshot) {
                  final vaultPath = vaultSnapshot.data?.path;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(
                        'Data folder: ${dataPath ?? 'loading…'}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        'Vault file: ${vaultPath ?? 'loading…'}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: dataPath == null
                                ? null
                                : () {
                                    Clipboard.setData(
                                      ClipboardData(text: dataPath),
                                    );
                                    showInfo(context, 'Data folder copied.');
                                  },
                            icon: const Icon(Icons.copy, size: 16),
                            label: const Text('Copy data path'),
                          ),
                          OutlinedButton.icon(
                            onPressed: vaultPath == null
                                ? null
                                : () {
                                    Clipboard.setData(
                                      ClipboardData(text: vaultPath),
                                    );
                                    showInfo(context, 'Vault path copied.');
                                  },
                            icon: const Icon(Icons.copy, size: 16),
                            label: const Text('Copy vault path'),
                          ),
                          if (!PlatformFiles.isAndroid)
                            OutlinedButton.icon(
                              onPressed: dataPath == null
                                  ? null
                                  : () => Process.run('xdg-open', [dataPath]),
                              icon: const Icon(Icons.folder_open, size: 16),
                              label: const Text('Open data folder'),
                            ),
                          if (!PlatformFiles.isAndroid)
                            OutlinedButton.icon(
                              onPressed: _changeVaultPath,
                              icon: const Icon(Icons.drive_file_move, size: 16),
                              label: const Text('Move vault'),
                            ),
                          if (!PlatformFiles.isAndroid)
                            OutlinedButton.icon(
                              onPressed: _resetVaultPath,
                              icon: const Icon(
                                Icons.settings_backup_restore,
                                size: 16,
                              ),
                              label: const Text('Reset vault path'),
                            ),
                          OutlinedButton.icon(
                            onPressed: _exportBackup,
                            icon: const Icon(Icons.save_alt, size: 16),
                            label: const Text('Export encrypted backup'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _restoreBackup,
                            icon: const Icon(Icons.restore, size: 16),
                            label: const Text('Restore backup'),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              );
            },
          ),
          const SizedBox(height: 8),
          Text(
            'Backups are portable: they depend on the backup password only, '
            'so they can be restored on a new device without this machine\'s '
            'device secret. The vault file itself stays device-bound. '
            'Receipts follow the vault folder; the activity log and device '
            'secret stay in the data folder.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget _spendingSafetySection() {
    final policy = appState.spendingPolicy;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Spending safety'),
          const SizedBox(height: 8),
          Text(
            'These limits apply before signing. A frozen wallet cannot sign at '
            'all. An allowlist restricts recipients. A per-transaction limit '
            'applies to native transfers. These are local safeguards, not '
            'a substitute for hardware or multisig custody.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Freeze signing'),
            subtitle: const Text(
              'Blocks every send until you deliberately unfreeze it.',
            ),
            value: policy.frozen,
            onChanged: (value) => appState.setSpendingFrozen(value),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _maxPerTxController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: tr(
                context,
                'Max native ${appState.rpc.chain.nativeSymbol} per transaction (0 = no limit)',
              ),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _allowlistController,
            minLines: 2,
            maxLines: 5,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: tr(
                context,
                'Allowed recipients (one address per line; empty = any)',
              ),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () async {
                  try {
                    final wei = WalletCore.parseAmount(
                      _maxPerTxController.text.trim().isEmpty
                          ? '0'
                          : _maxPerTxController.text.trim(),
                      18,
                    );
                    final addresses = _allowlistController.text
                        .split(RegExp(r'[\s,]+'))
                        .map((value) => value.trim())
                        .where((value) => value.isNotEmpty)
                        .toList();
                    for (final address in addresses) {
                      if (!WalletCore.isValidAddress(address)) {
                        showError(
                          context,
                          'Invalid allowlist address: $address',
                        );
                        return;
                      }
                    }
                    await appState.setSpendingMaxPerTxWei(wei);
                    await appState.setSpendingAllowlist(addresses);
                    _maxPerTxController.text = WalletCore.formatEther(wei);
                    _allowlistController.text = appState
                        .spendingPolicy
                        .allowlist
                        .join('\n');
                    if (mounted) showInfo(context, 'Spending safety saved.');
                  } catch (error) {
                    if (mounted) showError(context, error);
                  }
                },
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save spending safety'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _securitySection() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('App lock'),
          const SizedBox(height: 8),
          const Text(
            'Optional pattern, PIN or biometrics to reopen the app after it '
            'goes to the background. Once a pattern is set, it can also unlock '
            'the app after a full restart; the settings password remains the '
            'fallback. The vault stays open while the app is running, so you '
            'do not retype its password for every wallet.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 13),
          ),
          const SizedBox(height: 10),
          SwitchListTile.adaptive(
            title: const Text('Enable app lock'),
            value: appState.usePin,
            onChanged: (value) async {
              if (value) {
                await _chooseLockMethod();
              } else {
                await appState.setUsePin(false);
              }
            },
            secondary: appState.usePin
                ? Icon(
                    Icons.lock,
                    color: Theme.of(context).colorScheme.onSurface,
                  )
                : const Icon(Icons.lock_open, color: Color(0xFF6E6E6E)),
          ),
          if (appState.usePin) ...[
            const SizedBox(height: 4),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                appState.usePattern
                    ? Icons.gesture_rounded
                    : Icons.pin_outlined,
              ),
              title: Text(appState.usePattern ? 'Pattern lock' : 'PIN lock'),
              subtitle: Text(
                appState.usePattern
                    ? 'Draw, then confirm. Six or more dots is stronger.'
                    : 'Six or more digits, with rate limiting.',
              ),
              trailing: const Text('Change'),
              onTap: _chooseLockMethod,
            ),
            Text(
              'Background lock is active. If you forget the pattern, close '
              'and reopen the app and use the settings password.',
              style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
            ),
          ],
          const Divider(height: 26),
          SwitchListTile.adaptive(
            title: const Text('Erase after 10 wrong pattern/PINs'),
            subtitle: const Text(
              'The vault, lock and device key are deleted. Only your paper '
              'recovery words can restore the wallet.',
            ),
            value: appState.wipeAfterFailures > 0,
            onChanged: (value) async {
              if (value) {
                final enabled = await _confirmWipeOptIn();
                if (!enabled) return;
              }
              await appState.setWipeAfterFailures(value ? 10 : 0);
              if (mounted) setState(() {});
            },
            secondary: const Icon(Icons.delete_forever_outlined),
          ),
          const Divider(height: 26),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.fact_check_outlined),
            title: const Text('Verify recovery phrase'),
            subtitle: Text(
              appState.mnemonic == null
                  ? 'Not available for this key import.'
                  : 'Re-type three random words from your paper backup. '
                        'Nothing is revealed on screen.',
            ),
            trailing: const Icon(Icons.chevron_right),
            enabled: appState.mnemonic != null,
            onTap: appState.mnemonic == null
                ? null
                : () async {
                    final passed = await runBackupQuiz(
                      context,
                      appState.mnemonic!,
                    );
                    if (!mounted) return;
                    if (passed) {
                      showInfo(context, 'Backup verified.');
                    }
                  },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.article_outlined),
            title: const Text('Logs'),
            subtitle: const Text(
              'A plain-words timeline (Simple) and the full technical record '
              '(Expert). Stored encrypted; never sent anywhere.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const LogsPage())),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.travel_explore_outlined),
            title: const Text('Inspect any address'),
            subtitle: const Text(
              'Read-only public lookup. No key is used and nothing is signed.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const InspectPage()),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _chooseLockMethod() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('App lock method'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              'Pattern can unlock the app after a full restart while the '
              'device key is available. The settings password remains the '
              'fallback.',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, 'pattern'),
            child: const ListTile(
              leading: Icon(Icons.gesture_rounded),
              title: Text('Pattern'),
              subtitle: Text('Draw a 3×3 pattern with at least 4 dots.'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, 'pin'),
            child: const ListTile(
              leading: Icon(Icons.pin_outlined),
              title: Text('PIN'),
              subtitle: Text('Six or more digits.'),
            ),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'pattern') {
      final pattern = await showPatternSetupDialog(context);
      if (pattern == null || !mounted) return;
      try {
        await appState.setPatternLock(pattern);
        if (mounted) showInfo(context, 'Pattern lock set.');
      } catch (error) {
        if (mounted) showError(context, error);
      }
      return;
    }
    final set = await _askSetPin(context);
    if (!set || !mounted) return;
    await appState.setUsePin(true);
  }

  Future<bool> _askSetPin(BuildContext context) async {
    final first = await promptText(
      context,
      title: 'Set app PIN',
      label: 'New PIN (hidden)',
      obscure: true,
      keyboardType: TextInputType.number,
      validator: (value) {
        if (value.length < 6) return 'PIN must be at least 6 digits.';
        if (AppSecurity.isWeakPin(value)) {
          return 'Choose a less predictable PIN.';
        }
        return null;
      },
    );
    if (first == null || first.isEmpty || !context.mounted) return false;
    final confirm = await promptText(
      context,
      title: 'Confirm app PIN',
      label: 'Confirm PIN (hidden)',
      obscure: true,
      keyboardType: TextInputType.number,
      validator: (value) => value == first ? null : 'PINs do not match.',
    );
    if (confirm == null || confirm != first || !context.mounted) return false;
    try {
      await AppSecurity.setPin(first);
      if (context.mounted) showInfo(context, 'App PIN set.');
      return true;
    } catch (error) {
      if (context.mounted) showError(context, error);
      return false;
    }
  }

  Widget _aboutSection() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle('About'),
          const SizedBox(height: 8),
          Text('X Wallet', style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(
            'Version $appVersion',
            style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
          ),
          Text(
            'Local, non-custodial EVM wallet for BNB Smart Chain and Ethereum. '
            'More EVM networks are planned.',
          ),
          const SizedBox(height: 2),
          Text(
            'Build $appVersionFull',
            style: const TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
          ),
          const SizedBox(height: 8),
          const Text(
            'License: AGPL-3.0-or-later (see LICENSE in the app package).',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12.5),
          ),
          const Text(
            'Check the build yourself: verify SHA256SUMS '
            '(sha256sum -c SHA256SUMS). If a signature is published, verify it '
            'against an independently obtained fingerprint before installing.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12.5),
          ),
          const Text(
            'Component inventory: docs/SBOM.json in the app package.',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12.5),
          ),
          const SizedBox(height: 8),
          const Text(
            'Made by jackh0006',
            style: TextStyle(color: Color(0xFFF0B90B)),
          ),
          const SizedBox(height: 2),
          const Text(
            'jackh109867@gmail.com',
            style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _showAdvantages,
                icon: const Icon(Icons.verified_outlined),
                label: const Text('Advantages'),
              ),
              OutlinedButton.icon(
                onPressed: _showRisks,
                icon: const Icon(Icons.shield_outlined),
                label: const Text('Risks & limitations'),
              ),
              OutlinedButton.icon(
                onPressed: () => showDonationsDialog(context),
                icon: const Icon(Icons.volunteer_activism_outlined),
                label: const Text('Project donations'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showRisks() {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Risks & limitations'),
        content: const SizedBox(
          width: 580,
          child: SingleChildScrollView(
            child: Text(
              'No independent professional audit exists.\n\n'
              'Not approved for large holdings. 1.6.0 is for small amounts.\n\n'
              'BTC/LTC/DOGE have local signing and broadcast code, but no live '
              'testnet send/receive evidence yet.\n\n'
              'Litecoin MWEB is not implemented. Dogecoin is P2PKH only. '
              'Taproot is key-path only.\n\n'
              'PSBT, descriptors, xprv/xpub, watch-only, gap-limit recovery and '
              'RBF are not implemented.\n\n'
              'No physical Android, two-device offline, or real screen-reader '
              'test has been performed.\n\n'
              'RPC providers and indexers see queried public addresses and the '
              'source IP unless Tor/proxy is used. Tor does not defeat every '
              'correlation attack.\n\n'
              'The full canonical risk register is RISKS.md in the repository.',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _showAdvantages() {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Why X Wallet'),
        content: const SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Text(
              '• Your keys and recovery phrase stay on your device.\n\n'
              '• The vault is encrypted with Argon2id and '
              'XChaCha20-Poly1305.\n\n'
              '• Transactions are signed locally and reviewed field by '
              'field before signing.\n\n'
              '• Tor, SOCKS5, SOCKS5h, and HTTP CONNECT are built in, with '
              'fail-closed routing.\n\n'
              '• Cold and offline signing is available in the same app.\n\n'
              '• Activity logs and receipts are encrypted at rest.\n\n'
              '• The wallet is free, open source, and has no ads or '
              'recurring fees.\n\n'
              'Risk controls and custody guidance: '
              'github.com/jackh0006/X-Wallet/blob/main/docs/HIGH_VALUE_CUSTODY.md',
              style: TextStyle(fontSize: 12.5, height: 1.45),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  String _transportLabel(RpcNode node) {
    return privacyNodeTransportLabel(
      node,
      appState.globalProxy,
      appState.torEnabled,
    );
  }

  String _transportLabelFromEnum(NodeTransport t) {
    switch (t) {
      case NodeTransport.inherit:
        return 'Inherit (global)';
      case NodeTransport.direct:
        return 'Direct HTTPS';
      case NodeTransport.tor:
        return 'Tor (SOCKS5)';
      case NodeTransport.customProxy:
        return 'Custom SOCKS5 proxy';
      case NodeTransport.httpConnect:
        return 'HTTP CONNECT proxy';
    }
  }

  Future<void> _editNodeTransport(
    int index,
    RpcNode node, {
    NodeTransport? preset,
  }) async {
    final choice =
        preset ??
        await showDialog<NodeTransport>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: Text('Transport for "${node.label}"'),
            children: [
              for (final t in NodeTransport.values)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, t),
                  child: Text(_transportLabelFromEnum(t)),
                ),
            ],
          ),
        );
    if (choice == null || !mounted) return;
    if (choice == NodeTransport.direct &&
        (appState.torEnabled || appState.globalProxy.type != ProxyType.none)) {
      final proceed = await confirmDialog(
        context,
        title: 'Use a direct connection for this node?',
        message:
            'This node will bypass the global Tor or proxy route and may '
            'see your real IP address. Your internet provider may see the node.',
        confirmLabel: 'Use direct',
      );
      if (!proceed || !mounted) return;
    }
    if (choice == NodeTransport.customProxy ||
        choice == NodeTransport.httpConnect) {
      final current = node.proxyHost == null
          ? ''
          : '${choice == NodeTransport.httpConnect ? 'http' : 'socks5h'}://'
                '${node.proxyHost}:${node.proxyPort ?? ''}';
      final url = await promptText(
        context,
        title: _transportLabelFromEnum(choice),
        label: 'Paste proxy URL (optional)',
        hintText: tr(
          context,
          'socks5h://user:pass@host:1080 or https://host:8080',
        ),
        initialValue: current,
        validator: (v) {
          final text = v.trim();
          if (text.isEmpty) return null;
          return GlobalProxyConfig.fromUrl(text) == null
              ? 'Not a supported proxy URL.'
              : null;
        },
      );
      if (url == null || !mounted) return;
      if (url.trim().isNotEmpty) {
        final parsed = GlobalProxyConfig.fromUrl(url);
        if (parsed == null) {
          if (mounted) showError(context, 'Unsupported proxy URL.');
          return;
        }
        final effective = parsed.type == ProxyType.httpConnect
            ? NodeTransport.httpConnect
            : NodeTransport.customProxy;
        await appState.setNodeTransport(
          index,
          effective,
          proxyHost: parsed.host,
          proxyPort: parsed.port,
          proxyUser: parsed.username,
          proxyPass: parsed.password,
        );
        if (mounted) showInfo(context, 'Proxy updated for ${node.label}.');
        return;
      }
      final host = await promptText(
        context,
        title: _transportLabelFromEnum(choice),
        label: 'Proxy host (domain or IP)',
        initialValue: node.proxyHost ?? '',
        validator: (v) => v.trim().isEmpty ? 'Host required' : null,
      );
      if (host == null || !mounted) return;
      final port = await promptText(
        context,
        title: _transportLabelFromEnum(choice),
        label: 'Proxy port',
        initialValue:
            '${node.proxyPort ?? (choice == NodeTransport.httpConnect ? 8080 : 1080)}',
        keyboardType: TextInputType.number,
        validator: (v) {
          final p = int.tryParse(v);
          return (p != null && p > 0 && p < 65536)
              ? null
              : 'Valid port required';
        },
      );
      if (port == null || !mounted) return;
      final user = await promptText(
        context,
        title: '${_transportLabelFromEnum(choice)} (optional)',
        label: 'Username (empty for none)',
        initialValue: node.proxyUser ?? '',
      );
      if (user == null || !mounted) return;
      String? pass;
      if (user.isNotEmpty) {
        pass = await promptText(
          context,
          title: _transportLabelFromEnum(choice),
          label: 'Password',
          obscure: true,
        );
        if (pass == null || !mounted) return;
      }
      await appState.setNodeTransport(
        index,
        choice,
        proxyHost: host.trim(),
        proxyPort: int.parse(port.trim()),
        proxyUser: user.isEmpty ? null : user.trim(),
        proxyPass: pass,
      );
    } else {
      await appState.setNodeTransport(index, choice);
    }
    if (mounted) showInfo(context, 'Transport updated for ${node.label}.');
  }

  Future<void> _editNodeAuth(int index, RpcNode node) async {
    final choice = await showDialog<NodeAuthType>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Authentication for "${node.label}"'),
        children: [
          for (final t in NodeAuthType.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, t),
              child: Text(_authTypeLabel(t)),
            ),
        ],
      ),
    );
    if (choice == null || !mounted) return;

    String? token;
    String? username;
    String? password;

    if (choice == NodeAuthType.bearer) {
      token = await promptText(
        context,
        title: 'Bearer token',
        label: 'Token (will be stored encrypted in vault)',
        obscure: true,
        validator: (v) => v.trim().isEmpty ? 'Token required' : null,
      );
      if (token == null || !mounted) return;
    } else if (choice == NodeAuthType.basic) {
      username = await promptText(
        context,
        title: 'Basic auth',
        label: 'Username',
        initialValue: node.authUsername ?? '',
        validator: (v) => v.trim().isEmpty ? 'Username required' : null,
      );
      if (username == null || !mounted) return;
      password = await promptText(
        context,
        title: 'Basic auth',
        label: 'Password (will be stored encrypted in vault)',
        obscure: true,
        validator: (v) => v.trim().isEmpty ? 'Password required' : null,
      );
      if (password == null || !mounted) return;
    }

    await appState.setNodeAuth(
      index,
      choice,
      authToken: token,
      authUsername: username,
      authPassword: password,
    );
    if (mounted) showInfo(context, 'Authentication updated for ${node.label}.');
  }

  Future<void> _editNodePinning(int index, RpcNode node) async {
    final current = node.pinnedSpkiHashes.join('\n');
    final pins = await promptText(
      context,
      title: 'Certificate pinning (SPKI)',
      label: 'Base64 SHA-256 of SPKI (one per line)',
      initialValue: current,
      maxLines: 5,
      hintText: tr(
        context,
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\nBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB=',
      ),
    );
    if (pins == null || !mounted) return;
    final pinList = pins
        .trim()
        .split('\n')
        .where((s) => s.trim().isNotEmpty)
        .map((s) => s.trim())
        .toList();
    await appState.setNodePinning(index, pinList);
    if (mounted) {
      showInfo(context, 'Certificate pinning updated for ${node.label}.');
    }
  }

  Future<void> _editNodeSelection(int index, RpcNode node) async {
    final useForReads = await _askBool(
      context,
      'Use for reads?',
      'Whether this node should be used for balance queries, token info, etc.',
      initialValue: node.useForReads,
    );
    if (!mounted || useForReads == null) return;
    final useForBroadcast = await _askBool(
      context,
      'Use for broadcast?',
      'Whether this node should be used for sending transactions.',
      initialValue: node.useForBroadcast,
    );
    if (!mounted || useForBroadcast == null) return;

    final selectionMode = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Selection mode'),
        children: [
          for (final entry in const [
            (0, 'Manual'),
            (1, 'Auto-fastest'),
            (2, 'Round-robin / random'),
            (3, 'Quorum'),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, entry.$1),
              child: Text(entry.$2),
            ),
        ],
      ),
    );
    if (selectionMode == null || !context.mounted) return;

    await appState.setNodeSelection(
      index,
      useForReads: useForReads,
      useForBroadcast: useForBroadcast,
      selectionMode: selectionMode,
    );
    if (mounted) {
      showInfo(context, 'Selection settings updated for ${node.label}.');
    }
  }

  String _authTypeLabel(NodeAuthType t) {
    switch (t) {
      case NodeAuthType.none:
        return 'None';
      case NodeAuthType.bearer:
        return 'Bearer token';
      case NodeAuthType.basic:
        return 'Basic auth';
    }
  }

  Future<bool?> _askBool(
    BuildContext context,
    String title,
    String message, {
    bool initialValue = true,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yes'),
          ),
        ],
      ),
    );
  }

  /// §10f Wallet mode selector: hot / cold / online.
  Widget _walletModeSection() {
    return InfoCard(
      child: RadioGroup<int>(
        groupValue: appState.walletModeIndex,
        onChanged: (value) {
          if (value != null) appState.setWalletMode(value);
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionTitle('Wallet mode'),
            const SizedBox(height: 4),
            const Text(
              'Hot wallet holds the seed and can sign. Cold mode blocks new '
              'wallet network requests and stops wallet-managed Tor. Disconnect '
              'the device from networks for an air gap; other apps and in-flight '
              'traffic are outside this control. Restart managed Tor when needed. '
              'Online companion holds no secrets and broadcasts for a cold device.',
              style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            RadioListTile<int>(
              contentPadding: EdgeInsets.zero,
              title: const Text('Normal (hot wallet)'),
              subtitle: const Text('Default — holds seed, signs, broadcasts'),
              value: 0,
              secondary: Icon(
                Icons.wallet,
                color: appState.hotMode ? Colors.amber : Color(0xFF808080),
              ),
            ),
            RadioListTile<int>(
              contentPadding: EdgeInsets.zero,
              title: const Text('Cold (offline signer)'),
              subtitle: const Text(
                'Holds seed, no network — signs requests offline',
              ),
              value: 1,
              secondary: Icon(
                Icons.smartphone,
                color: appState.coldMode ? Colors.amber : Color(0xFF808080),
              ),
            ),
            RadioListTile<int>(
              contentPadding: EdgeInsets.zero,
              title: const Text('Online (watch-only companion)'),
              subtitle: const Text(
                'No secrets — prepares & broadcasts for cold device',
              ),
              value: 2,
              secondary: Icon(
                Icons.wifi_tethering,
                color: appState.onlineMode ? Colors.amber : Color(0xFF808080),
              ),
            ),
            if (appState.coldMode) ...[
              const Divider(height: 24),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.qr_code, color: Colors.amber),
                title: const Text('Export for online device'),
                subtitle: const Text('QR / file with public addresses only'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => coldExportPairing(context),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.edit_document, color: Colors.amber),
                title: const Text('Sign a request offline'),
                subtitle: const Text(
                  'Paste / read the online device\'s request',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => coldSignPendingRequest(context),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.qr_code_2, color: Colors.amber),
                title: const Text('Show last signed response'),
                subtitle: const Text('QR / file to carry back online'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => coldShowLastSignature(context),
              ),
            ],
            if (appState.onlineMode) ...[
              const Divider(height: 24),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.link, color: Colors.amber),
                title: const Text('Import cold pairing'),
                subtitle: const Text('Verify the fingerprint, then watch only'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => coldImportPairing(context),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.qr_code_2, color: Colors.amber),
                title: const Text('Show pending request'),
                subtitle: const Text('Request to carry to the cold signer'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => coldShowPendingRequest(context),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.verified_user, color: Colors.amber),
                title: const Text('Import signed response'),
                subtitle: const Text('Verify strictly, then broadcast'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => coldImportAndBroadcastSignature(context),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Node selection mode (global) — R7.
  Widget _selectionModeSection() {
    return InfoCard(
      child: RadioGroup<NodeSelectionMode>(
        groupValue: appState.selectionMode,
        onChanged: (value) {
          if (value != null) appState.setSelectionMode(value);
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionTitle('Node selection mode'),
            const SizedBox(height: 4),
            const Text(
              'How the wallet picks which RPC node to talk to for reads and '
              'broadcasts. Per-node "use for reads / broadcast" overrides are set '
              'in the node list.',
              style: TextStyle(color: Color(0xFF6E6E6E), fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            RadioListTile<NodeSelectionMode>(
              contentPadding: EdgeInsets.zero,
              title: const Text('Manual'),
              subtitle: const Text('Always use the selected node'),
              value: NodeSelectionMode.manual,
            ),
            RadioListTile<NodeSelectionMode>(
              contentPadding: EdgeInsets.zero,
              title: const Text('Auto-fastest'),
              subtitle: const Text('Always pick the fastest-responding node'),
              value: NodeSelectionMode.autoFastest,
            ),
            RadioListTile<NodeSelectionMode>(
              contentPadding: EdgeInsets.zero,
              title: const Text('Round-robin / random'),
              subtitle: const Text('Rotate through enabled nodes for privacy'),
              value: NodeSelectionMode.roundRobin,
            ),
            RadioListTile<NodeSelectionMode>(
              contentPadding: EdgeInsets.zero,
              title: const Text('Quorum'),
              subtitle: const Text('Query N nodes and cross-check answers'),
              value: NodeSelectionMode.quorum,
            ),
          ],
        ),
      ),
    );
  }
}
