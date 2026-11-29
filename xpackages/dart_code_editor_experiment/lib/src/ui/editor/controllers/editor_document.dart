import 'dart:math' as math;

import '../../../domain/dto/entities/editor_document_entity.dart';
import 'caret_position.dart';

export 'caret_position.dart';

/// An immutable snapshot of the text being edited.
///
/// Positions can be expressed two ways:
/// * [CaretPosition] (line + column) — what the UI uses.
/// * a flat offset into [text] — handy for inserting/removing text.
class EditorDocument {
  const EditorDocument({
    required this.lines,
    required this.caret,
  });

  /// A saved document, with the caret where it was left (kept inside the
  /// text in case the saved position no longer fits).
  factory EditorDocument.fromEntity(EditorDocumentEntity entity) {
    final lines = _normalize(entity.text).split('\n');
    final document = EditorDocument(lines: lines, caret: CaretPosition.zero);
    final caret = CaretPosition(
      line: entity.caretLine,
      column: entity.caretColumn,
    );

    return document.copyWith(caret: caret);
  }

  final List<String> lines;
  final CaretPosition caret;

  String get text {
    return lines.join('\n');
  }

  int get lineCount {
    return lines.length;
  }

  String get currentLine {
    return lines[caret.line];
  }

  int get caretOffset {
    return offsetOf(caret);
  }

  int get longestLineLength {
    var longest = 0;

    for (final line in lines) {
      longest = math.max(longest, line.length);
    }

    return longest;
  }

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
      if (remaining <= lines[i].length) {
        return CaretPosition(line: i, column: remaining);
      }

      remaining -= lines[i].length + 1;
    }

    return CaretPosition(line: lines.length - 1, column: lines.last.length);
  }

  /// Keeps [position] inside the document.
  CaretPosition clamp(CaretPosition position) {
    final line = position.line.clamp(0, lines.length - 1);
    final column = position.column.clamp(0, lines[line].length);

    return CaretPosition(line: line, column: column);
  }

  /// Replaces the flat range `[start, end)` with [replacement].
  /// The caret lands right after the inserted text.
  EditorDocument replace(int start, int end, String replacement) {
    final from = positionOf(math.min(start, end));
    final to = positionOf(math.max(start, end));
    final inserted = _normalize(replacement);

    final before = lines[from.line].substring(0, from.column);
    final after = lines[to.line].substring(to.column);
    final replacedLines = '$before$inserted$after'.split('\n');

    final newLines = [...lines];
    newLines.replaceRange(from.line, to.line + 1, replacedLines);

    final updated = EditorDocument(lines: newLines, caret: from);
    final caretOffset = offsetOf(from) + inserted.length;

    return updated.copyWith(caret: updated.positionOf(caretOffset));
  }

  EditorDocument copyWith({CaretPosition? caret}) {
    final position = caret ?? this.caret;

    return EditorDocument(lines: lines, caret: clamp(position));
  }

  static String _normalize(String text) {
    return text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  }
}
