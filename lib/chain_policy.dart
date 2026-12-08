import 'package:flutter/foundation.dart';

import 'chains.dart';

/// Enforced chain allowlist for the running build.
///
/// The release candidate is testnet-only. That policy is compiled into the
/// binary with `--dart-define=XWALLET_TESTNET_ONLY=true`, so restoring a
/// configuration file, a preference backup or an old vault cannot bring a
/// mainnet chain back: this class refuses the chain before selection, request
/// creation, signing or broadcast and coerces a stale saved network to its
/// testnet sibling on read.
///
/// A mainnet-capable build must be a deliberate, separately reviewed build
/// that omits the define and carries its own evidence. It must never be the
/// default.
class ChainPolicy {
  ChainPolicy._();

  /// Compile-time switch. The default is a full-chain development build so
  /// tests and local tooling keep working; every release script passes the
  /// define.
  static const bool testnetOnlyBuild = bool.fromEnvironment(
    'XWALLET_TESTNET_ONLY',
    defaultValue: false,
  );

  static bool _debugTestnetOnly = false;

  /// True when only testnet chains may be selected, signed for or broadcast.
  static bool get testnetOnly => testnetOnlyBuild || _debugTestnetOnly;

  /// The testnet chain that stands in for [network] when a saved value is not
  /// allowed. Returns null when [network] is already allowed.
  static String? testnetSibling(String network) => switch (network) {
    'mainnet' => 'testnet',
    'ethereum' => 'sepolia',
    'testnet' => 'testnet',
    'sepolia' => 'sepolia',
    _ => null,
  };

  /// Coerces a stored network key to one this build may use. Unknown keys and
  /// mainnet keys fall back to the BNB testnet so a restored configuration
  /// cannot revive a disallowed chain.
  static String sanitizeNetwork(String network) {
    if (!testnetOnly) return network;
    final sibling = testnetSibling(network);
    if (sibling != null && (Chains.tryByKey(sibling)?.isTestnet ?? false)) {
      return sibling;
    }
    return 'testnet';
  }

  /// Whether this build may use [chainId] at all.
  ///
  /// In a testnet-only build the chain must be one of the known testnets.
  /// Unknown chain IDs are refused. In a development or explicitly
  /// mainnet-capable build there is no allowlist.
  static bool isAllowedChainId(int chainId) {
    if (!testnetOnly) return true;
    final chain = Chains.byChainId(chainId);
    return chain != null && chain.isTestnet;
  }

  static bool isAllowedNetwork(String network) {
    final chain = Chains.tryByKey(network);
    if (chain == null) return false;
    return isAllowedChainId(chain.chainId);
  }

  /// Native families have no chain id, so apply the same allowlist rule to
  /// their MAINNET/TESTNET flag. A testnet-only build may use only test
  /// networks of every family.
  static bool isAllowedNative({required bool isTestnet}) =>
      !testnetOnly || isTestnet;

  /// Human-readable reason used in refusal messages.
  static String refusal(int chainId) {
    final chain = Chains.byChainId(chainId);
    final label = chain == null ? 'chain $chainId' : '${chain.name} ($chainId)';
    return 'This build is restricted to test networks. $label is not an '
        'allowed chain, so nothing was selected, signed or sent.';
  }

  static String networkRefusal(String network) {
    final chain = Chains.tryByKey(network);
    if (chain == null) {
      return 'Unknown network "$network". This build refuses it.';
    }
    return refusal(chain.chainId);
  }

  /// Throws when [chainId] is outside the allowlist. Used at every boundary
  /// that can otherwise resurrect a disallowed chain.
  static void requireChain(int chainId, {required String action}) {
    if (isAllowedChainId(chainId)) return;
    throw StateError('${refusal(chainId)} (Refused while $action.)');
  }

  static void requireNetwork(String network, {required String action}) {
    if (isAllowedNetwork(network)) return;
    throw StateError('${networkRefusal(network)} (Refused while $action.)');
  }

  /// Native symbol for [chainId], or null when the chain is unknown.
  static String? nativeSymbolFor(int chainId) =>
      Chains.byChainId(chainId)?.nativeSymbol;

  @visibleForTesting
  static void debugSetTestnetOnly(bool value) {
    assert(() {
      _debugTestnetOnly = value;
      return true;
    }());
  }
}
