import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// A `dart language-server` process for one project, spoken to over stdio
/// (LSP: `Content-Length` framed JSON-RPC). Documents are kept as in-memory
/// overlays: nothing is written to disk here.
class LspSession {
  /// `LSP_DEBUG=1` prints every message the language server sends.
  static final _debug = Platform.environment['LSP_DEBUG'] != null;

  LspSession._(this.root, this._process) {
    _process.stdout.listen(_onBytes, onDone: () => _closed = true);
    _process.stderr.transform(utf8.decoder).listen((s) => stderr.write('[dart-editor lsp] $s'));
    _process.exitCode.then((code) {
      _closed = true;
      for (final c in _pending.values) {
        if (!c.isCompleted) c.completeError(StateError('language server exited ($code)'));
      }
      _pending.clear();
    });
  }

  static final _sessions = <String, Future<LspSession>>{};

  /// The running session for [root], started on first use.
  static Future<LspSession> of(String root) {
    final existing = _sessions[root];
    if (existing != null) return existing;
    final started = _start(root);
    _sessions[root] = started;
    started.then(
      (s) => s._process.exitCode.then((_) {
        if (_sessions[root] == started) _sessions.remove(root);
      }),
      onError: (Object _) {
        if (_sessions[root] == started) _sessions.remove(root);
      },
    );
    return started;
  }

  static bool isRunning(String root) => _sessions.containsKey(root);

  static Future<void> stop(String root) async {
    final s = await _sessions.remove(root);
    s?._process.kill();
  }

  static Future<LspSession> _start(String root) async {
    // Same SDK as the one running this server.
    final process = await Process.start(Platform.resolvedExecutable, [
      'language-server',
      '--protocol=lsp',
      '--client-id=local_server',
      '--client-version=0.1.0',
    ], workingDirectory: root);
    final session = LspSession._(root, process);
    final init = await session.request('initialize', {
      'processId': pid,
      'rootUri': Uri.directory(root).toString(),
      'workspaceFolders': [
        {'uri': Uri.directory(root).toString(), 'name': p.basename(root)},
      ],
      'initializationOptions': {
        'suggestFromUnimportedLibraries': true,
        'closingLabels': false,
        'outline': false,
        'flutterOutline': false,
      },
      'capabilities': {
        'workspace': {
          'configuration': true,
          'workspaceFolders': true,
          'applyEdit': true,
          'workspaceEdit': {'documentChanges': true},
        },
        'window': {'workDoneProgress': true},
        'textDocument': {
          'synchronization': {'didSave': true, 'dynamicRegistration': false},
          'completion': {
            'completionItem': {
              'snippetSupport': false,
              'documentationFormat': ['plaintext', 'markdown'],
              'resolveSupport': {
                'properties': ['documentation', 'detail', 'additionalTextEdits'],
              },
            },
            'completionItemKind': {'valueSet': List.generate(25, (i) => i + 1)},
          },
          'hover': {
            'contentFormat': ['markdown', 'plaintext'],
          },
          'definition': {'linkSupport': false},
          'formatting': {'dynamicRegistration': false},
          'publishDiagnostics': {'relatedInformation': false},
          'semanticTokens': {
            'dynamicRegistration': false,
            'requests': {'full': true},
            'tokenTypes': const <String>[],
            'tokenModifiers': const <String>[],
            'formats': ['relative'],
          },
        },
      },
    });
    final legend = ((init as Map)['capabilities'] as Map)['semanticTokensProvider']?['legend'] as Map?;
    session
      ..tokenTypes = [for (final t in legend?['tokenTypes'] as List? ?? const []) '$t']
      ..tokenModifiers = [for (final t in legend?['tokenModifiers'] as List? ?? const []) '$t'];
    session.notify('initialized', {});
    return session;
  }

  /// Answer to `workspace/configuration` (the `dart.*` settings).
  static const _configuration = {'suggestFromUnimportedLibraries': true, 'completeFunctionCalls': false};

  final String root;
  final Process _process;
  bool _closed = false;
  int _nextId = 1;
  final _pending = <int, Completer<Object?>>{};

  List<String> tokenTypes = const [];
  List<String> tokenModifiers = const [];

  /// Latest `publishDiagnostics` per file path (absolute).
  final diagnostics = <String, List<Map<String, Object?>>>{};

  /// Work-done progress tokens currently running (e.g. "Analyzing…").
  final _progress = <Object, String>{};
  bool get analyzing => _progress.isNotEmpty;
  String? get progressTitle => _progress.values.firstOrNull;

  /// Open documents: absolute path → (version, text).
  final _docs = <String, ({int version, String text})>{};

  Iterable<String> get openDocuments => _docs.keys;

  // --- documents ------------------------------------------------------------

  String uriOf(String path) => Uri.file(path).toString();

