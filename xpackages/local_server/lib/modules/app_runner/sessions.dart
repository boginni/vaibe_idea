import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;

/// The `flutter` that builds [projectRoot]: `FLUTTER=/path/to/flutter`, the
/// project's puro env (`.puro.json`), `FLUTTER_ROOT`, then `flutter` on PATH.
String flutterFor(String projectRoot) {
  final env = Platform.environment;
  if (env['FLUTTER'] case final f? when f.isNotEmpty) return f;
  final name = Platform.isWindows ? 'flutter.bat' : 'flutter';
  final puroJson = File(p.join(projectRoot, '.puro.json'));
  if (puroJson.existsSync()) {
    try {
      final puroEnv = (jsonDecode(puroJson.readAsStringSync()) as Map)['env'] as String?;
      final home = env['HOME'] ?? env['USERPROFILE'] ?? '';
      final puroRoot = env['PURO_ROOT'] ?? p.join(home, '.puro');
      final candidate = p.join(puroRoot, 'envs', '$puroEnv', 'flutter', 'bin', name);
      if (puroEnv != null && File(candidate).existsSync()) return candidate;
    } on FormatException {
      // Fall through.
    }
  }
  if (env['FLUTTER_ROOT'] case final root? when File(p.join(root, 'bin', name)).existsSync()) {
    return p.join(root, 'bin', name);
  }
  return name;
}

/// A `flutter run --machine` or `flutter build` process and its output.
///
/// Output is kept as numbered lines so clients poll with `since=<seq>`.
/// `run` talks the machine protocol: JSON events on stdout
/// (`app.start`, `app.log`, `app.progress`, ...) and requests on stdin
/// (`app.restart` for hot reload/restart, `app.stop`).
class RunSession {
  RunSession._(
    this.id,
    this.kind,
    this.projectRoot,
    this.args,
    this.process, {
    required this.profile,
    required this.envFile,
    required this.envText,
    required this.mode,
    this.device,
    this.platform,
  }) {
    process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(_onStdout);
    process.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen((l) => log('err', l));
    process.exitCode.then(_onExit);
  }

  static final _all = <RunSession>[];
  static var _counter = 0;
  static const _maxLines = 5000;
  static const _maxSessions = 20;

  static List<RunSession> of(String projectRoot) => [
    for (final s in _all)
      if (s.projectRoot == projectRoot) s,
  ];

  static RunSession byId(String? id) =>
      _all.where((s) => s.id == id).firstOrNull ?? (throw BadRequest('No session "$id".'));

  /// Drops finished sessions of a project.
  static void clearFinished(String projectRoot) => _all.removeWhere((s) => s.projectRoot == projectRoot && !s.alive);

  static Future<RunSession> start({
    required String kind,
    required Project project,
    required List<String> args,
    required String? profile,
    required File? envFile,
    required String mode,
    String? device,
    String? platform,
  }) async {
    final full = [...args, if (envFile != null) '--dart-define-from-file=${envFile.path}'];
    final flutter = flutterFor(project.root);
    final Process process;
    try {
      process = await Process.start(
        flutter,
        full,
        workingDirectory: project.root,
        runInShell: Platform.isWindows,
        environment: {'FLUTTER_SUPPRESS_ANALYTICS': 'true'},
      );
    } on ProcessException catch (e) {
      throw BadRequest('Could not start $flutter (${e.message}). Set FLUTTER=/path/to/flutter.');
    }
    final session = RunSession._(
      '${kind[0]}${++_counter}',
      kind,
      project.root,
      full,
      process,
      profile: profile,
      envFile: envFile?.path,
      envText: envFile?.readAsStringSync(),
      mode: mode,
      device: device,
      platform: platform,
    );
    session.log('system', '\$ flutter ${full.join(' ')}');
    _all.add(session);
    while (_all.length > _maxSessions) {
      final old = _all.where((s) => !s.alive).firstOrNull;
      if (old == null) break;
      _all.remove(old);
    }
    return session;
  }

  final String id;

  /// `run` or `build`.
  final String kind;
  final String projectRoot;
  final List<String> args;
  final Process process;
  final String? profile;
  final String? envFile;

  /// The env file's content when the session started: defines are compiled
  /// in, so a changed file means the app needs a new run.
  final String? envText;
  final String mode;
  final String? device;
  final String? platform;
  final started = DateTime.now();
  DateTime? ended;

  /// starting → running ⇄ reloading → stopping → stopped | failed (run);
  /// building → done | failed | stopped (build).
  late String state = kind == 'run' ? 'starting' : 'building';
  bool get alive => ended == null;
  String? appId, deviceName, vmServiceUri, devToolsUri, webUrl, progress, artifact, error;
  int? exitCode;
  bool supportsRestart = false;

