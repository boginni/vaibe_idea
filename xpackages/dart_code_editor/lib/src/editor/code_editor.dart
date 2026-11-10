import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../editor_api.dart';
import '../workspace.dart';
import 'code_controller.dart';
import 'highlight.dart';
import 'popups.dart';

const _pad = 8.0;
const _indent = '  ';

/// The editing surface for one [Document]: a gutter, the text, completion,
/// hover popups, Ctrl+click to go to definition and IDE-style keys.
class CodeEditor extends StatefulWidget {
  const CodeEditor({super.key, required this.workspace, required this.document});

  final Workspace workspace;
  final Document document;

  @override
  State<CodeEditor> createState() => _CodeEditorState();
}

class _CodeEditorState extends State<CodeEditor> {
  late final _focus = FocusNode(onKeyEvent: _onKey);
  final _vertical = ScrollController();
  final _horizontal = ScrollController();
  final _fieldKey = GlobalKey();
  late double _charWidth;

  Document get doc => widget.document;
  CodeController get controller => doc.controller;
  EditorApi get api => widget.workspace.api;

  String _lastText = '';
  int _longestLine = 0;

  // Completion.
  final _completionPortal = OverlayPortalController();
  List<CompletionItem> _allItems = const [];
  List<CompletionItem> _items = const [];
  int _selected = 0;
  int _completionStart = 0;
  bool _incomplete = false;
  Timer? _completionTimer;
  int _completionRequest = 0;

  // Hover (popup) and Ctrl+hover (link).
  final _hoverPortal = OverlayPortalController();
  Offset? _pointer;
  Timer? _hoverTimer;
  TextRange? _hoverWord;
  Hover? _hover;
  List<Diagnostic> _hoverDiagnostics = const [];
  Offset _hoverAt = Offset.zero;

  @override
  void initState() {
    super.initState();
    final painter = TextPainter(
      text: TextSpan(text: 'M' * 100, style: EditorTheme.base),
      textDirection: TextDirection.ltr,
    )..layout();
    _charWidth = painter.width / 100;
    painter.dispose();
    _attach();
  }

  @override
  void didUpdateWidget(CodeEditor old) {
    super.didUpdateWidget(old);
    if (old.document != doc) {
      old.document.controller.removeListener(_onControllerChanged);
      _closeCompletion();
      _hideHover();
      _attach();
    }
  }

