import 'dart:io';

import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'lsp.dart';

/// An editor backend: the Dart analysis server (`dart language-server`, the
/// same engine IDEs use) for colors, completion, hover, go to definition,
/// errors and formatting. Used by xpackages/dart_code_editor. Independent of
/// the `dart-code` module.
///
/// The editor sends its current text with every query, so unsaved edits are
/// analysed. Offsets are UTF-16 indexes into that text (Dart string indexes).
/// Files inside the project are editable; files outside it (SDK, pub cache)
/// can be opened read-only, and only after a definition pointed to them.
class DartEditorModule implements ServerModule {
  /// Files outside a project that a definition led to (absolute paths).
  final _external = <String>{};

  @override
  String get name => 'dart-editor';

  @override
  String get description => 'Code editor backend over the Dart language server.';

  @override
  void register(Router router, ServerContext context) {
    ({Project project, String full, bool external}) target(Request req, Map<String, Object?> body) {
      final project = context.projectOf(req, body);
      final path = body['path'] as String? ?? '';
      if (p.isAbsolute(path) && !p.isWithin(project.root, path)) {
        final full = p.normalize(path);
        if (!_external.contains(full)) throw BadRequest('Not an openable file: $path');
        return (project: project, full: full, external: true);
      }
      return (project: project, full: project.resolve(path), external: false);
    }

    String pathOut(Project project, String full) => p.isWithin(project.root, full) ? project.relative(full) : full;

    bool isDart(String full) => full.endsWith('.dart');

    /// Starts the language server and syncs the editor's text.
    Future<(LspSession, _Lines)?> synced(Request req, Map<String, Object?> body) async {
      final t = target(req, body);
      if (!isDart(t.full)) return null;
      final session = await LspSession.of(t.project.root);
      final text = body['text'] as String? ?? File(t.full).readAsStringSync();
      session.sync(t.full, text);
      return (session, _Lines(text));
    }

    Map<String, Object?> position(_Lines lines, Map<String, Object?> body) =>
        lines.position((body['offset'] as num?)?.toInt() ?? 0);

    router.get('/status', (Request req) {
      final project = context.projectOf(req);
      if (!LspSession.isRunning(project.root)) return jsonResponse({'running': false});
      return LspSession.of(project.root).then((s) {
        var errors = 0, warnings = 0, infos = 0;
        final files = <String>[];
        for (final MapEntry(:key, :value) in s.diagnostics.entries) {
          final e = value.where((d) => d['severity'] == 1).length;
          errors += e;
          warnings += value.where((d) => d['severity'] == 2).length;
          infos += value.where((d) => (d['severity'] as int? ?? 3) >= 3).length;
          if (e > 0) files.add(pathOut(project, key));
        }
        return jsonResponse({
          'running': true,
          'analyzing': s.analyzing,
          'progress': s.progressTitle,
          'errors': errors,
          'warnings': warnings,
          'infos': infos,
          'filesWithErrors': files..sort(),
          'open': [for (final d in s.openDocuments) pathOut(project, d)],
        });
      });
    });

    /// Reads a file for editing and opens it in the language server.
    router.post('/open', (Request req) async {
      final body = await readJsonBody(req);
      final t = target(req, body);
      final file = File(t.full);
      if (!file.existsSync()) throw BadRequest('File not found: ${body['path']}');
      if (file.lengthSync() > 2 * 1024 * 1024) throw BadRequest('File too large to edit');
      final text = file.readAsStringSync();
      if (isDart(t.full)) (await LspSession.of(t.project.root)).sync(t.full, text);
      return jsonResponse({
        'path': pathOut(t.project, t.full),
        'text': text,
        'readOnly': t.external,
        'language': isDart(t.full) ? 'dart' : p.extension(t.full).replaceFirst('.', ''),
      });
    });

    router.post('/close', (Request req) async {
      final body = await readJsonBody(req);
      final t = target(req, body);
      if (LspSession.isRunning(t.project.root)) (await LspSession.of(t.project.root)).close(t.full);
      return jsonResponse({'closed': true});
    });

    router.post('/save', (Request req) async {
      final body = await readJsonBody(req);
      final t = target(req, body);
      if (t.external) throw BadRequest('Files outside the project are read-only');
      final text = body['text'] as String? ?? (throw BadRequest('Missing "text"'));
      File(t.full).writeAsStringSync(text);
      if (isDart(t.full) && LspSession.isRunning(t.project.root)) {
        (await LspSession.of(t.project.root))
          ..sync(t.full, text)
          ..saved(t.full);
      }
      return jsonResponse({'saved': true, 'path': pathOut(t.project, t.full)});
    });

    /// Semantic tokens (what each identifier is) plus the file's diagnostics.
    router.post('/tokens', (Request req) async {
      final body = await readJsonBody(req);
      final s = await synced(req, body);
      if (s == null) return jsonResponse({'tokens': const [], 'diagnostics': const []});
      final (session, lines) = s;
      final full = target(req, body).full;
      final result = await session.request('textDocument/semanticTokens/full', {
        'textDocument': {'uri': session.uriOf(full)},
      }) as Map?;
      // LSP encodes [deltaLine, deltaStart, length, type, modifiers] relative
      // to the previous token; flatten to [offset, length, type, modifiers].
      final data = (result?['data'] as List? ?? const []).cast<int>();
      final tokens = <int>[];
      var line = 0, char = 0;
      for (var i = 0; i + 4 < data.length; i += 5) {
        line += data[i];
        char = data[i] == 0 ? char + data[i + 1] : data[i + 1];
        tokens.addAll([lines.offset(line, char), data[i + 2], data[i + 3], data[i + 4]]);
      }
      return jsonResponse({
        'tokens': tokens,
        'types': session.tokenTypes,
        'modifiers': session.tokenModifiers,
        'diagnostics': _diagnostics(session, full, lines),
        'analyzing': session.analyzing,
      });
    });

    router.post('/diagnostics', (Request req) async {
      final body = await readJsonBody(req);
      final s = await synced(req, body);
      if (s == null) return jsonResponse({'diagnostics': const []});
      final (session, lines) = s;
      return jsonResponse({
        'diagnostics': _diagnostics(session, target(req, body).full, lines),
        'analyzing': session.analyzing,
      });
    });

    router.post('/completion', (Request req) async {
      final body = await readJsonBody(req);
      final s = await synced(req, body);
      if (s == null) return jsonResponse({'items': const []});
      final (session, lines) = s;
      final full = target(req, body).full;
      final result = await session.request('textDocument/completion', {
        'textDocument': {'uri': session.uriOf(full)},
        'position': position(lines, body),
        'context': {'triggerKind': body['trigger'] == null ? 1 : 2, 'triggerCharacter': ?body['trigger']},
      });
      final raw = switch (result) {
        final List l => l,
        final Map m => m['items'] as List? ?? const [],
        _ => const [],
      };
      // Dart matches fuzzily ("Str" finds AdaptiveTextSelectionToolbar), so
      // rank by how well the typed prefix matches, then its relevance, then
      // shorter names (Dart often ties: Uuid vs UuidV8, String vs StringBuffer).
      final offset = (body['offset'] as num?)?.toInt() ?? 0;
      final items = [for (final i in raw) (i as Map).cast<String, Object?>()];
      String prefixOf(Map<String, Object?> i) {
        final range = ((i['textEdit'] as Map?)?['range'] ?? (i['textEdit'] as Map?)?['insert']) as Map?;
        final start = range == null ? offset : lines.offsetOf(range['start'] as Map);
        return start < offset ? lines.text.substring(start, offset) : '';
      }

      String? importOf(Map<String, Object?> i) => ((i['data'] as Map?)?['importUris'] as List?)?.firstOrNull as String?;

      // The same name re-exported by several libraries: keep one, preferring
      // no import, then the package's main library (package:uuid/uuid.dart).
      int importRank(Map<String, Object?> i) {
        final uri = importOf(i);
        if (uri == null) return 0;
        final m = RegExp(r'^package:([^/]+)/(.+)\.dart$').firstMatch(uri);
        return m != null && m[1] == m[2] ? 1 : 2 + uri.length;
      }

      final unique = <String, Map<String, Object?>>{};
      for (final i in items) {
        final key = '${i['label']}|${i['kind']}';
        final kept = unique[key];
        if (kept == null || importRank(i) < importRank(kept)) unique[key] = i;
      }

      final prefix = items.isEmpty ? '' : prefixOf(items.first);
      final ranked =
          [
            for (final i in unique.values)
              (
                item: i,
                name: '${i['filterText'] ?? i['label']}',
                match: matchClass(prefix, '${i['filterText'] ?? i['label']}'),
                sort: int.tryParse('${i['sortText']}') ?? 999999,
              ),
          ]..sort((a, b) {
            if (a.match != b.match) return a.match.compareTo(b.match);
            if (a.sort != b.sort) return a.sort.compareTo(b.sort);
            if (a.name.length != b.name.length) return a.name.length.compareTo(b.name.length);
            return a.name.compareTo(b.name);
          });

      Map<String, Object?> out(Map<String, Object?> i) {
        final edit = i['textEdit'] as Map?;
        return {
          'label': i['label'],
          'kind': i['kind'],
          'detail': i['detail'] ?? (i['labelDetails'] as Map?)?['detail'],
          // Set when accepting it adds an import (the edit comes from /completion/resolve).
          'import': importOf(i),
          'filterText': i['filterText'] ?? i['label'],
          'insertText': edit?['newText'] ?? i['insertText'] ?? i['label'],
          'deprecated': (i['tags'] as List?)?.contains(1) ?? false,
          // Sent back to /completion/resolve: what Dart needs to find the item.
          'raw': {'label': i['label'], 'kind': i['kind'], 'data': ?i['data'], 'textEdit': ?i['textEdit']},
        };
      }

      const max = 200;
      return jsonResponse({
        'items': [for (final r in ranked.take(max)) out(r.item)],
        // More would come with more typing (Dart stops at a time budget, and
        // only the best [max] are sent).
        'incomplete': (result is Map && result['isIncomplete'] == true) || ranked.length > max,
      });
    });

    /// Details for one completion item, including the import it may need.
    router.post('/completion/resolve', (Request req) async {
      final body = await readJsonBody(req);
      final s = await synced(req, body);
      if (s == null) return jsonResponse({'edits': const []});
      final (session, lines) = s;
      final item = await session.request('completionItem/resolve', body['item']) as Map;
      final doc = item['documentation'];
      return jsonResponse({
        'detail': item['detail'],
        'documentation': doc is Map ? doc['value'] : doc,
        'edits': [for (final e in item['additionalTextEdits'] as List? ?? const []) lines.edit(e as Map)],
      });
    });

    router.post('/hover', (Request req) async {
      final body = await readJsonBody(req);
      final s = await synced(req, body);
      if (s == null) return jsonResponse({'text': null});
      final (session, lines) = s;
      final result = await session.request('textDocument/hover', {
        'textDocument': {'uri': session.uriOf(target(req, body).full)},
        'position': position(lines, body),
      }) as Map?;
      final contents = result?['contents'];
      final text = switch (contents) {
        final Map m => m['value'],
        final List l => l.map((e) => e is Map ? e['value'] : e).join('\n\n'),
        final String s => s,
        _ => null,
      };
      final range = result?['range'] as Map?;
      return jsonResponse({
        'text': text,
        if (range != null) ...{
          'start': lines.offsetOf(range['start'] as Map),
          'end': lines.offsetOf(range['end'] as Map),
        },
      });
    });

    router.post('/definition', (Request req) async {
      final body = await readJsonBody(req);
      final s = await synced(req, body);
      if (s == null) return jsonResponse({'locations': const []});
      final (session, lines) = s;
      final project = context.projectOf(req, body);
      final result = await session.request('textDocument/definition', {
        'textDocument': {'uri': session.uriOf(target(req, body).full)},
        'position': position(lines, body),
      });
      final raw = switch (result) {
        final List l => l,
        final Map m => [m],
        _ => const [],
      };
      final locations = <Map<String, Object?>>[];
      for (final l in raw.cast<Map>()) {
        final uri = Uri.parse((l['uri'] ?? l['targetUri']) as String);
        if (uri.scheme != 'file') continue;
        final full = p.normalize(uri.toFilePath());
        final range = (l['range'] ?? l['targetSelectionRange']) as Map;
        final external = !p.isWithin(project.root, full);
        if (external) _external.add(full);
        locations.add({
          'path': pathOut(project, full),
          'external': external,
          'line': (range['start'] as Map)['line'],
          'character': (range['start'] as Map)['character'],
        });
      }
      return jsonResponse({'locations': locations});
    });

    /// `dart format` through the language server; returns the whole new text.
    router.post('/format', (Request req) async {
      final body = await readJsonBody(req);
      final s = await synced(req, body);
      final text = body['text'] as String? ?? '';
      if (s == null) return jsonResponse({'text': text});
      final (session, lines) = s;
      final result = await session.request('textDocument/formatting', {
        'textDocument': {'uri': session.uriOf(target(req, body).full)},
        'options': {'tabSize': 2, 'insertSpaces': true},
      }) as List?;
      final edits = [for (final e in result ?? const []) lines.edit(e as Map)]
        ..sort((a, b) => (b['start'] as int).compareTo(a['start'] as int));
      var out = text;
      for (final e in edits) {
        out = out.replaceRange(e['start'] as int, e['end'] as int, e['text'] as String);
      }
      return jsonResponse({'text': out});
    });

    /// Starts the language server ahead of the first file (indexing for
    /// completions from not-yet-imported libraries takes a few seconds).
    router.post('/warm', (Request req) async {
      final body = await readJsonBody(req);
      await LspSession.of(context.projectOf(req, body).root);
      return jsonResponse({'running': true});
    });

    /// Stops the language server (it starts again on the next request).
    router.post('/stop', (Request req) async {
      final body = await readJsonBody(req);
      await LspSession.stop(context.projectOf(req, body).root);
      return jsonResponse({'running': false});
    });
  }

