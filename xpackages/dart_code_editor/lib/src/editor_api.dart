import 'package:local_server_client/local_server_client.dart';

const moduleName = 'dart-editor';

/// Typed calls to local_server's `dart-editor` module. Every query sends the
/// editor's current text, so unsaved edits are what gets analysed.
class EditorApi {
  EditorApi(this.client);

  final LocalServerClient client;
  ModuleClient get _m => client.module(moduleName);

  Future<OpenedFile> open(String path) async => OpenedFile(await _m.post('/open', {'path': path}));

  Future<void> close(String path) => _m.post('/close', {'path': path});

  Future<void> save(String path, String text) => _m.post('/save', {'path': path, 'text': text});

  Future<Map<String, Object?>> status() => _m.get('/status');

  /// Starts the analysis server before the first file is opened.
  Future<void> warm() => _m.post('/warm', {});

  Future<Analysis> tokens(String path, String text) async =>
      Analysis(text, await _m.post('/tokens', {'path': path, 'text': text}));

  Future<List<Diagnostic>> diagnostics(String path, String text) async {
    final res = await _m.post('/diagnostics', {'path': path, 'text': text});
    return [for (final d in res['diagnostics'] as List) Diagnostic(d as Map<String, Object?>)];
  }

  Future<CompletionList> complete(String path, String text, int offset, {String? trigger}) async =>
      CompletionList(await _m.post('/completion', {'path': path, 'text': text, 'offset': offset, 'trigger': ?trigger}));

  /// Details and extra edits (usually an import) for [item], against [text].
  Future<({String? detail, String? documentation, List<TextEdit> edits})> resolve(
    String path,
    String text,
    CompletionItem item,
  ) async {
    final res = await _m.post('/completion/resolve', {'path': path, 'text': text, 'item': item.raw});
    return (
      detail: res['detail'] as String?,
      documentation: res['documentation'] as String?,
      edits: [for (final e in res['edits'] as List) TextEdit(e as Map<String, Object?>)],
    );
  }

  Future<Hover?> hover(String path, String text, int offset) async {
    final res = await _m.post('/hover', {'path': path, 'text': text, 'offset': offset});
    return res['text'] == null ? null : Hover(res);
  }

  Future<List<Location>> definition(String path, String text, int offset) async {
    final res = await _m.post('/definition', {'path': path, 'text': text, 'offset': offset});
    return [for (final l in res['locations'] as List) Location(l as Map<String, Object?>)];
  }

  Future<String> format(String path, String text) async =>
      (await _m.post('/format', {'path': path, 'text': text}))['text'] as String;

  Future<Map<String, Object?>> tree(String path) => client.get('/api/tree', {'path': path});

  Future<List<String>> find(String query) async =>
      ((await client.get('/api/find', {'query': query}))['files'] as List).cast<String>();
}

class OpenedFile {
  OpenedFile(Map<String, Object?> j)
    : path = j['path'] as String,
      text = j['text'] as String,
      readOnly = j['readOnly'] == true,
      language = j['language'] as String? ?? '';

  final String path;
  final String text;
  final bool readOnly;
  final String language;
}

/// Semantic tokens and diagnostics computed for [text].
class Analysis {
  Analysis(this.text, Map<String, Object?> j)
    : tokens = (j['tokens'] as List).cast<int>(),
      types = (j['types'] as List? ?? const []).cast<String>(),
      modifiers = (j['modifiers'] as List? ?? const []).cast<String>(),
      diagnostics = [for (final d in j['diagnostics'] as List) Diagnostic(d as Map<String, Object?>)];

  final String text;

  /// Flat `[offset, length, type, modifierBits]` quadruples.
  final List<int> tokens;
  final List<String> types;
  final List<String> modifiers;
  final List<Diagnostic> diagnostics;
}

class Diagnostic {
  Diagnostic(Map<String, Object?> j)
    : start = j['start'] as int,
      end = j['end'] as int,
      line = j['line'] as int,
      severity = j['severity'] as int? ?? 1,
      message = '${j['message']}',
      code = j['code']?.toString();

  final int start;
  final int end;
  final int line;

  /// 1 error, 2 warning, 3 info, 4 hint.
  final int severity;
  final String message;
  final String? code;
}

class CompletionList {
  CompletionList(Map<String, Object?> j)
    : items = [for (final i in j['items'] as List) CompletionItem(i as Map<String, Object?>)],
      incomplete = j['incomplete'] == true;

  final List<CompletionItem> items;

  /// The server stopped early; asking again (after more typing) finds more.
  final bool incomplete;
}

class CompletionItem {
  CompletionItem(Map<String, Object?> j)
    : label = j['label'] as String,
      kind = j['kind'] as int? ?? 0,
      detail = j['detail'] as String?,
      filterText = j['filterText'] as String? ?? j['label'] as String,
      insertText = j['insertText'] as String? ?? j['label'] as String,
      import = j['import'] as String?,
      deprecated = j['deprecated'] == true,
      raw = j['raw'];

  final String label;

  /// LSP CompletionItemKind (2 method, 3 function, 5 field, 6 variable,
  /// 7 class, 10 property, 13 enum, 14 keyword, 20 enumMember, ...).
  final int kind;
  final String? detail;
  final String filterText;
  final String insertText;

  /// Library that gets imported when this item is accepted.
  final String? import;
  final bool deprecated;
  final Object? raw;
}

class TextEdit {
  TextEdit(Map<String, Object?> j) : start = j['start'] as int, end = j['end'] as int, text = j['text'] as String;

  final int start;
  final int end;
  final String text;
}

class Hover {
  Hover(Map<String, Object?> j) : text = j['text'] as String, start = j['start'] as int?, end = j['end'] as int?;

  /// Markdown: a ```dart block with the signature, then docs.
  final String text;
  final int? start;
  final int? end;
}

class Location {
  Location(Map<String, Object?> j)
    : path = j['path'] as String,
      external = j['external'] == true,
      line = j['line'] as int,
      character = j['character'] as int;

  /// Project-relative, or absolute for SDK / pub files (read-only).
  final String path;
  final bool external;
  final int line;
  final int character;
}

/// 0 exact prefix, 1 prefix ignoring case, 2 camel-case humps ("SB" →
/// StreamBuilder), 3 contains, 4 anything else. Same ranking as the server,
/// so the list can be re-filtered locally while typing.
int matchClass(String prefix, String candidate) {
  if (prefix.isEmpty || candidate.startsWith(prefix)) return 0;
  final lower = candidate.toLowerCase(), p = prefix.toLowerCase();
  if (lower.startsWith(p)) return 1;
  final humps = candidate.replaceAll(RegExp(r'[^A-Z_]'), '').toLowerCase();
  if (humps.startsWith(p)) return 2;
  if (lower.contains(p)) return 3;
  return 4;
}
