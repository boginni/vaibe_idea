import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../controllers/editor_document.dart';
import '../controllers/editor_metrics.dart';
import '../controllers/editor_store.dart';

/// The text itself plus the blinking caret, drawn on a canvas.
class EditorTextArea extends StatelessWidget {
  const EditorTextArea({
    required this.store,
    required this.document,
    required this.minSize,
    required this.onTapDown,
    super.key,
  });

  final EditorStore store;
  final ValueListenable<EditorDocument> document;

  /// The area always fills at least the viewport, so taps below the last
  /// line still land on it.
  final Size minSize;

  final ValueChanged<Offset> onTapDown;

  void _handleTapDown(TapDownDetails details) {
    onTapDown(details.localPosition);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final content = store.metrics.contentSize(document.value);
    final size = Size(
      math.max(content.width, minSize.width),
      math.max(content.height, minSize.height),
    );

    return MouseRegion(
      cursor: SystemMouseCursors.text,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _handleTapDown,
        child: CustomPaint(
          painter: _TextPainter(
            store: store,
            document: document,
            textColor: colors.onSurface,
            currentLineColor: colors.primary.withValues(alpha: 0.06),
          ),
          // Own layer, so the blink repaints only the caret.
          child: RepaintBoundary(
            child: CustomPaint(
              size: size,
              painter: _CaretPainter(
                store: store,
                document: document,
                color: colors.primary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TextPainter extends CustomPainter {
  _TextPainter({
    required this.store,
    required this.document,
    required this.textColor,
    required this.currentLineColor,
  }) : super(repaint: Listenable.merge([document, store.verticalScroll]));

  final EditorStore store;
  final ValueListenable<EditorDocument> document;
  final Color textColor;
  final Color currentLineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final document = this.document.value;
    final metrics = store.metrics;

    _paintCurrentLine(canvas, size, metrics.lineTop(document.caret.line));

    final style = EditorMetrics.textStyle.copyWith(color: textColor);
    final (first, last) = metrics.visibleLines(
      store.verticalScroll,
      document.lineCount,
    );

    for (var line = first; line <= last; line++) {
      final painter = TextPainter(
        text: TextSpan(text: document.lines[line], style: style),
        textDirection: TextDirection.ltr,
      );
      painter.layout();

      final origin = Offset(EditorMetrics.padding, metrics.lineTop(line));
      painter.paint(canvas, origin);

      painter.dispose();
    }
  }

  void _paintCurrentLine(Canvas canvas, Size size, double top) {
    final rect = Rect.fromLTWH(0, top, size.width, store.metrics.lineHeight);
    final paint = Paint()..color = currentLineColor;

    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(_TextPainter old) {
    return old.document != document ||
        old.textColor != textColor ||
        old.currentLineColor != currentLineColor;
  }
}

class _CaretPainter extends CustomPainter {
  _CaretPainter({
    required this.store,
    required this.document,
    required this.color,
  }) : super(repaint: Listenable.merge([document, store.caretVisible]));

  final EditorStore store;
  final ValueListenable<EditorDocument> document;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final isHidden = store.caretVisible.value == false;

    if (isHidden) {
      return;
    }

    final rect = store.metrics.caretRect(document.value.caret);
    final paint = Paint()..color = color;

    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(_CaretPainter old) {
    return old.document != document || old.color != color;
  }
}
