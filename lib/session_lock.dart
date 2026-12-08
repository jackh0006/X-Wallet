/// Monotonic idle-lock policy.
///
/// The policy is deliberately independent of the widget tree so the exact
/// behaviour that caused "unlock, then immediately lock again" can be tested
/// without waiting on real seconds. Pointer and keyboard activity both call
/// [noteActivity]. A successful unlock calls [noteUnlock], which refreshes
/// the idle baseline and opens a short grace window. The wall clock is never
/// used, so a timezone or NTP jump cannot lock the wallet early.
class SessionLockPolicy {
  SessionLockPolicy({
    Duration Function()? now,
    this.grace = const Duration(seconds: 5),
  }) : _now = now ?? _monotonicNow {
    _lastActivity = _now();
  }

  static final Stopwatch _clock = Stopwatch()..start();
  static Duration _monotonicNow() => _clock.elapsed;

  final Duration Function() _now;
  final Duration grace;

  late Duration _lastActivity;
  Duration _graceUntil = Duration.zero;

  Duration get lastActivity => _lastActivity;

  void noteActivity() {
    _lastActivity = _now();
  }

  /// A fresh unlock is activity, plus a grace window. This prevents a stale
  /// idle timer from firing in the same frame that a saved wallet opens.
  void noteUnlock() {
    noteActivity();
    _graceUntil = _lastActivity + grace;
  }

  /// Called when the app leaves the foreground and already locked explicitly.
  void stopGrace() {
    _graceUntil = Duration.zero;
  }

  bool get inGrace {
    final now = _now();
    return now < _graceUntil;
  }

  /// True when the idle budget elapsed and the caller should lock.
  ///
  /// A budget of zero means "lock on background only". An app lock screen
  /// already covers the wallet, so it is not locked a second time here.
  bool shouldLock({required int budgetSeconds, required bool appLocked}) {
    if (budgetSeconds <= 0) return false;
    if (appLocked) return false;
    final now = _now();
    if (now < _graceUntil) return false;
    return now - _lastActivity >= Duration(seconds: budgetSeconds);
  }
}
