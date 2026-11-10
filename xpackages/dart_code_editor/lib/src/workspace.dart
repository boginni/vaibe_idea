import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:local_server_client/local_server_client.dart';

import 'editor/code_controller.dart';
import 'editor_api.dart';

/// One open file.
class Document extends ChangeNotifier {
  Document(this.api, OpenedFile file)
    : path = file.path,
      readOnly = file.readOnly,
      dart = file.language == 'dart',
      _savedText = file.text,
      controller = CodeController(text: file.text, dart: file.language == 'dart') {
    controller.addListener(_onChanged);
    _lastText = file.text;
    if (dart) _analyze();
  }

  final EditorApi api;
  final String path;
  final bool readOnly;
  final bool dart;
  final CodeController controller;

  String _savedText;
  String _lastText = '';
  Timer? _debounce;
  final _diagnosticTimers = <Timer>[];
  bool analyzing = false;

  /// Where the editor should scroll to once it lays out (set by navigation).
  int? pendingReveal;

  String get name => path.split('/').last;
  bool get dirty => controller.text != _savedText;

  void _onChanged() {
    if (controller.text == _lastText) return;
    final wasDirty = _lastText != _savedText;
    _lastText = controller.text;
    if (wasDirty != dirty) notifyListeners();
    if (!dart) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _analyze);
  }

  /// Semantic tokens now; diagnostics are published a bit after analysis, so
  /// they are asked again shortly after.
  Future<void> _analyze() async {
    final text = controller.text;
    analyzing = true;
    notifyListeners();
    try {
      final analysis = await api.tokens(path, text);
      if (_disposed) return;
      controller.analysis = analysis;
      for (final t in _diagnosticTimers) {
        t.cancel();
      }
      _diagnosticTimers
        ..clear()
        ..addAll([
          for (final ms in const [600, 1800, 4000]) Timer(Duration(milliseconds: ms), () => _refreshDiagnostics(text)),
        ]);
    } catch (e) {
      debugPrint('analysis failed: $e');
    } finally {
      analyzing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _refreshDiagnostics(String text) async {
    if (_disposed || controller.text != text) return;
    try {
      final d = await api.diagnostics(path, text);
      if (!_disposed) controller.setDiagnostics(text, d);
    } catch (_) {}
  }

  Future<void> save() async {
    if (readOnly) return;
    final text = controller.text;
    await api.save(path, text);
    _savedText = text;
    notifyListeners();
  }

  Future<void> format() async {
    if (!dart || readOnly) return;
    final text = controller.text;
    final formatted = await api.format(path, text);
    if (formatted == text || controller.text != text) return;
    // Keep the caret on the same line/column as best we can.
    final caret = controller.selection.baseOffset.clamp(0, text.length);
    final before = text.substring(0, caret);
    final line = '\n'.allMatches(before).length;
    final column = caret - (before.lastIndexOf('\n') + 1);
    controller.value = TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: offsetAt(formatted, line, column)),
    );
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    for (final t in _diagnosticTimers) {
      t.cancel();
    }
    controller.dispose();
    super.dispose();
  }
}

/// Offset of [line]/[column] in [text], clamped to the line.
int offsetAt(String text, int line, int column) {
  var offset = 0;
  for (var l = 0; l < line; l++) {
    final next = text.indexOf('\n', offset);
    if (next < 0) return text.length;
    offset = next + 1;
  }
  var end = text.indexOf('\n', offset);
  if (end < 0) end = text.length;
  return (offset + column).clamp(offset, end);
}

/// Open documents, the active one, navigation history and server status.
class Workspace extends ChangeNotifier {
  Workspace(String serverUrl) : api = EditorApi(LocalServerClient(serverUrl));

  EditorApi api;
  ServerInfo? info;
  String? error;
  Map<String, Object?> status = const {};

  final documents = <Document>[];
  Document? active;

  final _back = <({String path, int offset})>[];
  final _forward = <({String path, int offset})>[];
  bool get canGoBack => _back.isNotEmpty;
  bool get canGoForward => _forward.isNotEmpty;

  Timer? _statusTimer;

  Future<void> connect(String serverUrl, {String? project}) async {
    try {
      error = null;
      api = EditorApi(LocalServerClient(serverUrl));
      final i = await api.client.info();
      i.requireModule(moduleName);
      api.client.project = project ?? i.defaultProject;
      info = i;
      unawaited(api.warm().catchError((Object e) => debugPrint('warm failed: $e')));
      _statusTimer?.cancel();
      _statusTimer = Timer.periodic(const Duration(seconds: 3), (_) => _pollStatus());
    } catch (e) {
      error = '$e';
    }
    notifyListeners();
  }

  Future<void> _pollStatus() async {
    try {
      status = await api.status();
      notifyListeners();
    } catch (_) {}
  }

  void report(Object e) {
    error = '$e';
    notifyListeners();
  }

  void clearError() {
    error = null;
    notifyListeners();
  }

  /// Opens (or switches to) [path] and optionally reveals a position.
  Future<Document?> open(String path, {int? line, int? character, int? offset, bool record = true}) async {
    try {
      final from = active;
      var doc = documents.where((d) => d.path == path).firstOrNull;
      if (doc == null) {
        doc = Document(api, await api.open(path))..addListener(notifyListeners);
        documents.add(doc);
      }
      if (record && from != null) {
        _back.add((path: from.path, offset: from.controller.selection.baseOffset));
        _forward.clear();
      }
      final target = offset ?? (line != null ? offsetAt(doc.controller.text, line, character ?? 0) : null);
      if (target != null) {
        doc.controller.selection = TextSelection.collapsed(offset: target.clamp(0, doc.controller.text.length));
        doc.pendingReveal = target;
      }
      active = doc;
      error = null;
      notifyListeners();
      return doc;
    } catch (e) {
      report(e);
      return null;
    }
  }

  /// Jumps within the active document, recording history.
  void jump(int offset) {
    final doc = active;
    if (doc == null) return;
    _back.add((path: doc.path, offset: doc.controller.selection.baseOffset));
    _forward.clear();
    doc.controller.selection = TextSelection.collapsed(offset: offset);
    doc.pendingReveal = offset;
    notifyListeners();
  }

  Future<void> goBack() => _travel(_back, _forward);
  Future<void> goForward() => _travel(_forward, _back);

  Future<void> _travel(List<({String path, int offset})> from, List<({String path, int offset})> to) async {
    if (from.isEmpty) return;
    final target = from.removeLast();
    if (active case final a?) to.add((path: a.path, offset: a.controller.selection.baseOffset));
    await open(target.path, offset: target.offset, record: false);
  }

  void activate(Document doc) {
    active = doc;
    notifyListeners();
  }

  Future<void> close(Document doc) async {
    final index = documents.indexOf(doc);
    documents.remove(doc);
    if (active == doc) active = documents.isEmpty ? null : documents[index.clamp(0, documents.length - 1)];
    notifyListeners();
    unawaited(api.close(doc.path).catchError((_) {}));
    doc.dispose();
  }

  Future<void> saveAll() async {
    for (final d in documents.where((d) => d.dirty)) {
      await d.save();
    }
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    super.dispose();
  }
}
