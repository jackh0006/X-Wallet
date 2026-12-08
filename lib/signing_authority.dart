import 'package:flutter/foundation.dart';

import 'chain_policy.dart';
import 'dex_venues.dart';
import 'spending_policy.dart';
import 'storage.dart';
import 'wallet_core.dart';

/// Refusal raised by [SigningAuthority].
///
/// Extends [StateError] so existing callers that treat any rejected signing
/// attempt as a state error keep working, while the message stays suitable for
/// showing to the user unchanged.
class SigningRefused extends StateError {
  SigningRefused(super.message);
}

/// The single authoritative check every signing and broadcasting path runs.
///
/// The UI is not the gate. Hot signing ([RpcService.signOnly]), cold signing
/// and cold companion broadcast all call this class directly, so a caller that
/// skips the screen — an integration, a future feature or a bug — still fails
/// closed. It combines three independent controls:
///
/// 1. the live authenticated session registered by the app (unlocked, not
///    app-locked, and bound to the address that would sign);
/// 2. the enforced chain allowlist in [ChainPolicy];
/// 3. the durable spending policy read from storage at the moment of signing,
///    not the copy a screen happened to hold.
///
/// An optional caller callback may only *revoke* a request. It is never the
/// source of the decision.
class SigningAuthority {
  SigningAuthority._();

  static bool Function()? _sessionValid;
  static String? Function()? _sessionAddress;

  /// Registers the live session check. [AppState] binds this once and returns
  /// false whenever the wallet is locked, app-locked or not initialised.
  static void bindSession({
    required bool Function() isValid,
    String? Function()? address,
  }) {
    _sessionValid = isValid;
    _sessionAddress = address;
  }

  static void clearSession() {
    _sessionValid = null;
    _sessionAddress = null;
  }

  /// True only while a real, unlocked session is registered.
  static bool get hasLiveSession {
    final check = _sessionValid;
    if (check == null) return false;
    try {
      return check();
    } catch (_) {
      return false;
    }
  }

  /// The spending policy as it is stored right now.
  ///
  /// An allowlist that exists but cannot be parsed is treated as frozen: a
  /// corrupt file must not silently remove the user's restriction.
  static SpendingPolicy loadPolicy() => SpendingPolicy(
    frozen: AppStorage.spendingFrozen || AppStorage.spendingAllowlistUnreadable,
    maxPerTxWei: AppStorage.spendingMaxPerTxWei,
    allowlist: AppStorage.spendingAllowlist
        .map((entry) => entry.trim().toLowerCase())
        .where((entry) => entry.isNotEmpty)
        .toSet(),
  );

  /// Enforces every control for one transfer-shaped operation.
  ///
  /// [action] is a short phrase naming the boundary ("offline signing",
  /// "broadcast") so a refusal says where it happened. Throws [SigningRefused]
  /// when signing must not continue; returns normally only when all checks
  /// pass.
  static void requireNativeTransfer({
    required String action,
    required int chainId,
    required String from,
    String? recipient,
    required BigInt valueWei,
    required String nativeSymbol,
    bool Function()? isAuthorized,
  }) {
    // The caller callback may only veto. It runs first so a revoked review is
    // reported as a cancellation, not as a policy error.
    _requireCaller(isAuthorized);

    try {
      ChainPolicy.requireChain(chainId, action: action);
    } on StateError catch (error) {
      // Keep one refusal type at the signing boundary.
      throw SigningRefused(error.message);
    }
    _requireSession(from, action: action);
    final SpendingPolicy policy;
    try {
      policy = loadPolicy();
    } catch (_) {
      // Unreadable storage must not turn into an allow. Treat it as a refusal
      // with its own message instead of leaking a storage error.
      throw SigningRefused(
        'The stored spending policy could not be read, so signing was '
        'refused. Unlock the wallet and try again.',
      );
    }
    final reason = policy.rejection(
      nativeAmountWei: valueWei,
      recipient: recipient,
      nativeSymbol: nativeSymbol,
    );
    if (reason != null) {
      throw SigningRefused(reason);
    }

    // Nothing above awaited, so the decision still describes the transaction
    // about to be serialized. Callers that await must call this method again
    // immediately before signing.
    _requireCaller(isAuthorized);
  }

  /// Enforces the signing controls for a reviewed DEX operation.
  ///
  /// A swap is not a send to a user-chosen recipient: the transaction target
  /// must be one of the compiled, reviewed routers in [DexVenues], and an
  /// approval's spender must be that same router. The send-recipient
  /// allowlist is therefore not applied here; applying it to a token contract
  /// would make ordinary approvals impossible. Frozen signing and the native
  /// per-transaction limit still apply, and every approval is exact-amount.
  /// This method is only called by the swap path after its own router check.
  static void requireDexOperation({
    required String action,
    required int chainId,
    required String from,
    required BigInt valueWei,
    required String nativeSymbol,
    required String router,
    String? spender,
    bool Function()? isAuthorized,
  }) {
    _requireCaller(isAuthorized);
    try {
      ChainPolicy.requireChain(chainId, action: action);
    } on StateError catch (error) {
      throw SigningRefused(error.message);
    }
    _requireSession(from, action: action);

    final SpendingPolicy policy;
    try {
      policy = loadPolicy();
    } catch (_) {
      throw SigningRefused(
        'The stored spending policy could not be read, so signing was '
        'refused. Unlock the wallet and try again.',
      );
    }
    if (policy.frozen) {
      throw SigningRefused(
        'Signing is frozen in Settings → Spending safety. Unfreeze it '
        'deliberately before swapping.',
      );
    }
    if (!DexVenues.isKnownRouter(chainId, router)) {
      throw SigningRefused(
        'This swap does not target a reviewed DEX router on this chain, so '
        'signing was refused.',
      );
    }
    if (spender != null && !DexVenues.isKnownRouter(chainId, spender)) {
      throw SigningRefused(
        'This approval spender is not the reviewed DEX router, so signing was '
        'refused.',
      );
    }
    if (policy.hasMaxPerTx && valueWei > policy.maxPerTxWei) {
      throw SigningRefused(
        'This swap sends more than your per-transaction safety limit '
        '${WalletCore.formatEther(policy.maxPerTxWei)} $nativeSymbol. '
        'Raise the limit in Settings → Spending safety if this is intentional.',
      );
    }
    _requireCaller(isAuthorized);
  }

  static void _requireCaller(bool Function()? isAuthorized) {
    if (isAuthorized != null && !isAuthorized()) {
      throw StateError(
        'Signing was cancelled because the wallet or settings changed.',
      );
    }
  }

  static void _requireSession(String from, {required String action}) {
    if (!hasLiveSession) {
      throw SigningRefused(
        'There is no authenticated wallet session, so signing was refused. '
        'Unlock the wallet and try again.',
      );
    }
    final expected = _sessionAddress?.call();
    if (expected != null &&
        expected.trim().isNotEmpty &&
        from.trim().isNotEmpty &&
        expected.toLowerCase() != from.toLowerCase()) {
      throw SigningRefused(
        'The unlocked account does not match the account this transaction '
        'would sign for, so signing was refused.',
      );
    }
  }

  // ------------------------------------------------------------- testing ----

  @visibleForTesting
  static void debugBindOpenSession() {
    bindSession(isValid: () => true);
  }

  @visibleForTesting
  static void debugReset() {
    clearSession();
  }
}
