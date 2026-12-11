import 'package:flutter/material.dart';

import '../networks.dart';
import '../widgets/swap_network_menu.dart';
import 'common.dart';
import 'solana_page.dart';
import 'ton_page.dart';
import 'tron_page.dart';
import 'xrp_page.dart';

/// Routes each native network to its own signing and quote implementation.
class NativeSwapPage extends StatelessWidget {
  const NativeSwapPage({super.key, required this.network});
  final WalletNetwork network;

  @override
  Widget build(BuildContext context) {
    final active = network;
    final Widget content;
    if (active.isSolana) {
      content = SolanaPage(
        initialNetwork: active.solana!.network,
        embedded: true,
        section: SolanaSection.swap,
      );
    } else if (active.isTron) {
      content = TronPage(
        initialNetwork: active.tron!.network,
        embedded: true,
        section: TronSection.swap,
      );
    } else if (active.isTon) {
      content = TonPage(
        initialNetwork: active.ton!.network,
        embedded: true,
        section: TonSection.swap,
      );
    } else if (active.isXrp) {
      content = XrpPage(
        initialNetwork: active.xrp!.network,
        embedded: true,
        section: XrpSection.swap,
      );
    } else {
      content = const Padding(
        padding: EdgeInsets.all(18),
        child: InfoCard(
          child: Text('Swaps are not available for this network yet.'),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text('Swap · ${active.shortName}'),
        actions: const [SwapNetworkMenu()],
      ),
      body: content,
    );
  }
}
