import 'package:bnb_wallet_gui/session_lock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('does not lock before the idle budget', () {
    var now = Duration.zero;
    final policy = SessionLockPolicy(now: () => now);
    now = const Duration(seconds: 59);
    expect(policy.shouldLock(budgetSeconds: 60, appLocked: false), isFalse);
    now = const Duration(seconds: 60);
    expect(policy.shouldLock(budgetSeconds: 60, appLocked: false), isTrue);
  });

  test('a successful unlock resets the idle clock', () {
    var now = Duration.zero;
    final policy = SessionLockPolicy(now: () => now);
    now = const Duration(minutes: 2);
    expect(policy.shouldLock(budgetSeconds: 60, appLocked: false), isTrue);

    policy.noteUnlock();
    expect(
      policy.shouldLock(budgetSeconds: 60, appLocked: false),
      isFalse,
      reason: 'unlocking must not inherit a stale pre-unlock timestamp',
    );

    now += const Duration(seconds: 1);
    expect(policy.shouldLock(budgetSeconds: 60, appLocked: false), isFalse);
  });

  test('a fresh unlock gets a grace window shorter than the budget', () {
    var now = Duration.zero;
    final policy = SessionLockPolicy(now: () => now);
    policy.noteUnlock();
    now = const Duration(seconds: 4);
    expect(policy.shouldLock(budgetSeconds: 1, appLocked: false), isFalse);
    expect(policy.inGrace, isTrue);
    now = const Duration(seconds: 5);
    expect(policy.shouldLock(budgetSeconds: 1, appLocked: false), isTrue);
    expect(policy.inGrace, isFalse);
  });

  test('keyboard or pointer activity resets the clock', () {
    var now = Duration.zero;
    final policy = SessionLockPolicy(now: () => now);
    now = const Duration(seconds: 55);
    policy.noteActivity();
    now = const Duration(seconds: 60);
    expect(policy.shouldLock(budgetSeconds: 60, appLocked: false), isFalse);
    now = const Duration(seconds: 115);
    expect(policy.shouldLock(budgetSeconds: 60, appLocked: false), isTrue);
  });

  test('background-only and app-lock states never trigger an idle lock', () {
    var now = Duration.zero;
    final policy = SessionLockPolicy(now: () => now);
    now = const Duration(days: 1);
    expect(policy.shouldLock(budgetSeconds: 0, appLocked: false), isFalse);
    expect(policy.shouldLock(budgetSeconds: 60, appLocked: true), isFalse);
  });

  test('stopGrace ends the post-unlock window without changing activity', () {
    var now = Duration.zero;
    final policy = SessionLockPolicy(now: () => now);
    policy.noteUnlock();
    now = const Duration(seconds: 4);
    policy.stopGrace();
    expect(policy.inGrace, isFalse);
    expect(policy.shouldLock(budgetSeconds: 1, appLocked: false), isTrue);
  });
}
