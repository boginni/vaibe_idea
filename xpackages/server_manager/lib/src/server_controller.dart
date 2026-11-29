import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:local_server_client/local_server_client.dart';

enum ServerStatus { stopped, starting, running, stopping, failed }

/// A tool under xpackages/ whose `flutter build web` output the server can host.
class WebTool {
  WebTool(this.name, this.buildDir);

  final String name;

  /// `<tool>/build/web`, or null when it hasn't been built.
  final String? buildDir;

  bool get built => buildDir != null;
}

class LogLine {
  LogLine(this.text, {this.error = false});

  final String text;
  final bool error;
}

/// Starts and stops one `dart run bin/server.dart` and remembers settings.
class ServerController extends ChangeNotifier {
  ServerController() {
    localServerDir = _findLocalServer();
    if (localServerDir != null) dart = _findDart(localServerDir!);
    _loadSettings();
    tools = _findTools();
  }

  /// `xpackages/local_server`, found next to this app.
  String? localServerDir;
  String? dart;

  String? project;
  int port = 8787;
  bool allowExec = true;

  /// Tool whose web build is served at `/`; null serves only the API.
  String? webTool;
  List<String> recent = [];
  List<WebTool> tools = const [];

  ServerStatus status = ServerStatus.stopped;
  String? error;
  ServerInfo? info;

  /// Another local_server already answering on [port] (not started here).
  ServerInfo? foreign;

  final log = <LogLine>[];
  Process? _process;

  /// The settings the running server was started with.
  String? _startedWith;
  String get _config => '$project|$port|$allowExec|$webTool';

  /// Settings changed since start: a restart applies them.
  bool get needsRestart => alive && _startedWith != _config;

  bool get alive => _process != null;
  String get url => 'http://localhost:$port';

  // --- discovery --------------------------------------------------------------

  static String? _findLocalServer() {
    final starts = {Directory.current.path, File(Platform.resolvedExecutable).parent.path};
    for (final start in starts) {
      var dir = Directory(start).absolute;
      while (true) {
        for (final candidate in ['local_server', 'xpackages/local_server']) {
          final d = '${dir.path}/$candidate';
          if (File('$d/bin/server.dart').existsSync()) return Directory(d).absolute.path;
        }
        if (dir.parent.path == dir.path) break;
        dir = dir.parent;
      }
    }
    return null;
  }

  /// `DART`, then the puro env of the nearest `.puro.json` above local_server,
  /// then `FLUTTER_ROOT`'s SDK, then `dart` on PATH (the snap one is broken
  /// on this machine, hence the order).
  static String _findDart(String from) {
    final env = Platform.environment;
    if (env['DART'] case final d? when d.isNotEmpty) return d;
    final home = env['HOME'] ?? env['USERPROFILE'] ?? '';
    final exe = Platform.isWindows ? 'dart.exe' : 'dart';
    var dir = Directory(from);
    while (true) {
      final puro = File('${dir.path}/.puro.json');
      if (puro.existsSync()) {
        try {
          final name = (jsonDecode(puro.readAsStringSync()) as Map)['env'] as String?;
          final root = env['PURO_ROOT'] ?? '$home/.puro';
          final d = '$root/envs/$name/flutter/bin/cache/dart-sdk/bin/$exe';
          if (name != null && File(d).existsSync()) return d;
        } catch (_) {}
      }
      if (dir.parent.path == dir.path) break;
      dir = dir.parent;
    }
    if (env['FLUTTER_ROOT'] case final r? when File('$r/bin/cache/dart-sdk/bin/$exe').existsSync()) {
      return '$r/bin/cache/dart-sdk/bin/$exe';
    }
    return 'dart';
  }

  List<WebTool> _findTools() {
    final server = localServerDir;
    if (server == null) return const [];
    final xpackages = Directory(server).parent;
    return [
      for (final d in xpackages.listSync().whereType<Directory>().toList()..sort((a, b) => a.path.compareTo(b.path)))
        if (File('${d.path}/web/index.html').existsSync())
          WebTool(
            d.uri.pathSegments.where((s) => s.isNotEmpty).last,
            File('${d.path}/build/web/index.html').existsSync() ? '${d.path}/build/web' : null,
          ),
    ];
  }

  void rescanTools() {
    tools = _findTools();
    notifyListeners();
  }

  // --- settings -----------------------------------------------------------------

  static File get _settingsFile {
    final env = Platform.environment;
    final base = env['XDG_CONFIG_HOME'] ?? '${env['HOME'] ?? env['APPDATA'] ?? '.'}/.config';
    return File('$base/xpackages_server_manager/settings.json');
  }

  void _loadSettings() {
    try {
      final j = jsonDecode(_settingsFile.readAsStringSync()) as Map<String, Object?>;
      recent = [for (final r in j['recent'] as List? ?? const []) r as String];
      project = j['project'] as String? ?? recent.firstOrNull;
      port = j['port'] as int? ?? port;
      allowExec = j['allowExec'] as bool? ?? allowExec;
      webTool = j['webTool'] as String?;
    } catch (_) {
      // First run.
    }
  }

  void _saveSettings() {
    try {
      _settingsFile.parent.createSync(recursive: true);
      _settingsFile.writeAsStringSync(
        const JsonEncoder.withIndent('  ')
            .convert({'project': project, 'recent': recent, 'port': port, 'allowExec': allowExec, 'webTool': webTool}),
      );
    } catch (e) {
      debugPrint('could not save settings: $e');
    }
  }

