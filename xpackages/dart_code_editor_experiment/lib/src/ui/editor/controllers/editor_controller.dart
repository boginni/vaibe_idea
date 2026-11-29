import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../domain/dto/entities/editor_action.dart';
import '../../../domain/dto/entities/editor_settings_entity.dart';
import 'editor_document.dart';
import 'editor_store.dart';

/// All the editor logic: editing, caret movement and keyboard handling.
///
/// Typing works by listening to raw key events: special keys (arrows,
/// backspace, ...) run a command, and any other key inserts its character.
///
/// It only exists once the settings are loaded, so [settings] is always real.
/// It holds no state of its own (everything lives in [store]), so creating a
/// new one when the settings change is cheap and loses nothing.
class EditorController {
  EditorController({
    required this.store,
    required this.settings,
  });

  final EditorStore store;
  final EditorSettingsEntity settings;

  EditorDocument get document => store.document;

  // ---------------------------------------------------------------------------
  // Lifecycle (called by EditorView)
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

  /// Breaks the line, keeping the current line's indentation.
  void newline() {
    final indent = RegExp('^ *').stringMatch(document.currentLine) ?? '';
    final column = document.caret.column;
    final keptIndent = indent.substring(0, column.clamp(0, indent.length));

    insertText('\n$keptIndent');
  }

  void backspace() {
    final offset = document.caretOffset;

    if (offset == 0) {
      return;
    }

    _update(document.replace(offset - 1, offset, ''));
  }

  void deleteForward() {
    final offset = document.caretOffset;

    if (offset >= document.text.length) {
      return;
    }

    _update(document.replace(offset, offset + 1, ''));
  }

  // ---------------------------------------------------------------------------
  // Caret movement
  // ---------------------------------------------------------------------------

  void moveCaretTo(CaretPosition position) {
    _update(document.copyWith(caret: position));
  }

  void moveLeft() {
    final CaretPosition(:line, :column) = document.caret;

    if (column > 0) {
      moveCaretTo(CaretPosition(line: line, column: column - 1));
      return;
    }

    if (line == 0) {
      return;
    }

    final previousLineLength = document.lines[line - 1].length;

    moveCaretTo(CaretPosition(line: line - 1, column: previousLineLength));
  }

  void moveRight() {
    final CaretPosition(:line, :column) = document.caret;

    if (column < document.currentLine.length) {
      moveCaretTo(CaretPosition(line: line, column: column + 1));
      return;
    }

    final isLastLine = line == document.lineCount - 1;

    if (isLastLine) {
      return;
    }

    moveCaretTo(CaretPosition(line: line + 1, column: 0));
  }

  void moveUp() {
    _moveVertically(-1);
  }

  void moveDown() {
    _moveVertically(1);
  }

  void moveLineStart() {
    moveCaretTo(document.caret.copyWith(column: 0));
  }

  void moveLineEnd() {
    final lineLength = document.currentLine.length;

    moveCaretTo(document.caret.copyWith(column: lineLength));
  }

  void _moveVertically(int delta) {
    final target = document.caret.line + delta;

    if (target < 0) {
      moveLineStart();
      return;
    }

    if (target >= document.lineCount) {
      moveLineEnd();
      return;
    }

    final column = store.preferredColumn ?? document.caret.column;

    moveCaretTo(CaretPosition(line: target, column: column));
    store.preferredColumn = column; // set after: moveCaretTo resets it
  }

  // ---------------------------------------------------------------------------
  // Input from the UI
  // ---------------------------------------------------------------------------

  void insertTab() {
    insertText(' ' * settings.tabSize);
  }

  /// Runs [action]. The switch has no default, so adding a new
  /// [EditorAction] makes the compiler point here until it's handled.
  void perform(EditorAction action) {
    switch (action) {
      case EditorAction.moveLeft:
        moveLeft();
      case EditorAction.moveRight:
        moveRight();
      case EditorAction.moveUp:
        moveUp();
      case EditorAction.moveDown:
        moveDown();
      case EditorAction.moveLineStart:
        moveLineStart();
      case EditorAction.moveLineEnd:
        moveLineEnd();
      case EditorAction.backspace:
        backspace();
      case EditorAction.deleteForward:
        deleteForward();
      case EditorAction.newline:
        newline();
      case EditorAction.insertTab:
        insertTab();
    }
  }

  KeyEventResult onKeyEvent(FocusNode node, KeyEvent event) {
    // We only care about presses (and repeats while a key is held down).
    if (event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }

    // 1. A bound key: run its action.
    final action = settings.keyBindings.actionFor(event);

    if (action != null) {
      perform(action);
      return KeyEventResult.handled;
    }

    // 2. A key that produces a character: type it.
    final character = event.character;

    if (character == null || _isShortcut()) {
      return KeyEventResult.ignored;
    }

    if (_isPrintable(character) == false) {
      return KeyEventResult.ignored;
    }

    insertText(character);

    return KeyEventResult.handled;
  }

  /// Filters out invisible control characters some platforms report.
  static bool _isPrintable(String character) {
    for (final rune in character.runes) {
      final isControlCharacter = rune < 0x20 || rune == 0x7F;

      if (isControlCharacter) {
        return false;
      }
    }

    return true;
  }

  /// Ctrl+X / Cmd+X are shortcuts, not text.
  static bool _isShortcut() {
    final keyboard = HardwareKeyboard.instance;

    return keyboard.isControlPressed || keyboard.isMetaPressed;
  }

  void onTapDown(Offset localPosition) {
    final position = store.metrics.positionAt(localPosition);

    moveCaretTo(position);
    store.focusNode.requestFocus();
  }

  // ---------------------------------------------------------------------------
  // The single place where the document changes
  // ---------------------------------------------------------------------------

  void _update(EditorDocument next) {
    store.preferredColumn = null;
    store.document = next;

    _restartBlink();

    WidgetsBinding.instance.addPostFrameCallback(_scrollToCaretAfterFrame);
  }

  void _scrollToCaretAfterFrame(Duration _) {
    _scrollToCaret();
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

    if (store.focusNode.hasFocus == false) {
      return;
    }

    store.caretVisible.value = true;
    store.blinkTimer = Timer.periodic(
      const Duration(milliseconds: 530),
      _toggleCaret,
    );
  }

  void _toggleCaret(Timer _) {
    final isVisible = store.caretVisible.value;

    store.caretVisible.value = isVisible == false;
  }

  void _scrollToCaret() {
    final caret = store.metrics.caretRect(document.caret);

    _reveal(store.verticalScroll, caret.top, caret.bottom);
    _reveal(store.horizontalScroll, caret.left - 24, caret.right + 24);
  }

  /// Scrolls just enough to make `[start, end]` visible.
  void _reveal(ScrollController scroll, double start, double end) {
    if (scroll.hasClients == false) {
      return;
    }

    final position = scroll.position;
    final viewportStart = position.pixels;
    final viewportEnd = position.pixels + position.viewportDimension;

    if (start < viewportStart) {
      scroll.jumpTo(start.clamp(0, position.maxScrollExtent));
      return;
    }

    if (end > viewportEnd) {
      final target = end - position.viewportDimension;

      scroll.jumpTo(target.clamp(0, position.maxScrollExtent));
    }
  }
}
