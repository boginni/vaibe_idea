import 'dart:io';

import 'package:args/args.dart';
import 'package:local_server/local_server.dart';
import 'package:local_server/modules/app_identity/app_identity_module.dart';
import 'package:local_server/modules/app_runner/app_runner_module.dart';
import 'package:local_server/modules/app_setup/app_setup_module.dart';
import 'package:local_server/modules/assets/assets_module.dart';
import 'package:local_server/modules/dart_code/dart_code_module.dart';
import 'package:local_server/modules/dart_editor/dart_editor_module.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_static/shelf_static.dart';

/// Every feature the server exposes. Add new modules here.
final modules = <ServerModule>[
  AppIdentityModule(),
  AppRunnerModule(),
  AppSetupModule(),
  AssetsModule(),
  DartCodeModule(),
  DartEditorModule(),
];

Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addOption('port', abbr: 'p', defaultsTo: '8787')
    ..addOption('project',
        help: 'Default Flutter project. Defaults to the closest app above the cwd.')
    ..addOption('web-root', help: 'Serve a static site (e.g. a `flutter build web` output) at /.')
    ..addFlag('exec', defaultsTo: true, help: 'Allow /api/exec (run shell commands).')
    ..addOption('ide',
        defaultsTo: ServerContext.defaultIdeCommand,
        help: 'Command for "open in IDE"; {file} and {line} are replaced. '
            'VS Code: --ide "code -g {file}:{line}"')
    ..addFlag('exit-on-stdin-close',
        negatable: false,
        help: 'Stop when stdin closes. For launchers: the server dies with them, '
            'even if they are killed or start it through a wrapper (puro, fvm).')
    ..addFlag('help', abbr: 'h', negatable: false);
  final opts = parser.parse(args);
  if (opts.flag('help')) {
    stdout.writeln('dart run bin/server.dart [options]\n\n${parser.usage}');
    return;
  }

  final project = opts.option('project') ?? Project.discover(Directory.current.path);
  final context = ServerContext(defaultProject: project, allowExec: opts.flag('exec'), ideCommand: opts.option('ide')!);
  Handler handler = buildApiHandler(context, modules);

  final webRoot = opts.option('web-root');
  if (webRoot != null) {
    if (!Directory(webRoot).existsSync()) {
      stderr.writeln('--web-root not found: $webRoot');
      exit(64);
    }
    final api = handler;
    final static = createStaticHandler(webRoot, defaultDocument: 'index.html');
    handler = (req) => req.url.path.startsWith('api/') ? api(req) : static(req);
  }

  // Apps started by app-runner must not outlive the server.
  void shutdown() {
    AppRunnerModule.shutdown();
    exit(0);
  }

  for (final signal in [ProcessSignal.sigint, if (!Platform.isWindows) ProcessSignal.sigterm]) {
    signal.watch().listen((_) => shutdown());
  }
  if (opts.flag('exit-on-stdin-close')) {
    stdin.listen((_) {}, onDone: shutdown, onError: (_) => shutdown());
  }

  final port = int.parse(opts.option('port')!);
  final server = await io.serve(handler, InternetAddress.loopbackIPv4, port);
  stdout
    ..writeln('local_server listening on http://localhost:${server.port}')
    ..writeln('  default project: ${project ?? '(none)'}')
    ..writeln('  shell exec:      ${opts.flag('exec') ? 'enabled' : 'disabled'}')
    ..writeln('  open in IDE:     ${context.ideCommand}')
    ..writeln('  modules:         ${modules.map((m) => '/api/${m.name}').join(', ')}')
    ..writeln('  web root:        ${webRoot ?? '(none)'}');
}
