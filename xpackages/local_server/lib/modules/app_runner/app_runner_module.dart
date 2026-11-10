import 'dart:io';

import 'package:local_server/local_server.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'env_profiles.dart';
import 'sessions.dart';

/// Run, hot reload and build the project's app with env profiles
/// (`--dart-define-from-file`). Used by xpackages/app_runner.
///
/// Profiles are `.env` files in `<project>/.envs/`, see [EnvStore]. Runs and
/// builds are [RunSession]s whose output clients poll with
/// `GET /session?id=&since=`.
class AppRunnerModule implements ServerModule {
  static const modes = ['debug', 'profile', 'release'];
  static const buildPlatforms = ['apk', 'appbundle', 'ios', 'ipa', 'linux', 'macos', 'windows', 'web'];

  /// Stops every run and build; call when the server exits so apps don't
  /// outlive it.
  static void shutdown() => RunSession.killAll();

  @override
  String get name => 'app-runner';

  @override
  String get description => 'Run, hot reload and build the app with env profiles.';

  @override
  void register(Router router, ServerContext context) {
    EnvStore store(Request req, [Map<String, Object?>? body]) => EnvStore(context.projectOf(req, body));

    String mode(Object? m) {
      final value = m as String? ?? 'debug';
      if (!modes.contains(value)) throw BadRequest('Mode must be one of ${modes.join(', ')}.');
      return value;
    }

    /// Project-relative entry point (default lib/main.dart).
    String target(Project project, Object? t) {
      final rel = (t as String?)?.trim();
      if (rel == null || rel.isEmpty) return 'lib/main.dart';
      if (!project.file(rel).existsSync()) throw BadRequest('Target not found: $rel');
      return rel;
    }

    List<String> extraArgs(Object? a) => [
      for (final x in a as List? ?? const [])
        if ('$x'.trim().isNotEmpty) '$x'.trim(),
    ];

    Map<String, Object?> sessionJson(RunSession s) {
      bool? changed;
      if (s.envFile case final path?) {
        final file = File(path);
        changed = !file.existsSync() || file.readAsStringSync() != s.envText;
      }
      return s.toJson(envChanged: changed);
    }

    router.get('/status', (Request req) {
      final project = context.projectOf(req);
      return jsonResponse({
        'flutter': flutterFor(project.root),
        'modes': modes,
        'buildPlatforms': buildPlatforms,
        'categories': EnvStore.categories,
        'sessions': [for (final s in RunSession.of(project.root)) sessionJson(s)],
      });
    });

    // --- env profiles -------------------------------------------------------

    router.get('/profiles', (Request req) {
      final s = store(req);
      return jsonResponse({
        'dir': EnvStore.dirName,
        'active': s.active,
        'profiles': s.list(),
        'rootEnv': s.project.exists(EnvStore.rootEnv),
        'example': s.project.exists('.env.example'),
      });
    });

    router.get('/profile', (Request req) => jsonResponse(store(req).read(req.url.queryParameters['name'] ?? '')));

    router.post('/profile/create', (Request req) async {
      final body = await readJsonBody(req);
      return jsonResponse(store(req, body).create(
        body['name'] as String? ?? '',
        from: body['from'] as String?,
        category: body['category'] as String?,
        description: body['description'] as String?,
      ));
    });

    router.post('/profile/save', (Request req) async {
      final body = await readJsonBody(req);
      final vars = body['vars'] as List?;
      return jsonResponse(store(req, body).save(
        body['name'] as String? ?? '',
        text: body['text'] as String?,
        vars: vars == null ? null : [for (final v in vars) EnvVar.fromJson((v as Map).cast())],
        category: body['category'] as String?,
        description: body['description'] as String?,
        newName: body['newName'] as String?,
      ));
    });

    router.post('/profile/delete', (Request req) async {
      final body = await readJsonBody(req);
      store(req, body).delete(body['name'] as String? ?? '');
      return jsonResponse({'ok': true});
    });

    router.post('/profile/activate', (Request req) async {
      final body = await readJsonBody(req);
      final s = store(req, body);
      final name = body['name'] as String?;
      s.envFileFor(name); // exists?
      s.active = name;
      return jsonResponse({'active': s.active});
    });

    router.post('/profile/apply-root', (Request req) async {
      final body = await readJsonBody(req);
      final backup = store(req, body).applyToRoot(body['name'] as String? ?? '');
      return jsonResponse({'backup': backup});
    });

    /// Keys the code reads with `fromEnvironment`, with type and default.
    router.get('/keys', (Request req) => jsonResponse({'keys': scanEnvKeys(context.projectOf(req))}));

    // --- run / build --------------------------------------------------------

    router.get('/devices', (Request req) async {
      final flutter = flutterFor(context.projectOf(req).root);
      return jsonResponse({'devices': await Devices.list(flutter, refresh: req.url.queryParameters['refresh'] == '1')});
    });

    router.post('/run', (Request req) async {
      final body = await readJsonBody(req);
      final s = store(req, body);
      final device = body['device'] as String?;
      if (device == null || device.isEmpty) throw BadRequest('Pick a device.');
      final m = mode(body['mode']);
      final profile = body['profile'] as String?;
      final session = await RunSession.start(
        kind: 'run',
        project: s.project,
        args: [
          'run',
          '--machine',
          '-d',
          device,
          '--$m',
          '-t',
          target(s.project, body['target']),
          ...extraArgs(body['extraArgs']),
        ],
        profile: profile,
        envFile: s.envFileFor(profile),
        mode: m,
        device: device,
      );
      return jsonResponse(sessionJson(session));
    });

    router.post('/build', (Request req) async {
      final body = await readJsonBody(req);
      final s = store(req, body);
      final platform = body['platform'] as String? ?? '';
      if (!buildPlatforms.contains(platform)) {
        throw BadRequest('Platform must be one of ${buildPlatforms.join(', ')}.');
      }
      final m = mode(body['mode'] ?? 'release');
      final profile = body['profile'] as String?;
      final session = await RunSession.start(
        kind: 'build',
        project: s.project,
        args: ['build', platform, '--$m', '-t', target(s.project, body['target']), ...extraArgs(body['extraArgs'])],
        profile: profile,
        envFile: s.envFileFor(profile),
        mode: m,
        platform: platform,
      );
      return jsonResponse(sessionJson(session));
    });

    router.post('/reload', (Request req) async {
      final body = await readJsonBody(req);
      final session = RunSession.byId(body['id'] as String?);
      final message = await session.reload(full: body['full'] == true);
      return jsonResponse({'message': message, 'session': sessionJson(session)});
    });

    router.post('/stop', (Request req) async {
      final body = await readJsonBody(req);
      final session = RunSession.byId(body['id'] as String?);
      await session.stop();
      return jsonResponse(sessionJson(session));
    });

    router.get('/sessions', (Request req) {
      final project = context.projectOf(req);
      return jsonResponse({
        'sessions': [for (final s in RunSession.of(project.root)) sessionJson(s)],
      });
    });

    /// One session plus its output lines after `since`.
    router.get('/session', (Request req) {
      final q = req.url.queryParameters;
      final session = RunSession.byId(q['id']);
      final since = int.tryParse(q['since'] ?? '') ?? 0;
      final lines = session.lines.where((l) => (l['seq'] as int) > since).toList();
      return jsonResponse({
        ...sessionJson(session),
        'lines': lines,
        // Older lines were dropped from the buffer.
        'truncated': session.lines.isNotEmpty && (session.lines.first['seq'] as int) > since + 1,
      });
    });

    router.post('/sessions/clear', (Request req) async {
      final body = await readJsonBody(req);
      RunSession.clearFinished(context.projectOf(req, body).root);
      return jsonResponse({'ok': true});
    });
  }
}