  List<Map<String, Object?>> _diagnostics(LspSession session, String full, _Lines lines) => [
    for (final d in session.diagnostics[full] ?? const <Map<String, Object?>>[])
      {
        'start': lines.offsetOf((d['range'] as Map)['start'] as Map),
        'end': lines.offsetOf((d['range'] as Map)['end'] as Map),
        'line': ((d['range'] as Map)['start'] as Map)['line'],
        'severity': d['severity'] ?? 1,
        'message': d['message'],
        'code': d['code'],
      },
  ];
}

/// 0 exact prefix, 1 prefix ignoring case, 2 camel-case humps ("SB" →
/// StreamBuilder), 3 contains, 4 anything else the server sent.
int matchClass(String prefix, String candidate) {
  if (prefix.isEmpty || candidate.startsWith(prefix)) return 0;
  final lower = candidate.toLowerCase(), p = prefix.toLowerCase();
  if (lower.startsWith(p)) return 1;
  final humps = candidate.replaceAll(RegExp(r'[^A-Z_]'), '').toLowerCase();
  if (humps.startsWith(p)) return 2;
  if (lower.contains(p)) return 3;
  return 4;
}

/// Converts between LSP line/character positions and offsets in one text.
class _Lines {
  _Lines(this.text) {
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 10) _starts.add(i + 1);
    }
  }

  final String text;
  final _starts = [0];

  int offset(int line, int character) {
    if (line >= _starts.length) return text.length;
    final end = line + 1 < _starts.length ? _starts[line + 1] - 1 : text.length;
    return (_starts[line] + character).clamp(_starts[line], end);
  }

  int offsetOf(Map position) => offset(position['line'] as int, position['character'] as int);

  Map<String, Object?> position(int offset) {
    offset = offset.clamp(0, text.length);
    var lo = 0, hi = _starts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      _starts[mid] <= offset ? lo = mid : hi = mid - 1;
    }
    return {'line': lo, 'character': offset - _starts[lo]};
  }

  Map<String, Object?> edit(Map e) => {
    'start': offsetOf((e['range'] as Map)['start'] as Map),
    'end': offsetOf((e['range'] as Map)['end'] as Map),
    'text': e['newText'],
  };
}