  /// Opens [path] with [text], or sends the new text if it changed since the
  /// last call. Every query goes through this, so the server always analyses
  /// what the editor shows.
  void sync(String path, String text) {
    final doc = _docs[path];
    if (doc == null) {
      _docs[path] = (version: 1, text: text);
      notify('textDocument/didOpen', {
        'textDocument': {'uri': uriOf(path), 'languageId': 'dart', 'version': 1, 'text': text},
      });
    } else if (doc.text != text) {
      final version = doc.version + 1;
      _docs[path] = (version: version, text: text);
      notify('textDocument/didChange', {
        'textDocument': {'uri': uriOf(path), 'version': version},
        'contentChanges': [
          {'text': text},
        ],
      });
    }
  }

  void close(String path) {
    if (_docs.remove(path) == null) return;
    notify('textDocument/didClose', {
      'textDocument': {'uri': uriOf(path)},
    });
  }

  void saved(String path) => notify('textDocument/didSave', {
    'textDocument': {'uri': uriOf(path)},
  });

  // --- JSON-RPC -------------------------------------------------------------

  Future<Object?> request(String method, Object? params, {Duration timeout = const Duration(seconds: 60)}) {
    if (_closed) return Future.error(StateError('language server is not running'));
    final id = _nextId++;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    _send({'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params});
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        notify(r'$/cancelRequest', {'id': id});
        throw TimeoutException('$method took longer than ${timeout.inSeconds}s');
      },
    );
  }

  void notify(String method, Object? params) {
    if (_closed) return;
    _send({'jsonrpc': '2.0', 'method': method, 'params': params});
  }

  void _send(Map<String, Object?> message) {
    final body = utf8.encode(jsonEncode(message));
    _process.stdin
      ..add(ascii.encode('Content-Length: ${body.length}\r\n\r\n'))
      ..add(body);
  }

  final _buffer = BytesBuilder(copy: false);

  void _onBytes(List<int> chunk) {
    _buffer.add(chunk);
    var bytes = _buffer.takeBytes();
    while (true) {
      final headerEnd = _indexOf(bytes, const [13, 10, 13, 10]);
      if (headerEnd < 0) break;
      final header = ascii.decode(bytes.sublist(0, headerEnd));
      final length = int.parse(RegExp(r'Content-Length:\s*(\d+)', caseSensitive: false).firstMatch(header)!.group(1)!);
      final start = headerEnd + 4;
      if (bytes.length < start + length) break;
      _onMessage(jsonDecode(utf8.decode(bytes.sublist(start, start + length))) as Map<String, Object?>);
      bytes = bytes.sublist(start + length);
    }
    _buffer.add(bytes);
  }

  static int _indexOf(List<int> bytes, List<int> pattern) {
    outer:
    for (var i = 0; i <= bytes.length - pattern.length; i++) {
      for (var j = 0; j < pattern.length; j++) {
        if (bytes[i + j] != pattern[j]) continue outer;
      }
      return i;
    }
    return -1;
  }

  void _onMessage(Map<String, Object?> m) {
    final id = m['id'];
    final method = m['method'] as String?;
    if (method == null) {
      // A response to one of our requests.
      final completer = _pending.remove(id);
      if (completer == null) return;
      if (m['error'] case final Map error) {
        completer.completeError(LspError('${error['message']}'));
      } else {
        completer.complete(m['result']);
      }
      return;
    }
    final params = m['params'];
    if (_debug) {
      final json = jsonEncode(params);
      stderr.writeln('[lsp] $method ${json.length > 160 ? '${json.substring(0, 160)}…' : json}');
    }
    if (id != null) {
      // A request from the server. Answer what it needs to keep going.
      final result = switch (method) {
        'workspace/configuration' => [for (final _ in (params as Map)['items'] as List) _configuration],
        'workspace/workspaceFolders' => [
          {'uri': Uri.directory(root).toString(), 'name': p.basename(root)},
        ],
        _ => null,
      };
      _send({'jsonrpc': '2.0', 'id': id, 'result': result});
      return;
    }
    switch (method) {
      case 'textDocument/publishDiagnostics':
        final map = params as Map;
        diagnostics[Uri.parse(map['uri'] as String).toFilePath()] = [
          for (final d in map['diagnostics'] as List) (d as Map).cast<String, Object?>(),
        ];
      case r'$/progress':
        final map = params as Map;
        final value = map['value'] as Map;
        if (value['kind'] == 'end') {
          _progress.remove(map['token']);
        } else if (value['kind'] == 'begin') {
          _progress[map['token'] as Object] = '${value['title'] ?? 'Working'}';
        }
      case r'$/analyzerStatus':
        // Older servers report analysis this way instead of progress.
        final busy = (params as Map)['isAnalyzing'] == true;
        busy ? _progress['analyzerStatus'] = 'Analyzing' : _progress.remove('analyzerStatus');
    }
  }
}

class LspError implements Exception {
  LspError(this.message);
  final String message;
  @override
  String toString() => message;
}