  /// Why [path] can't be a project, or null when it can.
  static String? checkProject(String path) {
    if (!Directory(path).existsSync()) return 'Folder not found.';
    if (!File('$path/pubspec.yaml').existsSync()) return 'No pubspec.yaml in this folder.';
    return null;
  }

  void setProject(String path) {
    project = path;
    recent = [path, ...recent.where((r) => r != path)].take(8).toList();
    error = null;
    _saveSettings();
    notifyListeners();
  }

  void forget(String path) {
    recent = recent.where((r) => r != path).toList();
    _saveSettings();
    notifyListeners();
  }

  void setOptions({int? port, bool? allowExec, String? webTool, bool clearWebTool = false}) {
    this.port = port ?? this.port;
    this.allowExec = allowExec ?? this.allowExec;
    if (webTool != null || clearWebTool) this.webTool = webTool;
    foreign = null;
    _saveSettings();
    notifyListeners();
  }

  // --- process ------------------------------------------------------------------

  /// Is something already answering on [port]?
  Future<ServerInfo?> probe() async {
    try {
      return await LocalServerClient(url).info().timeout(const Duration(seconds: 5));
    } catch (_) {
      return null;
    }
  }

  /// Notes a server someone else already started on [port].
  Future<void> checkPort() async {
    final checked = port;
    final found = alive ? null : await probe();
    if (checked != port) return;
    foreign = found;
    notifyListeners();
  }

  void _add(String text, {bool error = false}) {
    log.add(LogLine(text, error: error));
    if (log.length > 3000) log.removeRange(0, log.length - 2500);
  }

  Future<void> start() async {
    final server = localServerDir;
    final dir = project;
    if (server == null || dart == null || dir == null || alive) return;
    error = null;
    foreign = await probe();
    if (foreign != null) {
      error = 'Port $port is already used by a local_server that wasn\'t started here. Stop it or pick another port.';
      notifyListeners();
      return;
    }
    final tool = tools.where((t) => t.name == webTool && t.built).firstOrNull;
    final args = [
      'run',
      'bin/server.dart',
      '--port',
      '$port',
      '--project',
      dir,
      if (!allowExec) '--no-exec',
      '--exit-on-stdin-close',
      if (tool != null) ...['--web-root', tool.buildDir!],
    ];
    status = ServerStatus.starting;
    info = null;
    _startedWith = _config;
    _add('\$ $dart ${args.join(' ')}');
    notifyListeners();
    try {
      final process = await Process.start(dart!, args, workingDirectory: server);
      _process = process;
      for (final (stream, isError) in [(process.stdout, false), (process.stderr, true)]) {
        stream.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
          _add(line, error: isError);
          if (line.contains('listening on')) unawaited(_ready());
          notifyListeners();
        });
      }
      unawaited(
        process.exitCode.then((code) {
          if (_process != process) return;
          _process = null;
          info = null;
          final expected = status == ServerStatus.stopping;
          status = expected ? ServerStatus.stopped : ServerStatus.failed;
          if (!expected) error = 'The server exited (code $code). See the log.';
          _add('(exited with code $code)', error: !expected);
          notifyListeners();
        }),
      );
    } catch (e) {
      status = ServerStatus.failed;
      error = 'Could not start $dart: $e';
      notifyListeners();
    }
  }

  /// The first request right after "listening" can still fail; retry briefly.
  Future<void> _ready() async {
    for (var i = 0; i < 10 && alive; i++) {
      info = await probe();
      if (info != null) break;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    if (alive) status = ServerStatus.running;
    notifyListeners();
  }

  /// SIGTERM lets the server stop the apps app-runner started; force after 8s.
  Future<void> stop() async {
    final process = _process;
    if (process == null) return;
    status = ServerStatus.stopping;
    notifyListeners();
    process.kill(ProcessSignal.sigterm);
    final exited = await process.exitCode.timeout(const Duration(seconds: 8), onTimeout: () => -1);
    if (exited == -1) {
      _add('(did not stop in 8s, killing)', error: true);
      await _killTree(process.pid);
    }
  }

  Future<void> restart() async {
    await stop();
    await start();
  }

  static Future<void> _killTree(int pid) async {
    if (Platform.isWindows) {
      await Process.run('taskkill', ['/PID', '$pid', '/T', '/F']);
      return;
    }
    final children = await Process.run('pgrep', ['-P', '$pid']);
    for (final c in '${children.stdout}'.split('\n').map(int.tryParse).nonNulls) {
      await _killTree(c);
    }
    Process.killPid(pid, ProcessSignal.sigkill);
  }

  void clearLog() {
    log.clear();
    notifyListeners();
  }

  /// The served tool's page, pointed at this server (the tools otherwise
  /// assume port 8787).
  /// Without a tool there is no page, so the API's info is shown instead.
  String pageUrl() => webTool == null ? '$url/api/info' : '$url/?server=${Uri.encodeComponent(url)}';

  Future<void> openInBrowser([String? address]) async {
    final target = address ?? pageUrl();
    final opener = Platform.isMacOS ? 'open' : (Platform.isWindows ? 'explorer' : 'xdg-open');
    try {
      await Process.start(opener, [target], mode: ProcessStartMode.detached);
    } catch (e) {
      error = 'Could not open the browser: $e';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _process?.kill(ProcessSignal.sigterm);
    super.dispose();
  }
}
