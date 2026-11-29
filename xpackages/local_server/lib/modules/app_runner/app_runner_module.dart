import 'package:local_server/local_server.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'env_keys.dart';
import 'profile_store.dart';
import 'sessions.dart';

/// Run, hot reload and build the project's app with profiles. Used by
/// xpackages/app_runner.
///
/// A profile is a set of project files (`.env`, `firebase_options.dart`,
/// `google-services.json`, ...) plus run configurations, see [ProfileStore].
/// `POST /launch` applies the profile's files to the project and starts one
/// of its [RunConfig]s as a [RunSession], whose output clients poll with
/// `GET /session?id=&since=`.
class AppRunnerModule implements ServerModule {
  /// Stops every run and build; call when the server exits so apps don't
  /// outlive it.
  static void shutdown() => RunSession.killAll();

  @override
  String get name => 'app-runner';

  @override
  String get description => 'Run, hot reload and build the app with profiles (files + run configurations).';

  @override
  void register(Router router, ServerContext context) {
    ProfileStore store(Request req, [Map<String, Object?>? body]) => ProfileStore(context.projectOf(req, body));

    /// Per session: the config it started with and the profile files'
    /// fingerprint then (a changed file means the app needs a new launch).
    final started = <RunSession, ({Map<String, Object?> config, String fingerprint})>{};

    Map<String, Object?> sessionJson(RunSession s) {
      final info = started[s];
      bool? changed;
      if (info != null && s.profile != null) {
        try {
          changed = ProfileStore(Project.open(s.projectRoot)).files.fingerprint(s.profile) != info.fingerprint;
        } on BadRequest {
          // Project or profile gone.
        }
      }
      return {...s.toJson(envChanged: changed), 'config': info?.config};
    }

    router.get('/status', (Request req) {
      final project = context.projectOf(req);
      return jsonResponse({
        'flutter': flutterFor(project.root),
        'kinds': RunConfig.kinds,
        'modes': RunConfig.modes,
        'buildPlatforms': RunConfig.buildPlatforms,
        'categories': ProfileStore.categories,
        'sessions': [for (final s in RunSession.of(project.root)) sessionJson(s)],
      });
    });

    // --- profiles -----------------------------------------------------------

    router.get('/profiles', (Request req) {
      final s = store(req);
      return jsonResponse({
        'dir': ProfileStore.dirName,
        'active': s.active,
        'applied': s.files.status()['profile'],
        'profiles': s.list(),
        'projectEnv': s.project.exists('.env'),
        // Configs used when no profile is selected: the project as it is.
        'defaultConfigs': [for (final c in RunConfig.defaults()) c.toJson()],
      });
    });

    router.get('/profile', (Request req) => jsonResponse(store(req).read(req.url.queryParameters['name'] ?? '')));

    router.post('/profile/create', (Request req) async {
      final body = await readJsonBody(req);
      return jsonResponse(
        store(req, body).create(
          body['name'] as String? ?? '',
          from: body['from'] as String?,
          category: body['category'] as String?,
          description: body['description'] as String?,
          importEnv: body['importEnv'] == true,
        ),
      );
    });

    /// Metadata and/or `configs` (the full list); `newName` renames.
    router.post('/profile/save', (Request req) async {
      final body = await readJsonBody(req);
      final configs = body['configs'] as List?;
      return jsonResponse(
        store(req, body).save(
          body['name'] as String? ?? '',
          category: body['category'] as String?,
          description: body['description'] as String?,
          configs: configs == null ? null : [for (final c in configs) RunConfig.fromJson((c as Map).cast())],
          newName: body['newName'] as String?,
        ),
      );
    });

    router.post('/profile/delete', (Request req) async {
      final body = await readJsonBody(req);
      store(req, body).delete(body['name'] as String? ?? '');
      return jsonResponse({'ok': true});
    });

    router.post('/profile/activate', (Request req) async {
      final body = await readJsonBody(req);
      final s = store(req, body)..active = body['name'] as String?;
      return jsonResponse({'active': s.active});
    });

    // --- profile files ------------------------------------------------------

    router.get('/profile/file', (Request req) {
      final q = req.url.queryParameters;
      final s = store(req);
      final name = q['name'] ?? '';
      s.requireProfile(name);
      return jsonResponse(s.files.read(name, q['path'] ?? ''));
    });

    /// Adds or replaces a file: `text`, `fromProject: true` or `fromPath`.
    router.post('/profile/file/put', (Request req) async {
      final body = await readJsonBody(req);
      final s = store(req, body);
      final name = body['name'] as String? ?? '';
      s.requireProfile(name);
      s.files.put(
        name,
        body['path'] as String? ?? '',
        text: body['text'] as String?,
        fromProject: body['fromProject'] == true,
        fromPath: body['fromPath'] as String?,
      );
      return jsonResponse(s.read(name));
    });

    router.post('/profile/file/remove', (Request req) async {
      final body = await readJsonBody(req);
      final s = store(req, body);
      final name = body['name'] as String? ?? '';
      s.requireProfile(name);
      s.files.remove(name, body['path'] as String? ?? '');
      return jsonResponse(s.read(name));
    });

    /// Applies a profile's files now (`name`), or restores the project's
    /// own versions (no `name`).
    router.post('/files/apply', (Request req) async {
      final body = await readJsonBody(req);
      final s = store(req, body);
      final name = body['name'] as String?;
      if (name != null) s.requireProfile(name);
      return jsonResponse({'notes': s.files.apply(name), ...s.files.status()});
    });

    /// Keys the code reads with `fromEnvironment`, with type and default.
    router.get('/keys', (Request req) => jsonResponse({'keys': scanEnvKeys(context.projectOf(req))}));

    // --- run / build --------------------------------------------------------

    router.get('/devices', (Request req) async {
      final flutter = flutterFor(context.projectOf(req).root);
      return jsonResponse({'devices': await Devices.list(flutter, refresh: req.url.queryParameters['refresh'] == '1')});
    });

    /// Applies `profile`'s files (none: restores the project's own) and
    /// starts `config` (a [RunConfig] as JSON); `device` is used when the
    /// config doesn't pin one.
    router.post('/launch', (Request req) async {
      final body = await readJsonBody(req);
      final s = store(req, body);
      final profile = body['profile'] as String?;
      if (profile != null) s.requireProfile(profile);
      final config = RunConfig.fromJson(((body['config'] as Map?) ?? {}).cast());
      String? device;
      if (config.kind == 'run') {
        device = config.device.isNotEmpty ? config.device : body['device'] as String?;
        if (device == null || device.isEmpty) throw BadRequest('Pick a device.');
      }
      for (final f in config.defineFiles) {
        if (profile == null || !s.files.has(profile, f)) {
          throw BadRequest(
            '"${config.name}" passes $f, which ${profile == null ? 'needs a profile' : '"$profile" doesn\'t have'}.',
          );
        }
      }
      final notes = s.files.apply(profile);
      if (config.target.isNotEmpty && !s.project.file(config.target).existsSync()) {
        throw BadRequest('Entry point not found: ${config.target}');
      }
      final session = await RunSession.start(
        kind: config.kind,
        project: s.project,
        args: config.args(device: device),
        profile: profile,
        envFile: null,
        mode: config.mode,
        device: device,
        platform: config.kind == 'build' ? config.platform : null,
      );
      started.removeWhere((k, _) => !RunSession.of(k.projectRoot).contains(k));
      started[session] = (config: config.toJson(), fingerprint: s.files.fingerprint(profile));
      for (final n in notes) {
        session.log('system', n);
      }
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
