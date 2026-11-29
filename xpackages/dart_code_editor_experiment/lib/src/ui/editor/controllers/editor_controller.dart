import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'editor_document.dart';
import 'editor_store.dart';

/// All the editor logic: editing, caret movement and keyboard handling.
///
/// Typing works by listening to raw key events: special keys (arrows,
/// backspace, ...) run a command, and any other key inserts its character.
class EditorController {
  EditorController({
    required this.store,
  });

  final EditorStore store;

  EditorDocument get document => store.document;

  // ---------------------------------------------------------------------------
  // Lifecycle (called by the page)
  // ---------------------------------------------------------------------------

  void attach() {
    store.focusNode.addListener(_onFocusChanged);
  }

  void detach() {
    store.focusNode.removeListener(_onFocusChanged);
    store.blinkTimer?.cancel();
  }

  // ---------------------------------------------------------------------------
  // Editing
  // ---------------------------------------------------------------------------

  void insertText(String text) {
    final offset = document.caretOffset;
    _update(document.replace(offset, offset, text));
  }

  void newline() {
    final indent = RegExp('^ *').stringMatch(document.currentLine)!;
    final column = document.caret.column;
    insertText('\n${indent.substring(0, column.clamp(0, indent.length))}');
  }

  void backspace() {
    final offset = document.caretOffset;
    if (offset > 0) {
      _update(document.replace(offset - 1, offset, ''));
    }
  }

  void deleteForward() {
    final offset = document.caretOffset;
    if (offset < document.text.length) {
      _update(document.replace(offset, offset + 1, ''));
    }
  }

  // ---------------------------------------------------------------------------
  // Caret movement
  // ---------------------------------------------------------------------------

  void moveCaretTo(CaretPosition position) =>
      _update(document.copyWith(caret: position));

  void moveLeft() {
    final CaretPosition(:line, :column) = document.caret;

    if (column > 0) {
      moveCaretTo(CaretPosition(line: line, column: column - 1));
      return;
    }

    if (line > 0) {
      moveCaretTo(
        CaretPosition(line: line - 1, column: document.lines[line - 1].length),
      );
    }
  }

  void moveRight() {
    final CaretPosition(:line, :column) = document.caret;

    if (column < document.currentLine.length) {
      moveCaretTo(CaretPosition(line: line, column: column + 1));
      return;
    }

    if (line < document.lineCount - 1) {
      moveCaretTo(CaretPosition(line: line + 1, column: 0));
    }
  }

  void moveUp() => _moveVertically(-1);

  void moveDown() => _moveVertically(1);

  void moveLineStart() => moveCaretTo(document.caret.copyWith(column: 0));

  void moveLineEnd() => moveCaretTo(
    document.caret.copyWith(column: document.currentLine.length),
  );

  void _moveVertically(int delta) {
    final target = document.caret.line + delta;

    if (target < 0) {
      return moveLineStart();
    }

    if (target >= document.lineCount) {
      return moveLineEnd();
    }

    final column = store.preferredColumn ?? document.caret.column;

    moveCaretTo(CaretPosition(line: target, column: column));
    store.preferredColumn = column;
  }

  // ---------------------------------------------------------------------------
  // Input from the UI
  // ---------------------------------------------------------------------------

  late final Map<LogicalKeyboardKey, VoidCallback> _keyBindings = {
    LogicalKeyboardKey.arrowLeft: moveLeft,
    LogicalKeyboardKey.arrowRight: moveRight,
    LogicalKeyboardKey.arrowUp: moveUp,
    LogicalKeyboardKey.arrowDown: moveDown,
    LogicalKeyboardKey.home: moveLineStart,
    LogicalKeyboardKey.end: moveLineEnd,
    LogicalKeyboardKey.backspace: backspace,
    LogicalKeyboardKey.delete: deleteForward,
    LogicalKeyboardKey.enter: newline,
    LogicalKeyboardKey.numpadEnter: newline,
    LogicalKeyboardKey.tab: () => insertText(' ' * store.tabSize),
  };

  KeyEventResult onKeyEvent(FocusNode node, KeyEvent event) {
    // We only care about presses (and repeats while a key is held down).
    if (event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }

    // 1. A special key: run its command.
    final action = _keyBindings[event.logicalKey];
    if (action != null) {
      action();
      return KeyEventResult.handled;
    }

    // 2. A key that produces a character: type it.
    final character = event.character;
    if (character != null && _isPrintable(character) && !_isShortcut()) {
      insertText(character);
      return KeyEventResult.handled;
    }

    // 3. Anything else (Shift alone, F5, Ctrl+S...): not ours.
    return KeyEventResult.ignored;
  }

  /// Filters out invisible control characters some platforms report.
  static bool _isPrintable(String character) =>
      character.runes.every((rune) => rune >= 0x20 && rune != 0x7F);

  /// Ctrl+X / Cmd+X are shortcuts, not text.
  static bool _isShortcut() =>
      HardwareKeyboard.instance.isControlPressed ||
      HardwareKeyboard.instance.isMetaPressed;

  void onTapDown(Offset localPosition) {
    moveCaretTo(store.metrics.positionAt(localPosition));
    store.focusNode.requestFocus();
  }

  // ---------------------------------------------------------------------------
  // The single place where the document changes
  // ---------------------------------------------------------------------------

  void _update(EditorDocument next) {
    store.preferredColumn = null;
    store.document = next;
    _restartBlink();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCaret());
  }

  // ---------------------------------------------------------------------------
  // Focus, caret blink and scrolling
  // ---------------------------------------------------------------------------

  void _onFocusChanged() {
    if (store.focusNode.hasFocus) {
      _restartBlink();
      return;
    }

    store.blinkTimer?.cancel();
    store.caretVisible.value = false;
  }

  void _restartBlink() {
    store.blinkTimer?.cancel();

    if (store.focusNode.hasFocus) {
      store.caretVisible.value = true;

      store.blinkTimer = Timer.periodic(const Duration(milliseconds: 530), (_) {
        store.caretVisible.value = !store.caretVisible.value;
      });
    }
  }

  void _scrollToCaret() {
    final caret = store.metrics.caretRect(document.caret);

    _reveal(store.verticalScroll, caret.top, caret.bottom);
    _reveal(store.horizontalScroll, caret.left - 24, caret.right + 24);
  }

  void _reveal(ScrollController scroll, double start, double end) {
    if (!scroll.hasClients) {
      return;
    }

    final position = scroll.position;

    if (start < position.pixels) {
      scroll.jumpTo(start.clamp(0, position.maxScrollExtent));
      return;
    }

    if (end > position.pixels + position.viewportDimension) {
      scroll.jumpTo(
        (end - position.viewportDimension).clamp(0, position.maxScrollExtent),
      );
    }
  }
}
