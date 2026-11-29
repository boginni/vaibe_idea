import 'package:flutter/material.dart';

import '../controllers/editor_metrics.dart';
import '../controllers/editor_store.dart';

/// The text itself plus the blinking caret, drawn on a canvas.
class EditorTextArea extends StatelessWidget {
  const EditorTextArea({
    required this.store,
    required this.minSize,
    required this.onTapDown,
    super.key,
  });

  final EditorStore store;

  /// The area always fills at least the viewport, so taps below the last
  /// line still land on it.
  final Size minSize;

  final ValueChanged<Offset> onTapDown;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final content = store.metrics.contentSize(store.document);
    final size = Size(
      content.width > minSize.width ? content.width : minSize.width,
      content.height > minSize.height ? content.height : minSize.height,
    );

    return MouseRegion(
      cursor: SystemMouseCursors.text,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) => onTapDown(details.localPosition),
        child: CustomPaint(
          key: store.textAreaKey,
          painter: _TextPainter(
            store: store,
            textColor: colors.onSurface,
            currentLineColor: colors.primary.withValues(alpha: 0.06),
          ),
          // Own layer, so the blink repaints only the caret.
          child: RepaintBoundary(
            child: CustomPaint(
              size: size,
              painter: _CaretPainter(store: store, color: colors.primary),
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
    required this.textColor,
    required this.currentLineColor,
  }) : super(repaint: Listenable.merge([store, store.verticalScroll]));

  final EditorStore store;
  final Color textColor;
  final Color currentLineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final document = store.document;
    final metrics = store.metrics;

    // Current line highlight.
    canvas.drawRect(
      Rect.fromLTWH(
        0,
        metrics.lineTop(document.caret.line),
        size.width,
        metrics.lineHeight,
      ),
      Paint()..color = currentLineColor,
    );

    final style = EditorMetrics.textStyle.copyWith(color: textColor);
    final (first, last) = metrics.visibleLines(
      store.verticalScroll,
      document.lineCount,
    );
    for (var line = first; line <= last; line++) {
      final painter = TextPainter(
        text: TextSpan(text: document.lines[line], style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(
        canvas,
        Offset(EditorMetrics.padding, metrics.lineTop(line)),
      );
      painter.dispose();
    }
  }

  @override
  bool shouldRepaint(_TextPainter old) =>
      old.textColor != textColor || old.currentLineColor != currentLineColor;
}

class _CaretPainter extends CustomPainter {
  _CaretPainter({required this.store, required this.color})
    : super(repaint: Listenable.merge([store, store.caretVisible]));

  final EditorStore store;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (!store.caretVisible.value) return;
    canvas.drawRect(
      store.metrics.caretRect(store.document.caret),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_CaretPainter old) => old.color != color;
}
