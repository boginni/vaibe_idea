import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'editor_document.dart';

/// Sizes used to lay out the editor.
///
/// The font is monospace, so every character has the same width and the
/// geometry is plain arithmetic: `x = column * charWidth`, `y = line * lineHeight`.
class EditorMetrics {
  EditorMetrics() {
    final probe = TextPainter(
      text: const TextSpan(text: 'M', style: textStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    charWidth = probe.width;
    lineHeight = probe.height;
    probe.dispose();
  }

  static const textStyle = TextStyle(
    fontFamily: 'monospace',
    fontFamilyFallback: ['Menlo', 'Consolas', 'Courier New', 'Courier'],
    fontSize: 14,
    height: 1.5,
  );

  static const padding = 8.0;

  late final double charWidth;
  late final double lineHeight;

  double lineTop(int line) => padding + line * lineHeight;

  Rect caretRect(CaretPosition caret) => Rect.fromLTWH(
    padding + caret.column * charWidth,
    lineTop(caret.line),
    2,
    lineHeight,
  );

  /// The (unclamped) line/column under a point in the text area.
  CaretPosition positionAt(Offset point) => CaretPosition(
    line: ((point.dy - padding) / lineHeight).floor(),
    column: ((point.dx - padding) / charWidth).round(),
  );

  Size contentSize(EditorDocument document) => Size(
    (document.longestLineLength + 2) * charWidth + padding * 2,
    document.lineCount * lineHeight + padding * 2,
  );

  double gutterWidth(int lineCount) =>
      math.max(2, '$lineCount'.length) * charWidth + 24;

  /// First and last line inside the viewport, so we only paint those.
  (int, int) visibleLines(ScrollController scroll, int lineCount) {
    if (!scroll.hasClients) return (0, lineCount - 1);
    final top = scroll.offset;
    final bottom = top + scroll.position.viewportDimension;
    return (
      math.max(0, positionAt(Offset(0, top)).line),
      math.min(lineCount - 1, positionAt(Offset(0, bottom)).line + 1),
    );
  }
}
