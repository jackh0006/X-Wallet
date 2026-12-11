import 'package:flutter/material.dart';

import '../app_state.dart';
import 'native_swap_page.dart';
import 'swap_page.dart';

/// The one Swap tab. EVM networks use the reviewed EVM swap page; native
/// networks route to their verified venue through the shared wrapper. The tab
/// and its position never change per chain.
class UnifiedSwapPage extends StatelessWidget {
  const UnifiedSwapPage({super.key});

  @override
  Widget build(BuildContext context) {
    final active = appState.activeNetwork;
    return active.isEvm ? const SwapPage() : NativeSwapPage(network: active);
  }
}
