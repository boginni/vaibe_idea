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
    );
    probe.layout();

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

  double lineTop(int line) {
    return padding + line * lineHeight;
  }

  Rect caretRect(CaretPosition caret) {
    final left = padding + caret.column * charWidth;
    final top = lineTop(caret.line);

    return Rect.fromLTWH(left, top, 2, lineHeight);
  }

  /// The (unclamped) line/column under a point in the text area.
  CaretPosition positionAt(Offset point) {
    final line = ((point.dy - padding) / lineHeight).floor();
    final column = ((point.dx - padding) / charWidth).round();

    return CaretPosition(line: line, column: column);
  }

  Size contentSize(EditorDocument document) {
    final width = (document.longestLineLength + 2) * charWidth + padding * 2;
    final height = document.lineCount * lineHeight + padding * 2;

    return Size(width, height);
  }

  double gutterWidth(int lineCount) {
    final digits = math.max(2, '$lineCount'.length);

    return digits * charWidth + 24;
  }

  /// First and last line inside the viewport, so we only paint those.
  (int, int) visibleLines(ScrollController scroll, int lineCount) {
    final lastLine = lineCount - 1;

    if (scroll.hasClients == false) {
      return (0, lastLine);
    }

    final top = scroll.offset;
    final bottom = top + scroll.position.viewportDimension;

    final first = positionAt(Offset(0, top)).line;
    final last = positionAt(Offset(0, bottom)).line + 1;

    return (math.max(0, first), math.min(lastLine, last));
  }
}
