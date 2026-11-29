import 'dart:async';

import 'package:error_handler_with_result/error_handler_with_result.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../domain/dto/entities/editor_action.dart';
import '../../../domain/repositories/editor_document_repository.dart';
import '../../../domain/repositories/editor_settings_repository.dart';
import 'editor_document.dart';
import 'editor_store.dart';

/// All the editor logic: loading, editing, caret movement and keys.
///
/// Typing works by listening to raw key events: special keys (arrows,
/// backspace, ...) run a command, and any other key inserts its character.
///
/// It holds only its store and repositories. Everything loaded (settings,
/// document) lives in the store's success state; the editing methods receive
/// that state from the widgets, which only exist once it's loaded.
class EditorController {
  const EditorController(
    this.settingsRepository,
    this.documentRepository, {
    required this.store,
  });

  final EditorSettingsRepository settingsRepository;
  final EditorDocumentRepository documentRepository;
  final EditorStore store;

  // ---------------------------------------------------------------------------
  // Loading
  // ---------------------------------------------------------------------------

  /// Loads once. Does nothing if it's loading or already loaded.
  Future<void> init() async {
    if (store.state is EditorStoreInitialState) {
      await load();
    }
  }

  /// Loads every prerequisite, then puts them in the success state together.
  /// New prerequisites (a grammar...) become more steps here.
  Future<void> load() async {
    final previous = store.state;

    store.state = EditorStoreState.loading();

    final settingsResult = await settingsRepository.getSettings();

    if (settingsResult.isFailure) {
      _fail(settingsResult.failure);
    }

    final documentResult = await documentRepository.getLastDocument();

    if (documentResult.isFailure) {
      _fail(documentResult.failure);
    }

    final document = EditorDocument.fromEntity(documentResult.success);

    store.state = EditorStoreState.success(
      settings: settingsResult.success,
      document: ValueNotifier(document),
    );

    _disposeAfterFrame(previous);
  }

  Never _fail(Failure failure) {
    store.state = EditorStoreState.failure(failure);

    failure.throwError();
  }

