import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A 3x3 pattern unlock pad.
///
/// The pad only reports the canonical pattern string (for example `0-1-2-5`).
/// Hashing, backoff and storage live in [AppSecurity]; keeping the widget pure
/// makes it safe to reuse for setup and unlock without putting a secret in the
/// widget tree.
class PatternPad extends StatefulWidget {
  const PatternPad({
    super.key,
    this.onComplete,
    this.minDots = 4,
    this.enabled = true,
    this.clearOnComplete = true,
    this.dimension = 280,
  });

  final ValueChanged<String>? onComplete;
  final int minDots;
  final bool enabled;
  final bool clearOnComplete;
  final double dimension;

  @override
  State<PatternPad> createState() => PatternPadState();
}

class PatternPadState extends State<PatternPad> {
  final List<int> _selected = <int>[];
  Offset? _pointer;
  bool _tracking = false;

  static String canonical(List<int> dots) => dots.join('-');

  void reset() {
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _pointer = null;
      _tracking = false;
    });
  }

  int? _dotAt(Offset local, Size size) {
    final cell = size.shortestSide / 3;
    for (var index = 0; index < 9; index++) {
      final row = index ~/ 3;
      final column = index % 3;
      final center = Offset(cell * (column + 0.5), cell * (row + 0.5));
      if ((local - center).distance <= cell * 0.42) return index;
    }
    return null;
  }

  void _begin(Offset local, Size size) {
    if (!widget.enabled) return;
    final dot = _dotAt(local, size);
    setState(() {
      _selected.clear();
      _pointer = local;
      _tracking = true;
      if (dot != null) _selected.add(dot);
    });
    if (dot != null) HapticFeedback.selectionClick();
  }

  void _update(Offset local, Size size) {
    if (!widget.enabled || !_tracking) return;
    final dot = _dotAt(local, size);
    var changed = false;
    if (dot != null && !_selected.contains(dot)) {
      _selected.add(dot);
      changed = true;
      HapticFeedback.selectionClick();
    }
    if (_selected.isNotEmpty) {
      setState(() {
        _pointer = local;
        if (changed) {
          // The setState above is enough; this branch exists so the haptic is
          // not fired for every pixel of a drag within the same dot.
        }
      });
    } else {
      setState(() => _pointer = local);
    }
  }

  void _finish() {
    if (!widget.enabled || !_tracking) return;
    _tracking = false;
    final value = canonical(_selected);
    final hasEnough = _selected.length >= widget.minDots;
    if (widget.clearOnComplete) {
      setState(() {
        _selected.clear();
        _pointer = null;
      });
    } else {
      setState(() => _pointer = null);
    }
    if (hasEnough) widget.onComplete?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Pattern lock',
      hint:
          'Drag across at least ${widget.minDots} dots, then release to '
          'complete the pattern.',
      enabled: widget.enabled,
      child: SizedBox.square(
        dimension: widget.dimension,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(
              constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : widget.dimension,
              constraints.maxHeight.isFinite
                  ? constraints.maxHeight
                  : widget.dimension,
            );
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (details) => _begin(details.localPosition, size),
              onPanUpdate: (details) => _update(details.localPosition, size),
              onPanEnd: (_) => _finish(),
              onPanCancel: _finish,
              child: CustomPaint(
                painter: _PatternPainter(
                  selected: List<int>.unmodifiable(_selected),
                  pointer: _pointer,
                  active: widget.enabled ? scheme.primary : scheme.outline,
                  idle: scheme.outlineVariant,
                  surface: scheme.surface,
                ),
                size: size,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PatternPainter extends CustomPainter {
  const _PatternPainter({
    required this.selected,
    required this.pointer,
    required this.active,
    required this.idle,
    required this.surface,
  });

  final List<int> selected;
  final Offset? pointer;
  final Color active;
  final Color idle;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.shortestSide / 3;
    final centers = <Offset>[
      for (var index = 0; index < 9; index++)
        Offset(cell * ((index % 3) + 0.5), cell * ((index ~/ 3) + 0.5)),
    ];

    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(3, cell * 0.035)
      ..strokeCap = StrokeCap.round
      ..color = active;

    if (selected.isNotEmpty) {
      final path = Path()
        ..moveTo(centers[selected.first].dx, centers[selected.first].dy);
      for (final index in selected.skip(1)) {
        path.lineTo(centers[index].dx, centers[index].dy);
      }
      if (pointer != null) path.lineTo(pointer!.dx, pointer!.dy);
      canvas.drawPath(path, linePaint);
    }

    for (var index = 0; index < 9; index++) {
      final center = centers[index];
      final isSelected = selected.contains(index);
      final radius = cell * (isSelected ? 0.16 : 0.13);
      canvas.drawCircle(
        center,
        radius + cell * 0.035,
        Paint()..color = isSelected ? active.withValues(alpha: 0.18) : surface,
      );
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(2, cell * 0.022)
          ..color = isSelected ? active : idle,
      );
      if (isSelected) {
        canvas.drawCircle(center, radius * 0.42, Paint()..color = active);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PatternPainter oldDelegate) {
    return oldDelegate.selected != selected ||
        oldDelegate.pointer != pointer ||
        oldDelegate.active != active ||
        oldDelegate.idle != idle ||
        oldDelegate.surface != surface;
  }
}
