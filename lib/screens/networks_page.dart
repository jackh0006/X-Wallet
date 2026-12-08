import 'package:flutter/material.dart';

import '../app_state.dart';
import '../chain_policy.dart';
import '../networks.dart';
import 'common.dart';
import 'utxo_page.dart';
import 'xrp_page.dart';

/// The single network picker. EVM networks switch the active EVM workspace;
/// UTXO and XRP networks open their own send/receive pages. Networks that are
/// not implemented are listed only under a clearly marked "not available"
/// section and have no action.
class NetworksPage extends StatelessWidget {
  const NetworksPage({super.key});

  Future<void> _open(BuildContext context, WalletNetwork network) async {
    if (network.isEvm) {
      final chain = network.evmChain!;
      if (!ChainPolicy.isAllowedNetwork(chain.key)) {
        showError(
          context,
          'This build is restricted to test networks. ${chain.name} is not '
          'allowed.',
        );
        return;
      }
      await appState.setNetwork(chain.key);
      if (context.mounted) Navigator.pop(context);
      return;
    }
    if (network.isUtxo) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => UtxoPage(initialNetwork: network.utxo),
        ),
      );
      return;
    }
    if (network.isXrp) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => XrpPage(initialNetwork: network.xrp!.network),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final networks = WalletNetworks.all;
    return Scaffold(
      appBar: AppBar(title: const Text('Networks')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          children: [
            InfoCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Choose a network',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Each network keeps its own keys, addresses, fee model and '
                    'transaction format. EVM networks share the EVM engine; '
                    'Bitcoin-family and XRP use their own signing paths.',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _section(
              context,
              'EVM networks',
              networks.where((n) => n.isEvm).toList(),
            ),
            const SizedBox(height: 14),
            _section(
              context,
              'Bitcoin family',
              networks.where((n) => n.isUtxo).toList(),
            ),
            const SizedBox(height: 14),
            _section(
              context,
              'XRP Ledger',
              networks.where((n) => n.isXrp).toList(),
            ),
            const SizedBox(height: 14),
            InfoCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Not available in this build',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'These networks are not implemented. They have no keys, '
                    'send path, history or swap yet, so they are shown here '
                    'without an action rather than as fake buttons.',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final item in WalletNetworks.planned)
                    ListTile(
                      enabled: false,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.hourglass_empty, size: 20),
                      title: Text(item.$1),
                      subtitle: Text('${item.$2} · planned'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(
    BuildContext context,
    String title,
    List<WalletNetwork> networks,
  ) => InfoCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        for (final network in networks)
          _NetworkTile(
            network: network,
            current:
                network.isEvm && appState.rpc.network == network.evmChain!.key,
            onTap:
                network.isEvm &&
                    !ChainPolicy.isAllowedNetwork(network.evmChain!.key)
                ? null
                : () => _open(context, network),
          ),
      ],
    ),
  );
}

class _NetworkTile extends StatelessWidget {
  const _NetworkTile({
    required this.network,
    required this.current,
    required this.onTap,
  });

  final WalletNetwork network;
  final bool current;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: onTap,
      leading: ClipOval(
        child: Image.asset(
          network.logoAsset,
          width: 32,
          height: 32,
          errorBuilder: (_, _, _) =>
              Icon(Icons.public, size: 28, color: scheme.primary),
        ),
      ),
      title: Row(
        children: [
          Flexible(child: Text(network.name)),
          if (current) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'CURRENT',
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  color: scheme.primary,
                ),
              ),
            ),
          ],
        ],
      ),
      subtitle: Text(
        '${network.symbol} · ${network.familyLabel}'
        '${network.isTestnet ? ' · TESTNET' : ' · MAINNET'}',
        style: const TextStyle(fontSize: 11.5),
      ),
      trailing: const Icon(Icons.chevron_right, size: 20),
    );
  }
}
