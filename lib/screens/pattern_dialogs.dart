import 'package:flutter/material.dart';

import '../widgets/pattern_pad.dart';

/// Two-step pattern setup: draw, then draw again to confirm.
///
/// Returns the canonical pattern string (for example `0-1-2-5`) or null when
/// the user cancels. The caller hashes it with AppSecurity and never stores
/// the clear pattern.
Future<String?> showPatternSetupDialog(
  BuildContext context, {
  String title = 'Set app pattern',
  int minDots = 4,
}) {
  String? first;
  var step = 0;
  String? error;

  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) {
        void restart() {
          setState(() {
            first = null;
            step = 0;
            error = null;
          });
        }

        void complete(String value) {
          if (step == 0) {
            setState(() {
              first = value;
              step = 1;
              error = null;
            });
            return;
          }
          if (value == first) {
            Navigator.pop(dialogContext, value);
            return;
          }
          restart();
          setState(
            () =>
                error = 'Patterns did not match. Draw the first pattern again.',
          );
        }

        return AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 340,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    step == 0
                        ? 'Draw a pattern with at least $minDots dots. It will '
                              'unlock the app after a restart. Six or more dots '
                              'is stronger.'
                        : 'Draw the same pattern again to confirm.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Theme.of(dialogContext)
                          .colorScheme
                          .onSurfaceVariant,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 18),
                  PatternPad(
                    key: ValueKey('pattern-setup-$step'),
                    minDots: minDots,
                    dimension: (MediaQuery.sizeOf(dialogContext).width - 96)
                        .clamp(200.0, 260.0),
                    onComplete: complete,
                  ),
                  const SizedBox(height: 10),
                  if (error != null)
                    Text(
                      error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Theme.of(dialogContext).colorScheme.error,
                        fontSize: 13,
                      ),
                    ),
                  TextButton(
                    onPressed: restart,
                    child: const Text('Start over'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    ),
  );
}
