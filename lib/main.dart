import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'local_server',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      darkTheme: ThemeData(colorSchemeSeed: Colors.indigo, brightness: Brightness.dark, useMaterial3: true),
      home: const ServerPage(),
    );
  }
}

/// Starts and stops `dart run bin/server.dart` in `xpackages/local_server`.
class ServerRunner extends ChangeNotifier {
  ServerRunner() : serverDir = _findServerDir();

  /// `xpackages/local_server`, found by walking up from the working directory.
  final String? serverDir;

  /// `DART` env var, else `dart` on PATH.
  final String dart = Platform.environment['DART'] ?? 'dart';

  Process? _process;
  bool listening = false;
  final log = <(String, bool)>[];

  bool get running => _process != null;

  static String? _findServerDir() {
    var dir = Directory.current.absolute;
    while (true) {
      final candidate = '${dir.path}/xpackages/local_server';
      if (File('$candidate/bin/server.dart').existsSync()) return candidate;
      if (dir.parent.path == dir.path) return null;
      dir = dir.parent;
    }
  }

  /// The folder holding `xpackages/`, a sensible default project.
  String? get repoRoot => serverDir == null ? null : Directory(serverDir!).parent.parent.path;

  void _add(String line, {bool error = false}) {
    log.add((line, error));
    if (log.length > 2000) log.removeRange(0, 500);
    notifyListeners();
  }

  Future<void> start({required String project, required int port, required bool allowExec}) async {
    final dir = serverDir;
    if (dir == null || running) return;
    final args = ['run', 'bin/server.dart', '--port', '$port', if (project.isNotEmpty) ...['--project', project], if (!allowExec) '--no-exec', '--exit-on-stdin-close'];
    _add('\$ $dart ${args.join(' ')}');
    try {
      final p = await Process.start(dart, args, workingDirectory: dir);
      _process = p;
      for (final (stream, isErr) in [(p.stdout, false), (p.stderr, true)]) {
        stream.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
          if (line.contains('listening on')) listening = true;
          _add(line, error: isErr);
        });
      }
      unawaited(p.exitCode.then((code) {
        if (_process != p) return;
        _process = null;
        listening = false;
        _add('(exited with code $code)', error: code != 0 && code != -15);
      }));
      notifyListeners();
    } catch (e) {
      _add('Could not start $dart: $e', error: true);
    }
  }

  /// Closing stdin makes the server stop the apps it launched and exit
  /// (`--exit-on-stdin-close`). `dart` may be a wrapper (puro, fvm) whose pid
  /// is not the server's, so the fallbacks signal the whole process tree.
  Future<void> stop() async {
    final p = _process;
    if (p == null) return;
    unawaited(p.stdin.close().catchError((_) {}));
    var code = await p.exitCode.timeout(const Duration(seconds: 4), onTimeout: () => -999);
    if (code != -999) return;
    _killTree(p.pid, ProcessSignal.sigterm);
    code = await p.exitCode.timeout(const Duration(seconds: 4), onTimeout: () => -999);
    if (code == -999) {
      _add('(did not stop in 8s, killing)', error: true);
      _killTree(p.pid, ProcessSignal.sigkill);
    }
  }

  static void _killTree(int pid, ProcessSignal signal) {
    if (Platform.isWindows) {
      Process.runSync('taskkill', ['/T', '/F', '/PID', '$pid']);
      return;
    }
    final tree = [pid];
    for (var i = 0; i < tree.length; i++) {
      final children = '${Process.runSync('pgrep', ['-P', '${tree[i]}']).stdout}';
      tree.addAll(const LineSplitter().convert(children).map(int.tryParse).nonNulls);
    }
    for (final p in tree.reversed) {
      Process.killPid(p, signal);
    }
  }

  void clearLog() {
    log.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    // If the app is killed instead, stdin closing still stops the server.
    unawaited(stop());
    super.dispose();
  }
}

class ServerPage extends StatefulWidget {
  const ServerPage({super.key});

  @override
  State<ServerPage> createState() => _ServerPageState();
}

class _ServerPageState extends State<ServerPage> {
  final runner = ServerRunner();
  late final project = TextEditingController(text: runner.repoRoot ?? '');
  final port = TextEditingController(text: '8787');
  final scroll = ScrollController();
  bool allowExec = true;

  @override
  void initState() {
    super.initState();
    runner.addListener(_onChange);
  }

  void _onChange() {
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
    });
  }

  @override
  void dispose() {
    runner
      ..removeListener(_onChange)
      ..dispose();
    project.dispose();
    port.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _start() {
    final p = int.tryParse(port.text.trim());
    if (p == null || p <= 0 || p > 65535) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Invalid port')));
      return;
    }
    runner.start(project: project.text.trim(), port: p, allowExec: allowExec);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final running = runner.running;
    final (statusText, statusColor) = !running
        ? ('Stopped', scheme.outline)
        : runner.listening
            ? ('Running on http://localhost:${port.text.trim()}', Colors.green)
            : ('Starting…', Colors.orange);

    return Scaffold(
      appBar: AppBar(title: const Text('local_server')),
      body: runner.serverDir == null
          ? const Center(child: Text('xpackages/local_server not found above the working directory.'))
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: project,
                        enabled: !running,
                        decoration: const InputDecoration(labelText: 'Project folder', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: port,
                        enabled: !running,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Port', border: OutlineInputBorder()),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    Checkbox(value: allowExec, onChanged: running ? null : (v) => setState(() => allowExec = v!)),
                    const Text('Allow shell commands'),
                    const Spacer(),
                    Icon(Icons.circle, size: 12, color: statusColor),
                    const SizedBox(width: 8),
                    Text(statusText),
                    const SizedBox(width: 16),
                    running
                        ? FilledButton.tonalIcon(onPressed: runner.stop, icon: const Icon(Icons.stop), label: const Text('Stop'))
                        : FilledButton.icon(onPressed: _start, icon: const Icon(Icons.play_arrow), label: const Text('Start')),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    Text('Log', style: Theme.of(context).textTheme.titleSmall),
                    const Spacer(),
                    TextButton(onPressed: runner.clearLog, child: const Text('Clear')),
                  ]),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: const EdgeInsets.all(8),
                      child: SelectionArea(
                        child: ListView.builder(
                          controller: scroll,
                          itemCount: runner.log.length,
                          itemBuilder: (_, i) {
                            final (text, isErr) = runner.log[i];
                            return Text(
                              text,
                              style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: isErr ? scheme.error : null),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('Server: ${runner.serverDir}  ·  dart: ${runner.dart}',
                        style: Theme.of(context).textTheme.bodySmall),
                  ),
                ],
              ),
            ),
    );
  }
}
