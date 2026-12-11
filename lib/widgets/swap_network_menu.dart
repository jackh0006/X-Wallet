import 'package:flutter/material.dart';

import '../app_state.dart';
import '../networks.dart';
import '../screens/common.dart';

/// Three-dot network chooser shown on the Swap page for every chain.
class SwapNetworkMenu extends StatelessWidget {
  const SwapNetworkMenu({super.key});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<WalletNetwork>(
      tooltip: 'Choose network',
      icon: const Icon(Icons.more_vert),
      onSelected: (network) async {
        if (!appState.isWalletNetworkAllowed(network)) {
          showError(context, 'This network is disabled in this build.');
          return;
        }
        try {
          await appState.selectWalletNetwork(network);
        } catch (error) {
          if (context.mounted) showError(context, error);
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem<WalletNetwork>(
          enabled: false,
          child: Text('Choose network'),
        ),
        for (final network in WalletNetworks.visible.where((n) => n.isEvm))
          PopupMenuItem<WalletNetwork>(
            value: network,
            child: Row(
              children: [
                ClipOval(
                  child: Image.asset(
                    network.logoAsset,
                    width: 22,
                    height: 22,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.public, size: 20),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${network.name}'
                    '${network.isTestnet ? ' · TESTNET' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
