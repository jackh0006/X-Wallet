import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bnb_wallet_gui/security.dart';
import 'package:bnb_wallet_gui/widgets/pattern_pad.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('pattern setup refuses before the settings vault is unlocked', () async {
    await expectLater(
      AppSecurity.setPattern('0-1-2-3'),
      throwsA(isA<StateError>()),
    );
  });

  test('pattern validation requires four distinct dots', () {
    expect(AppSecurity.isWeakPattern('0-1-2'), isTrue);
    expect(AppSecurity.isWeakPattern('0-1-2-3'), isFalse);
    expect(AppSecurity.isWeakPattern('0-1-2-1'), isTrue);
    expect(AppSecurity.isWeakPattern('0-9-2-3'), isTrue);
    expect(AppSecurity.isWeakPattern('0-1-2-5-8'), isFalse);
  });

  testWidgets('a drag over the pad reports the canonical pattern', (
    tester,
  ) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PatternPad(
              minDots: 4,
              dimension: 300,
              onComplete: (value) => result = value,
            ),
          ),
        ),
      ),
    );

    final rect = tester.getRect(find.byType(PatternPad));
    Offset dot(int index) => Offset(
      rect.left + rect.width * ((index % 3) + 0.5) / 3,
      rect.top + rect.height * ((index ~/ 3) + 0.5) / 3,
    );

    final gesture = await tester.startGesture(dot(0));
    await tester.pump();
    for (final index in const [1, 2, 5, 8]) {
      await gesture.moveTo(dot(index));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();

    expect(result, '0-1-2-5-8');
  });

  testWidgets('a short drag is not reported as a complete pattern', (
    tester,
  ) async {
    var called = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PatternPad(
              minDots: 4,
              dimension: 300,
              onComplete: (_) => called = true,
            ),
          ),
        ),
      ),
    );

    final rect = tester.getRect(find.byType(PatternPad));
    final start = Offset(
      rect.left + rect.width / 6,
      rect.top + rect.height / 6,
    );
    final gesture = await tester.startGesture(start);
    await tester.pump();
    await gesture.moveTo(
      Offset(rect.left + rect.width / 2, rect.top + rect.height / 6),
    );
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(called, isFalse);
  });
}
