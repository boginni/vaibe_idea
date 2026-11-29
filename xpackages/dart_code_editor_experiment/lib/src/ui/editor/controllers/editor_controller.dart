import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';

import 'editor_document.dart';
import 'editor_store.dart';

/// All the editor logic: editing commands, caret movement, keyboard handling
/// and the connection to the platform keyboard (IME).
///
/// It is the keyboard client itself ([DeltaTextInputClient]), so the
/// platform sends typed text straight here — no TextField involved.
class EditorController with TextInputClient, DeltaTextInputClient {
  EditorController({required this.store, this.tabSize = 2});

  final EditorStore store;
  final int tabSize;

  TextInputConnection? _connection;
  Timer? _blinkTimer;

  EditorDocument get document => store.document;

  // ---------------------------------------------------------------------------
  // Lifecycle (called by the page)
  // ---------------------------------------------------------------------------

  void attach() => store.focusNode.addListener(_onFocusChanged);

  void detach() {
    store.focusNode.removeListener(_onFocusChanged);
    _closeKeyboard();
    _blinkTimer?.cancel();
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
    final indent = RegExp('^ *').stringMatch(document.currentLine)!;
    final column = document.caret.column;
    insertText('\n${indent.substring(0, column.clamp(0, indent.length))}');
  }

