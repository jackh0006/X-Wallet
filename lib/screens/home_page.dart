import 'dart:async';

import '../localized_text.dart';

import '../app_state.dart';
import '../models.dart';
import '../rpc_service.dart';
import '../price_service.dart';
import '../rpc_story.dart';
import '../token_logos.dart';
import '../token_registry.dart';
import '../widgets/network_badge.dart';
import 'common.dart';
import 'secret_dialog.dart';
import 'native_home_card.dart';
import 'pattern_dialogs.dart';
import 'vault_actions.dart';
import 'swap_page.dart';
import 'wallet_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with AutomaticKeepAliveClientMixin {
  Map<String, BigInt>? _balances;
  int? _nonce;
  int? _block;
  RpcProbeResult? _manualProbe;
  String? _error;
  bool _loading = false;
  String? _dataKey;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    appState.addListener(_onStateChanged);
    PriceService.instance.addListener(_onPricesChanged);
    _dataKey = _currentDataKey();
    _refresh();
  }

  void _onPricesChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _stateDebounce?.cancel();
    appState.removeListener(_onStateChanged);
    PriceService.instance.removeListener(_onPricesChanged);
    super.dispose();
  }

  Timer? _stateDebounce;
  bool _refreshing = false;

  String _currentDataKey() =>
      '${appState.unlocked}|${appState.address}|${appState.activeNetwork.key}|'
      '${appState.rpc.network}|${appState.nativeEndpointRevision}|'
      '${appState.walletModeIndex}|'
      '${appState.rpc.configuredRpc}|${appState.dataRevision}';

  void _onStateChanged() {
    if (!mounted) return;
    // The connection story notifies this object for every RPC line. Rebuild
    // the visible page, but only fetch again when wallet data actually
    // changed. This stops a story notification from starting a network loop.
    setState(() {});
    final key = _currentDataKey();
    if (key == _dataKey) return;
    _dataKey = key;
    _stateDebounce?.cancel();
    _stateDebounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) _refresh();
    });
  }

  Future<void> _refresh() async {
    if (!appState.activeNetwork.isEvm) return;
    if (!appState.unlocked || appState.address == null) {
      setState(() {
        _balances = null;
        _nonce = null;
        _block = null;
        _error = null;
        _loading = false;
      });
      return;
    }
    // Cold signer mode is intentionally offline. Do not attempt balances or
    // prices, and do not surface a raw "cold mode blocks request" exception on
    // Home; the cold-mode card explains the state and offers a safe switch.
    if (appState.coldMode) {
      setState(() {
        _balances = null;
        _nonce = null;
        _block = null;
        _error = null;
        _loading = false;
      });
      return;
    }
    // Round-5 freeze fix: never re-enter, and never narrate from inside the
    // refresh — narration notifies this very listener, which used to
    // re-trigger the refresh in an unbounded synchronous cycle
    // (81k+ stack frames in production).
    if (_refreshing) return;
    _refreshing = true;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (appState.showUsd && !appState.coldMode) {
        unawaited(PriceService.instance.refresh());
      }
      final balances = await loadBalances(appState.address!);
      final rpc = appState.rpc;
      await rpc.ensureConnected();
      final nonce = await rpc.getNonce(appState.address!);
      final block = await rpc.getBlockNumber();
      if (!mounted) return;
      setState(() {
        _balances = balances;
        _nonce = nonce;
        _block = block;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    } finally {
      _refreshing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final rpc = appState.rpc;
    final active = appState.activeNetwork;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Image.asset(
                'assets/icon/x-wallet-1024.png',
                width: 26,
                height: 26,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'X Wallet',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    active.isEvm
                        ? '${rpc.chain.name} · '
                              '${rpc.chain.isTestnet ? 'TESTNET' : 'MAINNET'}'
                        : '${active.name} · '
                              '${active.isTestnet ? 'TESTNET' : 'MAINNET'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (active.isEvm)
            IconButton(
              tooltip: tr(context, 'Refresh'),
              onPressed: _refresh,
              icon: const Icon(Icons.refresh),
            ),
          PopupMenuButton<String>(
            tooltip: 'Vault and wallets',
            icon: const Icon(Icons.more_vert),
            onSelected: (value) {
              switch (value) {
                case 'create':
                  showCreateVaultFlow(context);
                case 'open':
                  showUnlockVaultDialog(context, jumpToWalletTab: true);
                case 'switch':
                  showSwitchVaultFlow(context);
                case 'add':
                  showCreateWalletDialog(context);
                case 'manage':
                  appState.focusTab(1);
                case 'secret':
                  showPrivateKeyDialog(context, appState);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                enabled: false,
                child: Text(
                  appState.hasVault
                      ? 'Vault: ${appState.activeVaultLabel}'
                      : 'No vault yet',
                ),
              ),
              if (!appState.hasVault)
                const PopupMenuItem(
                  value: 'create',
                  child: Text('Create vault'),
                ),
              if (appState.hasVault && !appState.unlocked)
                const PopupMenuItem(value: 'open', child: Text('Open vault')),
              if (appState.hasVault)
                const PopupMenuItem(
                  value: 'switch',
                  child: Text('Switch vault'),
                ),
              if (appState.unlocked)
                const PopupMenuItem(value: 'add', child: Text('Add wallet')),
              const PopupMenuItem(
                value: 'manage',
                child: Text('Manage wallets'),
              ),
              if (appState.unlocked && !appState.watchOnly)
                const PopupMenuItem(
                  value: 'secret',
                  child: Text('Show private key'),
                ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          children: [
            if (appState.coldMode) ...[
              _coldModeCard(),
              const SizedBox(height: 14),
            ],
            if (active.isEvm) ...[
              if (!appState.unlocked)
                _welcomeCard()
              else
                AnimatedBuilder(
                  animation: PriceService.instance,
                  builder: (context, _) => _heroCard(),
                ),
              if (!appState.hasVault) ...[
                const SizedBox(height: 14),
                _setupVaultCard(),
              ],
              if (appState.unlocked) ...[
                const SizedBox(height: 14),
                AnimatedBuilder(
                  animation: PriceService.instance,
                  builder: (context, _) => _assetsCard(),
                ),
                if (appState.hasVault && !appState.usePin) ...[
                  const SizedBox(height: 14),
                  _patternCard(),
                ],
              ],
              const SizedBox(height: 14),
              _storyCard(rpc),
              const SizedBox(height: 14),
              _nodeCard(rpc),
              const SizedBox(height: 14),
              _noticeCard(),
            ] else ...[
              if (!appState.unlocked)
                _welcomeCard()
              else
                NativeHomeCard(
                  key: ValueKey(
                    'home-${active.key}-${appState.nativeEndpointRevision}',
                  ),
                  network: active,
                ),
              if (appState.unlocked) ...[
                const SizedBox(height: 14),
                NativeHomeNodeLog(network: active),
              ],
              const SizedBox(height: 14),
              _noticeCard(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _storyCard(RpcService rpc) {
    final lines = rpc.story;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_stories, color: Color(0xFFF0B90B)),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Network activity',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
              IconButton(
                tooltip: tr(context, 'Clear activity'),
                onPressed: rpc.clearStory,
                icon: const Icon(Icons.clear_all, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (lines.isEmpty)
            Text(
              'No network requests yet. Requests and their results appear here. '
              'Your keys never leave this device.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 13,
              ),
            )
          else
            Container(
              height: 240,
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: ListView.builder(
                itemCount: lines.length,
                itemBuilder: (context, index) => _storyTile(lines[index]),
              ),
            ),
        ],
      ),
    );
  }

  Widget _storyTile(RpcStoryLine line) {
    final color = switch (line.kind) {
      RpcStoryKind.ok => const Color(0xFF6FCF97),
      RpcStoryKind.fail => Colors.redAccent,
      RpcStoryKind.wait => const Color(0xFFF0B90B),
      RpcStoryKind.info => Theme.of(context).colorScheme.onSurfaceVariant,
    };
    final icon = switch (line.kind) {
      RpcStoryKind.ok => Icons.check_circle_outline,
      RpcStoryKind.fail => Icons.error_outline,
      RpcStoryKind.wait => Icons.hourglass_disabled,
      RpcStoryKind.info => Icons.subdirectory_arrow_right,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: line.clock,
                    style: TextStyle(
                      color: Color(0xFF808080),
                      fontSize: 11,
                      height: 1.35,
                    ),
                  ),
                  TextSpan(
                    text: line.detail == null
                        ? line.text
                        : '${line.text} · ${line.detail}',
                    style: TextStyle(color: color, fontSize: 13, height: 1.35),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _nodeCard(RpcService rpc) {
    final probe = _manualProbe ?? rpc.lastProbe;
    final ms = probe?.latencyMs;
    final connected = rpc.isConnected;
    final rightChain = probe?.chainId == rpc.chainId;
    final face = !connected
        ? Icons.bedtime_outlined
        : (ms == null
              ? Icons.help_outline
              : (ms < 250
                    ? Icons.sentiment_very_satisfied
                    : (ms < 900
                          ? Icons.sentiment_neutral
                          : Icons.sentiment_dissatisfied)));
    final faceColor = !connected
        ? Color(0xFF808080)
        : (ms == null
              ? Theme.of(context).colorScheme.onSurfaceVariant
              : (ms < 250
                    ? const Color(0xFF69C77A)
                    : (ms < 900
                          ? const Color(0xFFF0B90B)
                          : const Color(0xFFFF8A65))));
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(face, color: faceColor, size: 30),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${rpc.chain.name} · chain ${rpc.chainId}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      connected
                          ? 'Node: ${_host(rpc.activeRpc)}'
                                '${rpc.strictModeOn ? ' · strict, no fallback' : ' · fallbacks allowed'}'
                          : 'Node not connected. Tap Refresh or open Settings → Network.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (rightChain)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF69C77A).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: const Text(
                    'right chain',
                    style: TextStyle(color: Color(0xFF69C77A), fontSize: 11),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              SizedBox(
                width: 52,
                height: 52,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CircularProgressIndicator(
                      value: ms == null
                          ? 0
                          : (ms / 1200).clamp(0.02, 1.0).toDouble(),
                      strokeWidth: 4,
                      color: faceColor,
                      backgroundColor: Color(0x33808080),
                    ),
                    Text(
                      ms == null ? '—' : '$ms',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Latency',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  Text(
                    ms == null
                        ? 'not measured yet'
                        : '$ms ms · ${_speedWord(ms)}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text(
                    'Latest block',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  Text(
                    _block?.toString() ?? '—',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              IconButton(
                tooltip: tr(context, 'Check this node now'),
                onPressed: connected ? _probeActive : null,
                icon: const Icon(Icons.speed, size: 19),
              ),
            ],
          ),
          const SizedBox(height: 4),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => _showNodeDetails(rpc),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  const Icon(
                    Icons.shield_outlined,
                    size: 18,
                    color: Color(0xFFF0B90B),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Privacy route: ${rpc.routeDescription}',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.info_outline,
                    size: 16,
                    color: Color(0xFF808080),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _speedWord(int ms) {
    if (ms < 250) return 'fast';
    if (ms < 900) return 'slow';
    return 'trouble';
  }

  Future<void> _probeActive() async {
    final rpc = appState.rpc;
    if (rpc.activeRpc.isEmpty) return;
    final probe = await rpc.probeNode(rpc.activeRpc);
    if (!mounted) return;
    setState(() => _manualProbe = probe);
    if (!mounted) return;
    showInfo(
      context,
      probe.ok
          ? 'Node answered in ${probe.latencyMs} ms on chain ${probe.chainId}.'
          : 'Node check failed: ${probe.reason ?? 'no answer'}',
    );
  }

  /// Asks one independent node the same chain-id question. This is a
  /// point-in-time comparison, not a quorum: it can catch a node that is on
  /// the wrong chain or badly behind, and it never signs or broadcasts.
  Future<void> _compareNode(RpcService rpc) async {
    final others = rpc.independentNodes.where((node) => node.enabled).toList();
    if (others.isEmpty) {
      showInfo(
        context,
        'No second enabled node is available. Add one under Settings → '
        'Network to compare answers.',
      );
      return;
    }
    final other = others.first;
    showInfo(context, 'Asking ${_host(other.url)} the same question…');
    final probe = await rpc.probeNode(other.url);
    if (!mounted) return;
    if (!probe.ok) {
      showInfo(
        context,
        '${_host(other.url)} did not give a usable answer: '
        '${probe.reason ?? 'no answer'}. The active node is unchanged.',
      );
      return;
    }
    final sameChain = probe.chainId == rpc.chainId;
    final mine = _block;
    final theirs = probe.blockNumber;
    final delta = (mine != null && theirs != null)
        ? (mine - theirs).abs()
        : null;
    showInfo(
      context,
      sameChain
          ? 'Same chain (${probe.chainId})'
                '${delta == null ? '.' : '; block difference $delta.'} '
                'The active node was not changed.'
          : 'Different chain: ${_host(other.url)} answered ${probe.chainId}, '
                'the wallet expects ${rpc.chainId}. Do not trust that node.',
    );
  }

  Future<void> _showNodeDetails(RpcService rpc) async {
    final probe = _manualProbe ?? rpc.lastProbe;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Node & privacy details'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Network: ${rpc.chain.name} · chain id ${rpc.chainId}\n'
                  'Endpoint: ${rpc.activeRpc.isEmpty ? 'none chosen' : rpc.activeRpc}\n'
                  'Route: ${rpc.routeDescription}\n'
                  'Strict mode: ${rpc.strictModeOn ? 'only this node may answer' : 'fallback nodes allowed'}\n'
                  'Last probe: ${probe == null ? 'not measured this session' : '${probe.ok ? 'answered' : 'failed'} · ${probe.latencyMs ?? '—'} ms · chain ${probe.chainId ?? '—'}'}'
                  '${probe?.reason == null ? '' : '\nReason: ${probe!.reason}'}\n'
                  'Latest block: ${_block ?? '—'}\n'
                  'Account nonce: ${_nonce ?? '—'}\n'
                  'Requests this session: ${rpc.requestCount}\n'
                  'Latency samples: ${rpc.latencyHistory.length} of 50\n\n'
                  'What the badges mean: "right chain" means this node answered with '
                  'the expected chain id. It is not a quorum and not proof of honesty. '
                  'The answer time is one measurement, not a speed guarantee.\n\n'
                  'The node sees the connection it terminates and the public RPC '
                  'payload. It never sees your seed, private key, password or the '
                  'other accounts on this device.',
                  style: const TextStyle(fontSize: 12.5, height: 1.45),
                ),
                if (rpc.latencyHistory.length >= 2) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Answer-time history (oldest → newest)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 46,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _SparklinePainter(rpc.latencyHistory),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              _compareNode(rpc);
            },
            child: const Text('Compare another'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              appState.focusTab(5);
            },
            child: const Text('Switch node'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _setupVaultCard() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardTitle(
            'Set up your vault',
            subtitle: 'Create one password to protect every wallet.',
          ),
          const SizedBox(height: 8),
          const Text(
            'You only need to do this once. The password encrypts the wallet '
            'file on this device. It cannot be recovered if lost.',
            style: TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: () => showCreateVaultFlow(context),
            icon: const Icon(Icons.lock_outline),
            label: const Text('Create vault password'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _forgotVaultPassword(BuildContext context) async {
    final confirmed = await promptText(
      context,
      title: 'Vault password cannot be recovered',
      label: 'Type ERASE to reset this device',
      validator: (value) =>
          value.trim() == 'ERASE' ? null : 'Type ERASE exactly.',
    );
    if (confirmed == null || !context.mounted) return;
    final leftovers = await appState.eraseAll();
    if (!context.mounted) return;
    if (leftovers.isEmpty) {
      showInfo(
        context,
        'The old vault was erased. Create a new vault to continue.',
      );
    } else {
      showError(context, 'Could not erase: ${leftovers.join(', ')}');
    }
  }

  Widget _welcomeCard() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CardTitle('Welcome to X Wallet'),
          const SizedBox(height: 8),
          const Text(
            'Create or import a wallet to see balances, send funds and keep '
            'every address on this device.',
          ),
          const SizedBox(height: 8),
          Text(
            'Your recovery phrase never leaves this device. No account, no '
            'cloud, no analytics.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12.5,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: appState.hasVault
                  ? () => showUnlockVaultDialog(context, jumpToWalletTab: true)
                  : () => appState.focusTab(1),
              icon: Icon(appState.hasVault ? Icons.lock_open : Icons.add),
              label: Text(
                appState.hasVault ? 'Open saved wallet' : 'Create a wallet',
              ),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          if (appState.hasVault)
            TextButton(
              onPressed: () => _forgotVaultPassword(context),
              child: const Text('Forgot vault password?'),
            ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => appState.focusTab(1),
              icon: const Icon(Icons.account_balance_wallet_outlined, size: 18),
              label: const Text('Manage wallets'),
            ),
          ),
        ],
      ),
    );
  }

  double? _totalUsd() {
    final balances = _balances;
    if (balances == null) return null;
    var total = 0.0;
    var any = false;

    void add(String symbol, BigInt? raw, int decimals, String priceSymbol) {
      if (raw == null || raw < BigInt.zero) return;
      final value = PriceService.instance.usdValue(
        raw,
        decimals,
        PriceService.instance.price(priceSymbol),
      );
      if (value != null) {
        total += value;
        any = true;
      }
    }

    add(
      appState.rpc.chain.nativeSymbol,
      balances[appState.rpc.chain.nativeSymbol],
      18,
      appState.rpc.chain.nativeSymbol,
    );
    for (final token in appState.tokensForNetwork.where(
      (token) => !token.native && !appState.isTokenHidden(token),
    )) {
      add(
        token.symbol,
        balances[token.symbol],
        token.decimals,
        TokenRegistry.of(token).symbol,
      );
    }
    return any ? total : null;
  }

  Widget _heroCard() {
    final address = appState.address!;
    final scheme = Theme.of(context).colorScheme;
    final total = _totalUsd();
    final native = _balances?[appState.rpc.chain.nativeSymbol];
    final compact = MediaQuery.sizeOf(context).width < 430;
    return Container(
      padding: EdgeInsets.all(compact ? 16 : 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(compact ? 22 : 26),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1E1B12), Color(0xFF0A0A0A)],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFF0B90B).withValues(alpha: 0.18),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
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
              IconButton(
                tooltip: tr(context, 'Copy address'),
                onPressed: () => copyText(context, address, 'Address'),
                icon: const Icon(
                  Icons.copy_rounded,
                  size: 18,
                  color: Colors.white70,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Total balance',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.72),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _loading
                  ? 'Loading…'
                  : appState.coldMode
                  ? 'Offline'
                  : (total == null ? '—' : usdLabel(total)),
              style: TextStyle(
                color: Colors.white,
                fontSize: compact ? 32 : 40,
                height: 1.05,
                fontWeight: FontWeight.w800,
                letterSpacing: -1,
              ),
            ),
          ),
          if (native != null && native >= BigInt.zero) ...[
            const SizedBox(height: 4),
            Text(
              '${formatToken(native, 18)} ${appState.rpc.chain.nativeSymbol}',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.78),
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 2),
            NativeUsdText(
              raw: native,
              decimals: 18,
              symbol: appState.rpc.chain.nativeSymbol,
              testnet: appState.rpc.chain.isTestnet,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.7),
                fontSize: 12.5,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.account_balance_wallet_outlined,
                  size: 16,
                  color: Colors.white70,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        shortAddress(address),
                        style: const TextStyle(
                          color: Colors.white,
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        appState.hasVault
                            ? '${appState.activeVaultLabel} · wallet open'
                            : 'Session wallet · no vault',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          QuickActionGrid(
            onDark: true,
            actions: [
              QuickAction(
                label: 'Send',
                icon: Icons.arrow_upward_rounded,
                primary: true,
                onPressed: () => appState.focusTab(2),
              ),
              QuickAction(
                label: 'Receive',
                icon: Icons.qr_code_2_rounded,
                onPressed: () => showQrDialog(context, address),
              ),
              QuickAction(
                label: 'Swap',
                icon: Icons.swap_horiz_rounded,
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const SwapPage())),
              ),
              QuickAction(
                label: 'Wallets',
                icon: Icons.account_balance_wallet_outlined,
                onPressed: () => appState.focusTab(1),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(
                color: scheme.onPrimary.withValues(alpha: 0.9),
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _assetsCard() {
    final scheme = Theme.of(context).colorScheme;
    if (appState.coldMode) {
      return InfoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const CardTitle('Assets'),
            const SizedBox(height: 8),
            Text(
              'Balances and USD values are offline in cold mode. Switch to the '
              'hot wallet when you need online data.',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
            ),
          ],
        ),
      );
    }
    final tokens = [
      TokenInfo(
        symbol: appState.rpc.chain.nativeSymbol,
        name: appState.rpc.chain.nativeName,
        address: '',
        decimals: 18,
        network: appState.rpc.network,
        native: true,
      ),
      ...appState.tokensForNetwork.where(
        (token) => !token.native && !appState.isTokenHidden(token),
      ),
    ];
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardTitle(
            'Assets',
            trailing: Text(
              'USD · ${PriceService.instance.sourceLabel}',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 6),
          if (PriceService.instance.lastError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(Icons.info_outline, size: 15, color: scheme.error),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Prices unavailable: ${PriceService.instance.lastError}',
                      style: TextStyle(fontSize: 11, color: scheme.error),
                    ),
                  ),
                  TextButton(
                    onPressed: () => PriceService.instance.refresh(force: true),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          if (_loading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 22),
              child: Text(
                'Fetching balances…',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            )
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(_error!, style: TextStyle(color: scheme.error)),
            )
          else if (_balances == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('Fetching balances…'),
            )
          else
            for (final token in tokens) _assetTile(token),
          const Divider(height: 26),
          Text(
            _loading
                ? 'Updating balances…'
                : 'Balances update from the active node.',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _coldModeCard() {
    final scheme = Theme.of(context).colorScheme;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.ac_unit_rounded, color: scheme.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Cold signer mode is on',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Balances, USD prices and swaps are intentionally offline in cold '
            'mode. To use them, switch to the hot wallet. The current signing '
            'keys are cleared first, so you will unlock again.',
            style: TextStyle(fontSize: 12.5, color: Color(0xFF6E6E6E)),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _goOnline,
            icon: const Icon(Icons.wifi),
            label: const Text('Switch to hot wallet'),
          ),
        ],
      ),
    );
  }

  Future<void> _goOnline() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Switch to hot wallet?'),
        content: const Text(
          'Cold mode deliberately blocks the internet. Switching clears the '
          'current signing keys from memory; unlock a wallet again to use '
          'balances, USD prices, sends and swaps.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Stay offline'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Switch to hot wallet'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await appState.setWalletMode(0);
    if (mounted) {
      showInfo(context, 'Hot wallet mode is on. Unlock a wallet to go online.');
    }
  }

  Widget _patternCard() {
    return InfoCard(
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary
                  .withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.gesture_rounded,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Lock with a pattern',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                SizedBox(height: 2),
                Text(
                  'Draw a pattern to reopen the app. The vault stays open while '
                  'you use the wallet.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF6E6E6E)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(onPressed: _setPattern, child: const Text('Set')),
        ],
      ),
    );
  }

  Future<void> _setPattern() async {
    final pattern = await showPatternSetupDialog(context);
    if (pattern == null || !mounted) return;
    try {
      await appState.setPatternLock(pattern);
      if (mounted) showInfo(context, 'Pattern lock set.');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Widget _assetTile(TokenInfo token) {
    final scheme = Theme.of(context).colorScheme;
    final raw = _balances![token.symbol];
    final unavailable = raw == null || raw < BigInt.zero;
    final price = PriceService.instance.price(TokenRegistry.of(token).symbol);
    final usd = unavailable
        ? null
        : PriceService.instance.usdValue(raw, token.decimals, price);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          TokenLogo(token: token, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  TokenRegistry.of(token).symbol,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  TokenRegistry.of(token).name,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                unavailable
                    ? 'unavailable'
                    : '${formatToken(raw, token.decimals)} ${TokenRegistry.of(token).symbol}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                usd != null
                    ? usdLabel(usd)
                    : (unavailable
                          ? '—'
                          : (price == null ? 'No market price' : '—')),
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _noticeCard() {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.verified_user_outlined,
                size: 20,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              const Text(
                'Built for safety',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Your recovery words and keys stay on this device. The vault is '
            'encrypted, signing is local, and every transfer needs your '
            'approval.',
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Non-custodial · no account · no cloud · no analytics',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Made by jackh0006 · jackh109867@gmail.com',
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  String _host(String url) {
    try {
      final uri = Uri.parse(url);
      return uri.host;
    } catch (_) {
      return 'custom RPC';
    }
  }
}

/// Tiny latency sparkline for the node detail card. No axes, no labels — the
/// numbers live next to it; the shape shows trend only.
class _SparklinePainter extends CustomPainter {
  _SparklinePainter(List<int> values) : values = List<int>.of(values);

  final List<int> values;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2 || size.width <= 0 || size.height <= 0) return;
    var low = values.first;
    var high = values.first;
    for (final value in values) {
      if (value < low) low = value;
      if (value > high) high = value;
    }
    final span = (high - low).clamp(1, 1 << 30);
    final dx = size.width / (values.length - 1);
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = dx * i;
      final y =
          size.height - ((values[i] - low) / span) * (size.height - 6) - 3;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final line = Paint()
      ..color = const Color(0xFFF0B90B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    canvas.drawPath(path, line);
    final lastX = dx * (values.length - 1);
    final lastY =
        size.height - ((values.last - low) / span) * (size.height - 6) - 3;
    canvas.drawCircle(
      Offset(lastX, lastY),
      2.6,
      Paint()..color = const Color(0xFFF0B90B),
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) =>
      oldDelegate.values.length != values.length ||
      (values.isNotEmpty && oldDelegate.values.last != values.last);
}