  var _stopRequested = false;

  final lines = <Map<String, Object?>>[];
  var _seq = 0;
  final _pending = <int, Completer<Map<String, Object?>>>{};
  var _nextId = 1;

  void log(String kind, String text) {
    lines.add({'seq': ++_seq, 't': DateTime.now().millisecondsSinceEpoch, 'kind': kind, 'text': text});
    if (lines.length > _maxLines) lines.removeRange(0, lines.length - _maxLines);
    if (this.kind == 'build') {
      // "✓ Built build/app/outputs/flutter-apk/app-release.apk (52.3MB)"
      final built = RegExp(r'Built (\S+)').firstMatch(text);
      if (built != null) artifact = built[1];
    }
  }

  void _onStdout(String line) {
    final trimmed = line.trim();
    if (kind != 'run' || !trimmed.startsWith('[{')) return log('out', line);
    final List messages;
    try {
      messages = jsonDecode(trimmed) as List;
    } on FormatException {
      return log('out', line);
    }
    for (final m in messages.cast<Map<String, Object?>>()) {
      if (m['id'] case final int id) {
        _pending.remove(id)?.complete(m);
      } else {
        _onEvent(m['event'] as String? ?? '', (m['params'] as Map?)?.cast<String, Object?>() ?? const {});
      }
    }
  }

  void _onEvent(String event, Map<String, Object?> params) {
    switch (event) {
      case 'app.start':
        appId = params['appId'] as String?;
        supportsRestart = params['supportsRestart'] == true;
        deviceName = params['deviceId'] as String?;
      case 'app.debugPort':
        vmServiceUri = params['wsUri'] as String?;
      case 'app.devTools':
        devToolsUri = params['uri'] as String?;
      case 'app.webLaunchUrl':
        webUrl = params['url'] as String?;
        log('system', 'Web app at $webUrl');
      case 'app.started':
        state = 'running';
        progress = null;
        log('system', 'App started.');
      case 'app.log':
        log(params['error'] == true ? 'err' : 'app', '${params['log'] ?? ''}');
      case 'app.progress':
        final message = params['message'] as String?;
        if (params['finished'] == true) {
          progress = null;
        } else if (message != null) {
          progress = message;
          log('progress', message);
        }
      case 'daemon.logMessage':
        final level = params['level'];
        log(level == 'error' ? 'err' : 'out', '${params['message'] ?? ''}');
        if (params['stackTrace'] case final String st when st.isNotEmpty) log('err', st);
      case 'app.stop':
        if (params['error'] case final String e) {
          error = e;
          log('err', e);
        }
        state = 'stopping';
      default:
        // daemon.connected, app.dtd, ... nothing to show.
        break;
    }
  }

  void _onExit(int code) {
    exitCode = code;
    ended = DateTime.now();
    progress = null;
    for (final c in _pending.values) {
      c.completeError(BadRequest('flutter exited.'));
    }
    _pending.clear();
    if (kind == 'build') {
      state = code == 0 ? 'done' : (_stopRequested ? 'stopped' : 'failed');
    } else {
      state = (code == 0 && error == null) || _stopRequested ? 'stopped' : 'failed';
    }
    final took = ended!.difference(started);
    log('system', 'flutter exited with code $code after ${took.inMinutes}m ${took.inSeconds % 60}s.');
  }

  Future<Map<String, Object?>> _request(String method, Map<String, Object?> params, {Duration? timeout}) {
    final id = _nextId++;
    final completer = Completer<Map<String, Object?>>();
    _pending[id] = completer;
    process.stdin.writeln(
      jsonEncode([
        {'id': id, 'method': method, 'params': params},
      ]),
    );
    return completer.future.timeout(
      timeout ?? const Duration(minutes: 2),
      onTimeout: () {
        _pending.remove(id);
        throw BadRequest('$method timed out.');
      },
    );
  }