  void backspace() {
    final offset = document.caretOffset;
    if (offset > 0) _update(document.replace(offset - 1, offset, ''));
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
      _update(document.copyWith(caret: position, composing: TextRange.empty));

  void moveLeft() {
    final (:line, :column) = document.caret;
    if (column > 0) {
      moveCaretTo((line: line, column: column - 1));
    } else if (line > 0) {
      moveCaretTo((line: line - 1, column: document.lines[line - 1].length));
    }
  }

  void moveRight() {
    final (:line, :column) = document.caret;
    if (column < document.currentLine.length) {
      moveCaretTo((line: line, column: column + 1));
    } else if (line < document.lineCount - 1) {
      moveCaretTo((line: line + 1, column: 0));
    }
  }

  void moveUp() => _moveVertically(-1);

  void moveDown() => _moveVertically(1);

  void moveLineStart() => moveCaretTo((line: document.caret.line, column: 0));

  void moveLineEnd() => moveCaretTo(
    (line: document.caret.line, column: document.currentLine.length),
  );

  void _moveVertically(int delta) {
    final target = document.caret.line + delta;
    if (target < 0) return moveLineStart();
    if (target >= document.lineCount) return moveLineEnd();

    final column = store.preferredColumn ?? document.caret.column;
    moveCaretTo((line: target, column: column));
    store.preferredColumn = column; // set after: moveCaretTo resets it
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
    LogicalKeyboardKey.tab: () => insertText(' ' * tabSize),
  };

  /// Navigation/editing keys. Printable characters are ignored here so they
  /// reach the keyboard (IME), which sends them back as text deltas.
  KeyEventResult onKeyEvent(FocusNode node, KeyEvent event) {
    final action = _keyBindings[event.logicalKey];
    final isComposing = !document.composing.isCollapsed;
    if (event is KeyUpEvent || action == null || isComposing) {
      return KeyEventResult.ignored;
    }
    action();
    return KeyEventResult.handled;
  }

  void onTapDown(Offset localPosition) {
    moveCaretTo(store.metrics.positionAt(localPosition));
    if (store.focusNode.hasFocus) {
      _openKeyboard(); // re-shows a dismissed soft keyboard
    } else {
      store.focusNode.requestFocus();
    }
  }

  // ---------------------------------------------------------------------------
  // The single place where the document changes
  // ---------------------------------------------------------------------------

  void _update(EditorDocument next, {bool fromKeyboard = false}) {
    store.preferredColumn = null;
    store.document = next;
    // The keyboard keeps its own copy of the text; tell it about our edits.
    if (!fromKeyboard) _connection?.setEditingState(currentTextEditingValue);
    _restartBlink();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToCaret();
      _sendCaretRectToKeyboard();
    });
  }

  // ---------------------------------------------------------------------------
  // Focus, caret blink and scrolling
  // ---------------------------------------------------------------------------

  void _onFocusChanged() {
    if (store.focusNode.hasFocus) {
      _openKeyboard();
      _restartBlink();
    } else {
      _closeKeyboard();
      _blinkTimer?.cancel();
      store.caretVisible.value = false;
    }
  }

  void _restartBlink() {
    _blinkTimer?.cancel();
    if (!store.focusNode.hasFocus) return;
    store.caretVisible.value = true;
    _blinkTimer = Timer.periodic(const Duration(milliseconds: 530), (_) {
      store.caretVisible.value = !store.caretVisible.value;
    });
  }

  void _scrollToCaret() {
    final caret = store.metrics.caretRect(document.caret);
    _reveal(store.verticalScroll, caret.top, caret.bottom);
    _reveal(store.horizontalScroll, caret.left - 24, caret.right + 24);
  }

  static void _reveal(ScrollController scroll, double start, double end) {
    if (!scroll.hasClients) return;
    final position = scroll.position;
    if (start < position.pixels) {
      scroll.jumpTo(start.clamp(0, position.maxScrollExtent));
    } else if (end > position.pixels + position.viewportDimension) {
      scroll.jumpTo(
        (end - position.viewportDimension).clamp(0, position.maxScrollExtent),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Platform keyboard (IME)
  // ---------------------------------------------------------------------------

  void _openKeyboard() {
    if (_connection?.attached ?? false) return _connection!.show();

    _connection =
        TextInput.attach(
            this,
            const TextInputConfiguration(
              inputType: TextInputType.multiline,
              inputAction: TextInputAction.newline,
              enableDeltaModel:
                  true, // send us *what changed*, not the whole text
              autocorrect: false,
              enableSuggestions: false,
            ),
          )
          ..setEditingState(currentTextEditingValue)
          ..show();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _sendCaretRectToKeyboard(),
    );
  }

  void _closeKeyboard() {
    _connection?.close();
    _connection = null;
  }

  /// Lets the keyboard place its suggestion popup next to the caret.
  void _sendCaretRectToKeyboard() {
    final box = store.textAreaKey.currentContext?.findRenderObject();
    final connection = _connection;
    if (connection == null || box is! RenderBox || !box.hasSize) return;
    connection
      ..setEditableSizeAndTransform(box.size, box.getTransformTo(null))
      ..setCaretRect(store.metrics.caretRect(document.caret));
  }

  @override
  TextEditingValue get currentTextEditingValue => TextEditingValue(
    text: document.text,
    selection: TextSelection.collapsed(offset: document.caretOffset),
    composing: document.composing,
  );

  @override
  void updateEditingValueWithDeltas(List<TextEditingDelta> deltas) {
    var next = document;
    for (final delta in deltas) {
      next = _applyDelta(next, delta);
    }
    _update(next, fromKeyboard: true);
  }

  EditorDocument _applyDelta(EditorDocument doc, TextEditingDelta delta) {
    final caret = delta.selection.isValid ? delta.selection.extentOffset : null;
    final composing = delta.composing;
    return switch (delta) {
      TextEditingDeltaInsertion(:final insertionOffset, :final textInserted) =>
        doc.replace(
          insertionOffset,
          insertionOffset,
          textInserted,
          caretOffset: caret,
          composing: composing,
        ),
      TextEditingDeltaDeletion(:final deletedRange) => doc.replace(
        deletedRange.start,
        deletedRange.end,
        '',
        caretOffset: caret,
        composing: composing,
      ),
      TextEditingDeltaReplacement(
        :final replacedRange,
        :final replacementText,
      ) =>
        doc.replace(
          replacedRange.start,
          replacedRange.end,
          replacementText,
          caretOffset: caret,
          composing: composing,
        ),
      _ => doc.copyWith(
        // only the caret / composing range changed
        caret: caret == null ? null : doc.positionOf(caret),
        composing: composing,
      ),
    };
  }

  /// Fallback when deltas are not available: the whole text is replaced.
  @override
  void updateEditingValue(TextEditingValue value) => _update(
    document.replace(
      0,
      document.text.length,
      value.text,
      caretOffset: value.selection.isValid
          ? value.selection.extentOffset
          : null,
      composing: value.composing,
    ),
    fromKeyboard: true,
  );

  @override
  void connectionClosed() => _connection = null;

  @override
  AutofillScope? get currentAutofillScope => null;

  // Newlines arrive as "\n" insertions because the input type is multiline.
  @override
  void performAction(TextInputAction action) {}

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}
}
