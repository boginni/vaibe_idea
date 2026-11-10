import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'http.dart';
import 'module.dart';
import 'project.dart';

/// Folders that are noise when browsing (build output, caches, VCS).
const _noise = {'.git', '.dart_tool', 'build', '.idea', '.gradle', '.cxx', 'Pods', '.symlinks', 'node_modules'};

bool _hidden(String name) => name.startsWith('.') || _noise.contains(name);

/// Read-only file browsing plus "open in IDE". Independent of every module.
///
/// - `GET  /api/tree?path=`        one folder's entries (lazy tree)
/// - `GET  /api/read?path=`        a text file as JSON (`binary: true` otherwise)
/// - `GET  /api/find?query=`       files whose path contains the query
/// - `POST /api/open-in-ide {path, line}`  runs the `--ide` command
void registerFileRoutes(Router router, ServerContext context) {
  router.get('/api/tree', (Request req) {
    final project = context.projectOf(req);
    final rel = req.url.queryParameters['path'] ?? '';
    final dir = project.dir(rel.isEmpty ? '.' : rel);
    if (!dir.existsSync()) throw BadRequest('Folder not found: $rel');
    final entries = [
      for (final e in dir.listSync(followLinks: false))
        if (e is File || e is Directory)
          {
            'name': p.basename(e.path),
            'path': project.relative(e.path),
            'type': e is Directory ? 'dir' : 'file',
            'hidden': _hidden(p.basename(e.path)),
            if (e is File) 'size': e.lengthSync(),
          },
    ]..sort((a, b) => a['type'] != b['type']
        ? (a['type'] == 'dir' ? -1 : 1)
        : '${a['name']}'.toLowerCase().compareTo('${b['name']}'.toLowerCase()));
    return jsonResponse({'path': rel, 'entries': entries});
  });

  router.get('/api/read', (Request req) {
    final project = context.projectOf(req);
    final rel = req.url.queryParameters['path'] ?? '';
    final file = project.file(rel);
    if (!file.existsSync()) throw BadRequest('File not found: $rel');
    final size = file.lengthSync();
    final base = {'path': rel, 'size': size, 'modified': file.lastModifiedSync().toIso8601String()};
    if (size > 2 * 1024 * 1024) return jsonResponse({...base, 'binary': true, 'tooLarge': true});
    final bytes = file.readAsBytesSync();
    if (bytes.contains(0)) return jsonResponse({...base, 'binary': true});
    try {
      return jsonResponse({...base, 'binary': false, 'text': utf8.decode(bytes)});
    } on FormatException {
      return jsonResponse({...base, 'binary': true});
    }
  });

  router.get('/api/find', (Request req) {
    final project = context.projectOf(req);
    final query = (req.url.queryParameters['query'] ?? '').toLowerCase().trim();
    if (query.isEmpty) return jsonResponse({'files': const [], 'truncated': false});
    final found = <String>[];
    var truncated = false;
    void walk(Directory dir) {
      for (final e in dir.listSync(followLinks: false)) {
        if (truncated) return;
        final name = p.basename(e.path);
        if (_hidden(name)) continue;
        if (e is Directory) {
          walk(e);
        } else if (e is File) {
          final rel = project.relative(e.path);
          if (rel.toLowerCase().contains(query)) {
            found.add(rel);
            if (found.length >= 200) truncated = true;
          }
        }
      }
    }

    walk(Directory(project.root));
    // Shorter paths and file-name matches first.
    found.sort((a, b) {
      final an = p.basename(a).toLowerCase().contains(query) ? 0 : 1;
      final bn = p.basename(b).toLowerCase().contains(query) ? 0 : 1;
      return an != bn ? an - bn : a.length - b.length;
    });
    return jsonResponse({'files': found, 'truncated': truncated});
  });

  router.post('/api/open-in-ide', (Request req) async {
    final body = await readJsonBody(req);
    final project = context.projectOf(req, body);
    final rel = body['path'] as String? ?? '';
    final full = project.resolve(rel);
    if (!File(full).existsSync()) throw BadRequest('File not found: $rel');
    final line = (body['line'] as num?)?.toInt() ?? 1;
    final args = context.ideCommand
        .trim()
        .split(RegExp(r'\s+'))
        .map((a) => a.replaceAll('{file}', full).replaceAll('{line}', '$line'))
        .toList();
    try {
      // Detached: the launcher hands the file to the running IDE and exits,
      // or becomes the IDE itself; either way the server doesn't wait.
      await Process.start(args.first, args.skip(1).toList(),
          workingDirectory: project.root, mode: ProcessStartMode.detached);
    } on ProcessException catch (e) {
      throw BadRequest('Could not run "${args.first}" (${e.message}). '
          'Start the server with --ide "<command> {file}:{line}" to use another editor.');
    }
    return jsonResponse({'command': args.join(' ')});
  });
}