  /// Hot reload, or hot restart with [full]. Returns flutter's message.
  Future<String> reload({required bool full}) async {
    final appId = this.appId;
    if (kind != 'run' || !alive) throw BadRequest('Not a running app.');
    if (appId == null || state == 'starting') throw BadRequest('The app is still starting.');
    if (full && !supportsRestart) throw BadRequest('This device does not support hot restart.');
    final previous = state;
    state = 'reloading';
    final watch = Stopwatch()..start();
    try {
      final res = await _request('app.restart', {
        'appId': appId,
        'fullRestart': full,
        'pause': false,
        'reason': 'manual',
      });
      if (res['error'] != null) throw BadRequest('${res['error']}');
      final result = (res['result'] as Map?)?.cast<String, Object?>() ?? const {};
      final message = '${result['message'] ?? ''}'.trim();
      final ok = result['code'] == 0;
      final what = full ? 'Hot restart' : 'Hot reload';
      log(
        ok ? 'system' : 'err',
        '$what ${ok ? 'done' : 'failed'} in ${watch.elapsedMilliseconds}ms'
        '${message.isEmpty ? '' : ': $message'}',
      );
      if (!ok) throw BadRequest(message.isEmpty ? '$what failed.' : message);
      return message;
    } finally {
      if (alive) state = previous == 'reloading' ? 'running' : previous;
    }
  }

  /// Asks the app to stop, then kills flutter if it doesn't exit.
  Future<void> stop() async {
    if (!alive) return;
    _stopRequested = true;
    state = 'stopping';
    if (kind == 'run' && appId != null) {
      try {
        await _request('app.stop', {'appId': appId}, timeout: const Duration(seconds: 10));
      } catch (_) {}
    } else {
      killTree(process.pid);
    }
    await process.exitCode.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        killTree(process.pid, ProcessSignal.sigkill);
        return -1;
      },
    );
  }

  /// Kills every live session (server shutting down).
  static void killAll() {
    for (final s in _all.where((s) => s.alive)) {
      killTree(s.process.pid);
    }
  }

  Map<String, Object?> toJson({bool? envChanged}) => {
    'id': id,
    'kind': kind,
    'state': state,
    'alive': alive,
    'command': 'flutter ${args.join(' ')}',
    'profile': profile,
    'mode': mode,
    'device': device,
    'deviceName': deviceName,
    'platform': platform,
    'appId': appId,
    'supportsRestart': supportsRestart,
    'progress': progress,
    'vmServiceUri': vmServiceUri,
    'devToolsUri': devToolsUri,
    'webUrl': webUrl,
    'artifact': artifact,
    'error': error,
    'exitCode': exitCode,
    'started': started.toIso8601String(),
    'ended': ended?.toIso8601String(),
    'lastSeq': _seq,
    'envChanged': ?envChanged,
  };
}

/// Kills [pid] and everything it started: `flutter` is a script that starts
/// the tool, which starts the app, so killing only [pid] leaves them running.
void killTree(int pid, [ProcessSignal signal = ProcessSignal.sigterm]) {
  if (Platform.isWindows) {
    Process.runSync('taskkill', ['/T', '/F', '/PID', '$pid']);
    return;
  }
  final tree = [pid];
  for (var i = 0; i < tree.length; i++) {
    final children = Process.runSync('pgrep', ['-P', '${tree[i]}']).stdout as String;
    tree.addAll(const LineSplitter().convert(children).map(int.tryParse).nonNulls);
  }
  for (final p in tree.reversed) {
    Process.killPid(p, signal);
  }
}

/// `flutter devices --machine`, cached for a short while (it takes seconds).
class Devices {
  static final _cache = <String, ({DateTime at, List<Map<String, Object?>> devices})>{};
  static final _running = <String, Future<List<Map<String, Object?>>>>{};

  static Future<List<Map<String, Object?>>> list(String flutter, {bool refresh = false}) {
    final cached = _cache[flutter];
    if (!refresh && cached != null && DateTime.now().difference(cached.at) < const Duration(seconds: 30)) {
      return Future.value(cached.devices);
    }
    return _running[flutter] ??= _load(flutter).whenComplete(() {
      _running.remove(flutter);
    });
  }

  static Future<List<Map<String, Object?>>> _load(String flutter) async {
    final res = await Process.run(
      flutter,
      ['devices', '--machine'],
      runInShell: Platform.isWindows,
      environment: {'FLUTTER_SUPPRESS_ANALYTICS': 'true'},
    );
    final out = '${res.stdout}';
    final start = out.indexOf('[');
    if (res.exitCode != 0 || start < 0) {
      throw BadRequest('flutter devices failed: ${res.stderr}'.trim());
    }
    final devices = [
      for (final d in jsonDecode(out.substring(start)) as List)
        {
          'id': d['id'],
          'name': d['name'],
          'platform': d['targetPlatform'],
          'emulator': d['emulator'] == true,
          'supported': d['isSupported'] != false,
          'sdk': d['sdk'],
        },
    ];
    _cache[flutter] = (at: DateTime.now(), devices: devices);
    return devices;
  }
}
