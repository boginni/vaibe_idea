import 'package:flutter/foundation.dart';

/// Where the caret is: a line and a column, both zero based.
///
/// The caret sits *between* characters, so on a line of length `n` the
/// column goes from `0` (before the first character) to `n` (after the last).
@immutable
class CaretPosition {
  const CaretPosition({required this.line, required this.column});

  static const zero = CaretPosition(line: 0, column: 0);

  final int line;
  final int column;

  CaretPosition copyWith({int? line, int? column}) {
    return CaretPosition(
      line: line ?? this.line,
      column: column ?? this.column,
    );
  }

  /// Two positions are equal when they point at the same spot.
  @override
  bool operator ==(Object other) {
    if (other is CaretPosition) {
      return other.line == line && other.column == column;
    }

    return false;
  }

  @override
  int get hashCode {
    return Object.hash(line, column);
  }

  @override
  String toString() {
    return 'CaretPosition(line: $line, column: $column)';
  }
}
