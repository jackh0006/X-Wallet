import 'wallet_core.dart';

/// Local, user-controlled safety limits for signing.
///
/// This is not a substitute for a hardware wallet or an independent audit. It
/// prevents accidental large transfers and can lock signing entirely.
class SpendingPolicy {
  /// Native value sent by a replacement; a cancellation sends zero to self.
  static BigInt replacementNativeAmount({
    required bool cancel,
    required bool native,
    required BigInt originalAmount,
  }) => !cancel && native ? originalAmount : BigInt.zero;

  const SpendingPolicy({
    required this.frozen,
    required this.maxPerTxWei,
    required this.allowlist,
  });

  final bool frozen;
  final BigInt maxPerTxWei;
  final Set<String> allowlist;

  bool get hasMaxPerTx => maxPerTxWei > BigInt.zero;
  bool get hasAllowlist => allowlist.isNotEmpty;

  /// Returns a human-readable refusal, or null when the transfer is allowed.
  ///
  /// [recipient] is the reviewed destination. A contract creation has none;
  /// when an allowlist is configured that case fails closed rather than
  /// bypassing the allowlist.
  String? rejection({
    required BigInt nativeAmountWei,
    required String? recipient,
    String nativeSymbol = 'BNB',
  }) {
    if (frozen) {
      return 'Signing is frozen in Settings → Spending safety. Unfreeze it '
          'deliberately before sending.';
    }
    final normalizedRecipient = recipient?.trim() ?? '';
    if (hasAllowlist && normalizedRecipient.isEmpty) {
      return 'This transaction has no recipient, and your allowlist only '
          'permits named recipients. Remove the allowlist deliberately if this '
          'is intended.';
    }
    if (hasAllowlist &&
        !allowlist.contains(normalizedRecipient.toLowerCase()) &&
        !allowlist.contains(
          WalletCore.checksumAddress(normalizedRecipient).toLowerCase(),
        )) {
      return 'This recipient is not in your allowlist. Add it in Settings → '
          'Spending safety, or clear the allowlist deliberately.';
    }
    if (hasMaxPerTx && nativeAmountWei > maxPerTxWei) {
      return 'This native transfer is above your per-transaction safety limit '
          '${WalletCore.formatEther(maxPerTxWei)} $nativeSymbol. Raise the limit in '
          'Settings → Spending safety if this is intentional.';
    }
    return null;
  }
}