  void _attach() {
    _lastText = controller.text;
    _longestLine = _measureLongest(_lastText);
    controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      _revealPending();
    });
  }

  @override
  void dispose() {
    controller.removeListener(_onControllerChanged);
    _completionTimer?.cancel();
    _hoverTimer?.cancel();
    _focus.dispose();
    _vertical.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  static int _measureLongest(String text) {
    var longest = 0, start = 0;
    while (true) {
      final end = text.indexOf('\n', start);
      final len = (end < 0 ? text.length : end) - start;
      if (len > longest) longest = len;
      if (end < 0) return longest;
      start = end + 1;
    }
  }

  // --- reacting to edits ----------------------------------------------------

  void _onControllerChanged() {
    final text = controller.text;
    final caret = controller.selection.baseOffset;
    if (text == _lastText) {
      // Selection only: close completion when the caret leaves the word.
      if (_completionPortal.isShowing && (caret < _completionStart || caret > _wordEnd(text, _completionStart))) {
        _closeCompletion();
      }
      return;
    }
    final previous = _lastText;
    _lastText = text;
    final longest = _measureLongest(text);
    if (longest != _longestLine) setState(() => _longestLine = longest);
    _hideHover();
    controller.link = null;
    if (doc.readOnly || !doc.dart) return;

    final typed = text.length == previous.length + 1 && caret > 0 && caret <= text.length
        ? text.codeUnitAt(caret - 1)
        : null;
    if (typed != null && isIdentChar(typed)) {
      if (_completionPortal.isShowing) _filter();
      _scheduleCompletion();
    } else if (typed == 46 /* . */ ) {
      _closeCompletion();
      _scheduleCompletion(trigger: '.');
    } else if (text.length < previous.length && _completionPortal.isShowing && caret >= _completionStart) {
      _filter();
      _scheduleCompletion();
    } else {
      _closeCompletion();
    }
  }

  int _wordStart(String text, int offset) {
    var i = offset;
    while (i > 0 && isIdentChar(text.codeUnitAt(i - 1))) {
      i--;
    }
    return i;
  }

  int _wordEnd(String text, int offset) {
    var i = offset;
    while (i < text.length && isIdentChar(text.codeUnitAt(i))) {
      i++;
    }
    return i;
  }

  TextRange? _wordAt(String text, int offset) {
    if (offset < text.length && isIdentChar(text.codeUnitAt(offset))) {
      return TextRange(start: _wordStart(text, offset), end: _wordEnd(text, offset));
    }
    return null;
  }

  // --- completion -------------------------------------------------------------

  void _scheduleCompletion({String? trigger}) {
    _completionTimer?.cancel();
    _completionTimer = Timer(const Duration(milliseconds: 120), () => _requestCompletion(trigger: trigger));
  }

  Future<void> _requestCompletion({String? trigger, int retries = 14}) async {
    final id = ++_completionRequest;
    final text = controller.text;
    final caret = controller.selection.baseOffset;
    if (caret < 0) return;
    final start = _wordStart(text, caret);
    try {
      final result = await api.complete(doc.path, text, caret, trigger: trigger);
      if (!mounted || id != _completionRequest) return;
      // Still the same word? (typing continued while waiting is fine)
      final now = controller.selection.baseOffset;
      if (_wordStart(controller.text, now) != start) return;
      _completionStart = start;
      _allItems = result.items;
      _incomplete = result.incomplete;
      _filter(keepSelection: false);
      if (_items.isEmpty && result.incomplete && retries > 0) {
        // Nothing matches yet, but the server stopped early: right after it
        // starts it is still indexing libraries that aren't imported yet.
        await Future<void>.delayed(const Duration(milliseconds: 600));
        if (mounted && id == _completionRequest) {
          unawaited(_requestCompletion(trigger: trigger, retries: retries - 1));
        }
      }
    } catch (e) {
      debugPrint('completion failed: $e');
    }
  }

  void _filter({bool keepSelection = true}) {
    final text = controller.text;
    final caret = controller.selection.baseOffset.clamp(_completionStart, text.length);
    final prefix = text.substring(_completionStart, caret);
    final previous = keepSelection && _items.isNotEmpty ? _items[_selected.clamp(0, _items.length - 1)] : null;
    final ranked =
        [for (final (i, item) in _allItems.indexed) (item: item, match: matchClass(prefix, item.filterText), index: i)]
            .where((r) => prefix.isEmpty || r.match < 4)
            .toList()
          ..sort((a, b) => a.match != b.match ? a.match.compareTo(b.match) : a.index.compareTo(b.index));
    _items = [for (final r in ranked.take(200)) r.item];
    // Hide when the only suggestion is exactly what's typed.
    if (_items.isEmpty || (_items.length == 1 && _items.first.insertText == prefix)) {
      _closeCompletion(cancel: false);
      return;
    }
    final kept = previous == null ? -1 : _items.indexOf(previous);
    setState(() => _selected = kept < 0 ? 0 : kept);
    _completionPortal.show();
  }

  /// Hides the list; [cancel] also drops requests still in flight.
  void _closeCompletion({bool cancel = true}) {
    if (cancel) {
      _completionTimer?.cancel();
      _completionRequest++;
    }
    if (_completionPortal.isShowing) {
      _completionPortal.hide();
      setState(() {});
    }
  }

  Future<void> _accept(CompletionItem item) async {
    final text = controller.text;
    final caret = controller.selection.baseOffset.clamp(_completionStart, text.length);
    // Replace the typed prefix (and the rest of the word, like IDEs do on Tab).
    final end = _wordEnd(text, caret);
    final newText = text.replaceRange(_completionStart, end, item.insertText);
    final newCaret = _completionStart + item.insertText.length;
    _closeCompletion();
    controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newCaret),
    );
    if (item.import == null) return;
    try {
      final resolved = await api.resolve(doc.path, newText, item);
      if (controller.text != newText || resolved.edits.isEmpty) return;
      var out = newText;
      var caretOut = newCaret;
      for (final e in [...resolved.edits]..sort((a, b) => b.start.compareTo(a.start))) {
        out = out.replaceRange(e.start, e.end, e.text);
        if (e.start <= caretOut) caretOut += e.text.length - (e.end - e.start);
      }
      controller.value = TextEditingValue(
        text: out,
        selection: TextSelection.collapsed(offset: caretOut),
      );
    } catch (e) {
      widget.workspace.report('Could not add the import: $e');
    }
  }

  void _moveSelection(int delta) {
    if (_items.isEmpty) return;
    setState(() => _selected = (_selected + delta).clamp(0, _items.length - 1));
  }

  // --- keys -------------------------------------------------------------------

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    final keys = HardwareKeyboard.instance;
    final ctrl = keys.isControlPressed || keys.isMetaPressed;
    if (e is KeyUpEvent) {
      if (!ctrl && controller.link != null) controller.link = null;
      return KeyEventResult.ignored;
    }
    final key = e.logicalKey;
    final shift = keys.isShiftPressed, alt = keys.isAltPressed;

    if ((key == LogicalKeyboardKey.controlLeft ||
            key == LogicalKeyboardKey.controlRight ||
            key == LogicalKeyboardKey.metaLeft) &&
        _pointer != null) {
      _updateLink(_pointer!);
      return KeyEventResult.ignored;
    }

    if (_completionPortal.isShowing) {
      if (key == LogicalKeyboardKey.arrowDown) return _handled(() => _moveSelection(1));
      if (key == LogicalKeyboardKey.arrowUp) return _handled(() => _moveSelection(-1));
      if (key == LogicalKeyboardKey.pageDown) return _handled(() => _moveSelection(8));
      if (key == LogicalKeyboardKey.pageUp) return _handled(() => _moveSelection(-8));
      if ((key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter || key == LogicalKeyboardKey.tab) &&
          _items.isNotEmpty) {
        return _handled(() => _accept(_items[_selected]));
      }
      if (key == LogicalKeyboardKey.escape) return _handled(_closeCompletion);
    }
    if (key == LogicalKeyboardKey.escape && _hoverPortal.isShowing) return _handled(_hideHover);

    if (ctrl && key == LogicalKeyboardKey.space) return _handled(() => _requestCompletion());
    if (ctrl && key == LogicalKeyboardKey.keyS) return _handled(_save);
    if ((ctrl && shift && key == LogicalKeyboardKey.keyF) || (ctrl && alt && key == LogicalKeyboardKey.keyL)) {
      return _handled(_format);
    }
    if (key == LogicalKeyboardKey.f12 || (ctrl && key == LogicalKeyboardKey.keyB)) {
      return _handled(() => _goToDefinition(controller.selection.baseOffset));
    }
    if (alt && key == LogicalKeyboardKey.arrowLeft) return _handled(widget.workspace.goBack);
    if (alt && key == LogicalKeyboardKey.arrowRight) return _handled(widget.workspace.goForward);

    if (doc.readOnly) return KeyEventResult.ignored;
    if (ctrl && key == LogicalKeyboardKey.slash) return _handled(_toggleComment);
    if (ctrl && key == LogicalKeyboardKey.keyD) return _handled(_duplicateLine);
    if (key == LogicalKeyboardKey.tab) return _handled(() => shift ? _outdent() : _indentOrTab());
    if ((key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) && !ctrl && !alt) {
      return _handled(_newline);
    }
    final char = e.character;
    if (char != null && char.length == 1 && !ctrl && !alt) return _typed(char);
    return KeyEventResult.ignored;
  }

  KeyEventResult _handled(FutureOr<void> Function() action) {
    action();
    return KeyEventResult.handled;
  }

  void _replace(int start, int end, String text, {int? caret, TextSelection? selection}) {
    final value = controller.text.replaceRange(start, end, text);
    controller.value = TextEditingValue(
      text: value,
      selection: selection ?? TextSelection.collapsed(offset: caret ?? start + text.length),
    );
  }

  static const _pairs = {'(': ')', '[': ']', '{': '}'};

  /// Brackets: auto-close, type over the closer, outdent a lone `}`.
  KeyEventResult _typed(String char) {
    final sel = controller.selection;
    if (!sel.isValid) return KeyEventResult.ignored;
    final text = controller.text;
    final next = sel.end < text.length ? text[sel.end] : '';
    if (_pairs.containsKey(char)) {
      if (!sel.isCollapsed) {
        // Wrap the selection.
        final inner = sel.textInside(text);
        _replace(
          sel.start,
          sel.end,
          '$char$inner${_pairs[char]}',
          selection: TextSelection(baseOffset: sel.start + 1, extentOffset: sel.start + 1 + inner.length),
        );
        return KeyEventResult.handled;
      }
      if (next.isEmpty || ' \n\t)]};,'.contains(next)) {
        _replace(sel.start, sel.end, '$char${_pairs[char]}', caret: sel.start + 1);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (_pairs.containsValue(char) && sel.isCollapsed) {
      if (next == char) {
        controller.selection = TextSelection.collapsed(offset: sel.start + 1);
        return KeyEventResult.handled;
      }
      if (char == '}') {
        final lineStart = text.lastIndexOf('\n', sel.start - 1) + 1;
        final before = text.substring(lineStart, sel.start);
        if (before.trim().isEmpty && before.length >= _indent.length) {
          _replace(sel.start - _indent.length, sel.start, '}');
          return KeyEventResult.handled;
        }
      }
    }
    return KeyEventResult.ignored;
  }

  void _newline() {
    final sel = controller.selection;
    final text = controller.text;
    final lineStart = text.lastIndexOf('\n', sel.start - 1) + 1;
    final line = text.substring(lineStart, sel.start);
    final indent = RegExp(r'^[ \t]*').firstMatch(line)![0]!;
    final last = line.trimRight().isEmpty ? '' : line.trimRight()[line.trimRight().length - 1];
    final opens = _pairs.containsKey(last);
    final next = sel.end < text.length ? text[sel.end] : '';
    if (opens && next == _pairs[last]) {
      // Between brackets: open an indented line and push the closer down.
      final inner = '\n$indent$_indent';
      _replace(sel.start, sel.end, '$inner\n$indent', caret: sel.start + inner.length);
    } else {
      _replace(sel.start, sel.end, '\n$indent${opens ? _indent : ''}');
    }
  }

  /// Line range [start, end) covering the selection.
  (int, int) _selectedLines() {
    final sel = controller.selection;
    final text = controller.text;
    final start = text.lastIndexOf('\n', sel.start - 1) + 1;
    var endAt = sel.end;
    if (!sel.isCollapsed && endAt > start && text[endAt - 1] == '\n') endAt--;
    var end = text.indexOf('\n', endAt);
    if (end < 0) end = text.length;
    return (start, end);
  }

  void _mapLines(String Function(String line, int index) f) {
    final (start, end) = _selectedLines();
    final lines = controller.text.substring(start, end).split('\n');
    final out = [for (final (i, l) in lines.indexed) f(l, i)].join('\n');
    final sel = controller.selection;
    _replace(
      start,
      end,
      out,
      selection: sel.isCollapsed
          ? TextSelection.collapsed(offset: (sel.start + out.length - (end - start)).clamp(start, start + out.length))
          : TextSelection(baseOffset: start, extentOffset: start + out.length),
    );
  }

  void _indentOrTab() {
    final sel = controller.selection;
    if (sel.isCollapsed || !sel.textInside(controller.text).contains('\n')) {
      _replace(sel.start, sel.end, _indent);
    } else {
      _mapLines((l, _) => l.isEmpty ? l : '$_indent$l');
    }
  }

  void _outdent() => _mapLines((l, _) => l.startsWith(_indent) ? l.substring(_indent.length) : l.trimLeft());

  void _toggleComment() {
    final (start, end) = _selectedLines();
    final lines = controller.text.substring(start, end).split('\n');
    final code = lines.where((l) => l.trim().isNotEmpty);
    final commented = code.isNotEmpty && code.every((l) => l.trimLeft().startsWith('//'));
    final minIndent = code.isEmpty ? 0 : code.map((l) => l.length - l.trimLeft().length).reduce(math.min);
    _mapLines((l, _) {
      if (l.trim().isEmpty) return l;
      if (commented) return l.replaceFirst(RegExp(r'// ?'), '');
      return '${l.substring(0, minIndent)}// ${l.substring(minIndent)}';
    });
  }

  void _duplicateLine() {
    final (start, end) = _selectedLines();
    final block = controller.text.substring(start, end);
    final caret = controller.selection.baseOffset + block.length + 1;
    _replace(end, end, '\n$block', caret: caret);
  }

  Future<void> _save() async {
    try {
      await doc.save();
    } catch (e) {
      widget.workspace.report('Save failed: $e');
    }
  }

  Future<void> _format() async {
    try {
      await doc.format();
    } catch (e) {
      widget.workspace.report('Format failed: $e');
    }
  }

  // --- navigation -------------------------------------------------------------

  Future<void> _goToDefinition(int offset) async {
    if (!doc.dart || offset < 0) return;
    try {
      final locations = await api.definition(doc.path, controller.text, offset);
      if (!mounted) return;
      if (locations.isEmpty) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('No definition here'), duration: Duration(seconds: 1)));
        return;
      }
      final l = locations.first;
      if (l.path == doc.path) {
        widget.workspace.jump(offsetAt(controller.text, l.line, l.character));
        _revealPending();
      } else {
        await widget.workspace.open(l.path, line: l.line, character: l.character);
      }
    } catch (e) {
      widget.workspace.report(e);
    }
  }

  /// Scrolls to [Document.pendingReveal] (set by navigation).
  void _revealPending() {
    final offset = doc.pendingReveal;
    if (offset == null || !_vertical.hasClients) return;
    doc.pendingReveal = null;
    final text = controller.text;
    final before = text.substring(0, offset.clamp(0, text.length));
    final line = '\n'.allMatches(before).length;
    final column = before.length - (before.lastIndexOf('\n') + 1);
    final viewport = _vertical.position.viewportDimension;
    final y = _pad + line * EditorTheme.lineExtent;
    if (y < _vertical.offset || y > _vertical.offset + viewport - EditorTheme.lineExtent * 2) {
      _vertical.jumpTo((y - viewport / 3).clamp(0, _vertical.position.maxScrollExtent));
    }
    if (_horizontal.hasClients) {
      final x = column * _charWidth;
      final width = _horizontal.position.viewportDimension;
      if (x < _horizontal.offset || x > _horizontal.offset + width - 40) {
        _horizontal.jumpTo((x - width / 3).clamp(0, _horizontal.position.maxScrollExtent));
      }
    }
    _focus.requestFocus();
  }

  // --- mouse --------------------------------------------------------------------

  RenderEditable? _editable() {
    RenderEditable? found;
    void visit(RenderObject o) {
      if (found != null) return;
      if (o is RenderEditable) {
        found = o;
        return;
      }
      o.visitChildren(visit);
    }

    final root = _fieldKey.currentContext?.findRenderObject();
    if (root != null) visit(root);
    return found;
  }

  int? _offsetAt(Offset global) {
    final editable = _editable();
    if (editable == null) return null;
    final local = editable.globalToLocal(global);
    if (local.dy < 0 || local.dy > editable.size.height) return null;
    final position = editable.getPositionForPoint(global);
    // getPositionForPoint snaps to the nearest char; reject points past the line end.
    final caret = editable.getLocalRectForCaret(position);
    if ((local.dx - caret.left).abs() > _charWidth * 1.5) return null;
    return position.offset;
  }

  bool get _ctrl => HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;

  void _onHover(PointerHoverEvent e) {
    _pointer = e.position;
    if (_ctrl) _updateLink(e.position);
    final offset = _offsetAt(e.position);
    final word = offset == null ? null : _wordAt(controller.text, offset);
    final diagnosticsHere = offset == null ? const <Diagnostic>[] : _diagnosticsAt(offset);
    final target = word ?? (diagnosticsHere.isEmpty ? null : TextRange.collapsed(offset!));
    if (target == _hoverWord) return;
    _hoverWord = target;
    _hideHover(keepWord: true);
    if (target == null) return;
    _hoverTimer = Timer(const Duration(milliseconds: 550), () => _showHover(offset!, e.position));
  }

  List<Diagnostic> _diagnosticsAt(int offset) => [
    for (final d in controller.currentDiagnostics)
      if (offset >= d.start && offset <= math.max(d.end, d.start + 1)) d,
  ];

  Future<void> _showHover(int offset, Offset at) async {
    final text = controller.text;
    final diagnostics = _diagnosticsAt(offset);
    Hover? hover;
    if (doc.dart && _wordAt(text, offset) != null) {
      try {
        hover = await api.hover(doc.path, text, offset);
      } catch (_) {}
    }
    if (!mounted || controller.text != text || _pointer == null) return;
    if (hover == null && diagnostics.isEmpty) return;
    final current = _offsetAt(_pointer!);
    if (current == null || (_wordAt(text, current) ?? TextRange.collapsed(current)) != _hoverWord) return;
    setState(() {
      _hover = hover;
      _hoverDiagnostics = diagnostics;
      _hoverAt = at;
    });
    _hoverPortal.show();
  }

  void _hideHover({bool keepWord = false}) {
    _hoverTimer?.cancel();
    if (!keepWord) _hoverWord = null;
    if (_hoverPortal.isShowing) {
      _hoverPortal.hide();
      if (mounted) setState(() {});
    }
  }

  void _updateLink(Offset global) {
    final offset = _offsetAt(global);
    final word = offset == null || !doc.dart ? null : _wordAt(controller.text, offset);
    if (word != controller.link) setState(() => controller.link = word);
  }

  void _onPointerDown(PointerDownEvent e) {
    _hideHover();
    if (_ctrl && e.buttons == kPrimaryButton) {
      final offset = _offsetAt(e.position);
      if (offset != null) {
        controller.link = null;
        // Let the tap place the caret first, then navigate.
        WidgetsBinding.instance.addPostFrameCallback((_) => _goToDefinition(offset));
      }
    }
  }

  // --- build ----------------------------------------------------------------------

  Offset _caretGlobal(int offset) {
    final editable = _editable();
    if (editable == null || !editable.attached) return Offset.zero;
    final rect = editable.getLocalRectForCaret(TextPosition(offset: offset.clamp(0, controller.text.length)));
    return editable.localToGlobal(rect.bottomLeft);
  }

  Widget _contextMenu(BuildContext context, EditableTextState state) {
    final offset = controller.selection.baseOffset;
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: state.contextMenuAnchors,
      buttonItems: [
        if (doc.dart)
          ContextMenuButtonItem(
            label: 'Go to definition',
            onPressed: () {
              ContextMenuController.removeAny();
              _goToDefinition(offset);
            },
          ),
        if (doc.dart && !doc.readOnly)
          ContextMenuButtonItem(
            label: 'Format',
            onPressed: () {
              ContextMenuController.removeAny();
              _format();
            },
          ),
        ...state.contextMenuButtonItems,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final lines = '\n'.allMatches(controller.text).length + 1;
    final gutterWidth = 24 + math.max(3, '$lines'.length) * _charWidth;

    final field = TextField(
      key: _fieldKey,
      controller: controller,
      focusNode: _focus,
      readOnly: doc.readOnly,
      maxLines: null,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      style: EditorTheme.base,
      strutStyle: EditorTheme.strut,
      cursorColor: EditorTheme.caret,
      cursorWidth: 2,
      autocorrect: false,
      enableSuggestions: false,
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      mouseCursor: controller.link != null ? SystemMouseCursors.click : SystemMouseCursors.text,
      decoration: const InputDecoration.collapsed(hintText: null),
      contextMenuBuilder: _contextMenu,
    );

    final content = LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(constraints.maxWidth, (_longestLine + 8) * _charWidth + 2 * _pad);
        return Scrollbar(
          controller: _vertical,
          child: Scrollbar(
            controller: _horizontal,
            notificationPredicate: (n) => n.depth == 1,
            child: SingleChildScrollView(
              controller: _vertical,
              child: SingleChildScrollView(
                controller: _horizontal,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: width,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(_pad, _pad, _pad, math.max(_pad, constraints.maxHeight / 2)),
                    child: Stack(
                      children: [
                        Positioned.fill(child: CustomPaint(painter: _CurrentLinePainter(controller))),
                        MouseRegion(
                          onHover: _onHover,
                          onExit: (_) {
                            _pointer = null;
                            _hideHover();
                            if (controller.link != null) controller.link = null;
                          },
                          child: Listener(onPointerDown: _onPointerDown, child: field),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );

    final editor = ColoredBox(
      color: EditorTheme.background,
      child: DefaultSelectionStyle(
        selectionColor: EditorTheme.selection,
        cursorColor: EditorTheme.caret,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: gutterWidth,
              child: ClipRect(child: CustomPaint(painter: _GutterPainter(_vertical, controller, lines))),
            ),
            Expanded(child: content),
          ],
        ),
      ),
    );

    return OverlayPortal(
      controller: _hoverPortal,
      overlayChildBuilder: (context) => HoverPopup(at: _hoverAt, hover: _hover, diagnostics: _hoverDiagnostics),
      child: OverlayPortal(
        controller: _completionPortal,
        overlayChildBuilder: (context) => CompletionPopup(
          at: _caretGlobal(_completionStart),
          items: _items,
          selected: _selected,
          incomplete: _incomplete,
          onTap: _accept,
          onHighlight: (i) => setState(() => _selected = i),
        ),
        child: NotificationListener<ScrollNotification>(
          onNotification: (_) {
            if (_completionPortal.isShowing) setState(() {});
            _hideHover();
            return false;
          },
          child: editor,
        ),
      ),
    );
  }
}

/// Line numbers for the visible lines only; the active line and lines with
/// problems stand out.
class _GutterPainter extends CustomPainter {
  _GutterPainter(this.scroll, this.controller, this.lines) : super(repaint: Listenable.merge([scroll, controller]));

  final ScrollController scroll;
  final CodeController controller;
  final int lines;

  @override
  void paint(Canvas canvas, Size size) {
    final offset = scroll.hasClients ? scroll.offset : 0.0;
    final text = controller.text;
    final caret = controller.selection.baseOffset.clamp(0, text.length);
    final activeLine = '\n'.allMatches(text.substring(0, caret)).length;
    final problems = <int, int>{};
    for (final d in controller.currentDiagnostics) {
      final s = problems[d.line];
      if (s == null || d.severity < s) problems[d.line] = d.severity;
    }
    final first = math.max(0, ((offset - _pad) / EditorTheme.lineExtent).floor());
    final last = math.min(lines - 1, ((offset + size.height) / EditorTheme.lineExtent).ceil());
    for (var line = first; line <= last; line++) {
      final y = _pad + line * EditorTheme.lineExtent - offset;
      final severity = problems[line];
      final color = severity != null
          ? EditorTheme.severityColor(severity)
          : (line == activeLine ? EditorTheme.gutterTextActive : EditorTheme.gutterText);
      final painter = TextPainter(
        text: TextSpan(
          text: '${line + 1}',
          style: EditorTheme.base.copyWith(color: color),
        ),
        textDirection: TextDirection.ltr,
        strutStyle: EditorTheme.strut,
      )..layout();
      painter.paint(canvas, Offset(size.width - 12 - painter.width, y));
      painter.dispose();
    }
  }

  @override
  bool shouldRepaint(_GutterPainter old) => old.lines != lines || old.controller != controller;
}

class _CurrentLinePainter extends CustomPainter {
  _CurrentLinePainter(this.controller) : super(repaint: controller);

  final CodeController controller;

  @override
  void paint(Canvas canvas, Size size) {
    final sel = controller.selection;
    if (!sel.isValid || !sel.isCollapsed) return;
    final text = controller.text;
    final line = '\n'.allMatches(text.substring(0, sel.baseOffset.clamp(0, text.length))).length;
    canvas.drawRect(
      Rect.fromLTWH(-_pad, line * EditorTheme.lineExtent, size.width + 2 * _pad, EditorTheme.lineExtent),
      Paint()..color = EditorTheme.currentLine,
    );
  }

  @override
  bool shouldRepaint(_CurrentLinePainter old) => old.controller != controller;
}
