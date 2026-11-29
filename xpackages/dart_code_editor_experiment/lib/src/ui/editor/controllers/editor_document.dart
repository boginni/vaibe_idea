import 'dart:math' as math;

import 'package:flutter/services.dart';

/// Where the caret is. Both values are zero based.
typedef CaretPosition = ({int line, int column});

/// An immutable snapshot of the text being edited.
///
/// Positions can be expressed two ways:
/// * [CaretPosition] (line + column) — what the UI uses.
/// * a flat offset into [text] — what the platform keyboard (IME) uses.
class EditorDocument {
  const EditorDocument({
    required this.lines,
    this.caret = (line: 0, column: 0),
    this.composing = TextRange.empty,
  });

  factory EditorDocument.fromText(String text) =>
      EditorDocument(lines: _normalize(text).split('\n'));

  final List<String> lines;
  final CaretPosition caret;

  /// Text the keyboard is still composing (e.g. a word suggestion).
  final TextRange composing;

  String get text => lines.join('\n');

  int get lineCount => lines.length;

  String get currentLine => lines[caret.line];

  int get caretOffset => offsetOf(caret);

  int get longestLineLength =>
      lines.fold(0, (a, line) => math.max(a, line.length));

  int offsetOf(CaretPosition position) {
    var offset = position.column;
    for (var i = 0; i < position.line; i++) {
      offset += lines[i].length + 1; // +1 for the '\n'
    }
    return offset;
  }

  CaretPosition positionOf(int offset) {
    var remaining = math.max(0, offset);
    for (var i = 0; i < lines.length; i++) {
      if (remaining <= lines[i].length) return (line: i, column: remaining);
      remaining -= lines[i].length + 1;
    }
    return (line: lines.length - 1, column: lines.last.length);
  }

  /// Keeps [position] inside the document.
  CaretPosition clamp(CaretPosition position) {
    final line = position.line.clamp(0, lines.length - 1);
    return (line: line, column: position.column.clamp(0, lines[line].length));
  }

  /// Replaces the flat range `[start, end)` with [replacement].
  /// The caret lands after the inserted text unless [caretOffset] is given.
  EditorDocument replace(
    int start,
    int end,
    String replacement, {
    int? caretOffset,
    TextRange composing = TextRange.empty,
  }) {
    final from = positionOf(math.min(start, end));
    final to = positionOf(math.max(start, end));
    final inserted = _normalize(replacement);

    final before = lines[from.line].substring(0, from.column);
    final after = lines[to.line].substring(to.column);
    final newLines = [...lines]
      ..replaceRange(
        from.line,
        to.line + 1,
        '$before$inserted$after'.split('\n'),
      );

    final updated = EditorDocument(lines: newLines, composing: composing);
    final caret = caretOffset ?? offsetOf(from) + inserted.length;
    return updated.copyWith(caret: updated.positionOf(caret));
  }

  EditorDocument copyWith({CaretPosition? caret, TextRange? composing}) =>
      EditorDocument(
        lines: lines,
        caret: clamp(caret ?? this.caret),
        composing: composing ?? this.composing,
      );

  static String _normalize(String text) =>
      text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
}
