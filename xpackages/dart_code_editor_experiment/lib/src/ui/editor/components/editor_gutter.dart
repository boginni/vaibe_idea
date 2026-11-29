import 'package:flutter/material.dart';

import '../controllers/editor_metrics.dart';
import '../controllers/editor_store.dart';

/// The line numbers on the left.
class EditorGutter extends StatelessWidget {
  const EditorGutter({required this.store, super.key});

  final EditorStore store;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final width = store.metrics.gutterWidth(store.document.lineCount);

    return ColoredBox(
      color: colors.surfaceContainerHighest,
      child: CustomPaint(
        size: Size.fromWidth(width),
        painter: _GutterPainter(
          store: store,
          color: colors.onSurfaceVariant.withValues(alpha: 0.6),
          activeColor: colors.onSurface,
        ),
      ),
    );
  }
}

class _GutterPainter extends CustomPainter {
  _GutterPainter({
    required this.store,
    required this.color,
    required this.activeColor,
  }) : super(repaint: Listenable.merge([store, store.verticalScroll]));

  final EditorStore store;
  final Color color;
  final Color activeColor;

  /// Space between the numbers and the text area.
  static const rightMargin = 12.0;

  @override
  void paint(Canvas canvas, Size size) {
    final document = store.document;
    final metrics = store.metrics;
    final (first, last) = metrics.visibleLines(
      store.verticalScroll,
      document.lineCount,
    );

    for (var line = first; line <= last; line++) {
      final isCurrent = line == document.caret.line;
      final style = EditorMetrics.textStyle.copyWith(
        color: isCurrent ? activeColor : color,
      );

      final number = TextPainter(
        text: TextSpan(text: '${line + 1}', style: style),
        textDirection: TextDirection.ltr,
      );
      number.layout();

      final rightAligned = size.width - number.width - rightMargin;
      number.paint(canvas, Offset(rightAligned, metrics.lineTop(line)));

      number.dispose();
    }
  }

  @override
  bool shouldRepaint(_GutterPainter old) {
    return old.color != color || old.activeColor != activeColor;
  }
}