  /// A reload replaces the previous document; its widgets may still be on
  /// screen until the next frame, so dispose it after that.
  void _disposeAfterFrame(EditorStoreState previous) {
    if (previous is EditorStoreSuccessState) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        previous.document.dispose();
      });
    }
  }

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
  //
  // Every method below takes the success state: they can only be called by
  // widgets that exist once the editor is loaded, and those pass it in.
  // ---------------------------------------------------------------------------

  void insertText(EditorStoreSuccessState state, String text) {
    final document = state.document.value;
    final offset = document.caretOffset;

    _update(state, document.replace(offset, offset, text));
  }

  /// Breaks the line, keeping the current line's indentation.
  void newline(EditorStoreSuccessState state) {
    final document = state.document.value;
    final indent = RegExp('^ *').stringMatch(document.currentLine) ?? '';
    final column = document.caret.column;
    final keptIndent = indent.substring(0, column.clamp(0, indent.length));

    insertText(state, '\n$keptIndent');
  }

  void insertTab(EditorStoreSuccessState state) {
    insertText(state, ' ' * state.settings.tabSize);
  }

  void backspace(EditorStoreSuccessState state) {
    final document = state.document.value;
    final offset = document.caretOffset;

    if (offset == 0) {
      return;
    }

    _update(state, document.replace(offset - 1, offset, ''));
  }

  void deleteForward(EditorStoreSuccessState state) {
    final document = state.document.value;
    final offset = document.caretOffset;

    if (offset >= document.text.length) {
      return;
    }

    _update(state, document.replace(offset, offset + 1, ''));
  }

  // ---------------------------------------------------------------------------
  // Caret movement
  // ---------------------------------------------------------------------------

  void moveCaretTo(EditorStoreSuccessState state, CaretPosition position) {
    final document = state.document.value;

    _update(state, document.copyWith(caret: position));
  }

  void moveLeft(EditorStoreSuccessState state) {
    final document = state.document.value;
    final CaretPosition(:line, :column) = document.caret;

    if (column > 0) {
      moveCaretTo(state, CaretPosition(line: line, column: column - 1));
      return;
    }

    if (line == 0) {
      return;
    }

    final previousLineLength = document.lines[line - 1].length;

    moveCaretTo(
      state,
      CaretPosition(line: line - 1, column: previousLineLength),
    );
  }

  void moveRight(EditorStoreSuccessState state) {
    final document = state.document.value;
    final CaretPosition(:line, :column) = document.caret;

    if (column < document.currentLine.length) {
      moveCaretTo(state, CaretPosition(line: line, column: column + 1));
      return;
    }

    final isLastLine = line == document.lineCount - 1;

    if (isLastLine) {
      return;
    }

    moveCaretTo(state, CaretPosition(line: line + 1, column: 0));
  }

  void moveUp(EditorStoreSuccessState state) {
    _moveVertically(state, -1);
  }

  void moveDown(EditorStoreSuccessState state) {
    _moveVertically(state, 1);
  }

  void moveLineStart(EditorStoreSuccessState state) {
    final document = state.document.value;

    moveCaretTo(state, document.caret.copyWith(column: 0));
  }

  void moveLineEnd(EditorStoreSuccessState state) {
    final document = state.document.value;
    final lineLength = document.currentLine.length;

    moveCaretTo(state, document.caret.copyWith(column: lineLength));
  }

  void _moveVertically(EditorStoreSuccessState state, int delta) {
    final document = state.document.value;
    final target = document.caret.line + delta;

    if (target < 0) {
      moveLineStart(state);
      return;
    }

    if (target >= document.lineCount) {
      moveLineEnd(state);
      return;
    }

    final column = store.preferredColumn ?? document.caret.column;

    moveCaretTo(state, CaretPosition(line: target, column: column));
    store.preferredColumn = column; // set after: moveCaretTo resets it
  }

  // ---------------------------------------------------------------------------
  // Input from the UI
  // ---------------------------------------------------------------------------

  /// Runs [action]. The switch has no default, so adding a new
  /// [EditorAction] makes the compiler point here until it's handled.
  void perform(EditorStoreSuccessState state, EditorAction action) {
    switch (action) {
      case EditorAction.moveLeft:
        moveLeft(state);
      case EditorAction.moveRight:
        moveRight(state);
      case EditorAction.moveUp:
        moveUp(state);
      case EditorAction.moveDown:
        moveDown(state);
      case EditorAction.moveLineStart:
        moveLineStart(state);
      case EditorAction.moveLineEnd:
        moveLineEnd(state);
      case EditorAction.backspace:
        backspace(state);
      case EditorAction.deleteForward:
        deleteForward(state);
      case EditorAction.newline:
        newline(state);
      case EditorAction.insertTab:
        insertTab(state);
    }
  }

  KeyEventResult onKeyEvent(EditorStoreSuccessState state, KeyEvent event) {
    // We only care about presses (and repeats while a key is held down).
    if (event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }

    // 1. A bound key: run its action.
    final action = state.settings.keyBindings.actionFor(event);

    if (action != null) {
      perform(state, action);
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

    insertText(state, character);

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

  void onTapDown(EditorStoreSuccessState state, Offset localPosition) {
    final position = store.metrics.positionAt(localPosition);

    moveCaretTo(state, position);
    store.focusNode.requestFocus();
  }

  // ---------------------------------------------------------------------------
  // The single place where the document changes
  // ---------------------------------------------------------------------------

  void _update(EditorStoreSuccessState state, EditorDocument next) {
    store.preferredColumn = null;
    state.document.value = next;

    _restartBlink();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToCaret(next.caret);
    });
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

  void _scrollToCaret(CaretPosition caret) {
    final rect = store.metrics.caretRect(caret);

    _reveal(store.verticalScroll, rect.top, rect.bottom);
    _reveal(store.horizontalScroll, rect.left - 24, rect.right + 24);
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
