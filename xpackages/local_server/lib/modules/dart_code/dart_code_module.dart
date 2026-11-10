import 'dart:async';

import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'architecture.dart';
import 'entity.dart';
import 'operations.dart';
import 'outline.dart';
import 'resolved.dart';
import 'scaffold.dart';
import 'watcher.dart';

/// Explore Dart code and scaffold architecture layers (repository → impl →
/// datasource → DI). Used by xpackages/dart_code_explorer.
class DartCodeModule implements ServerModule {
  final _watcher = RepositoryWatcher();

  @override
  String get name => 'dart-code';

  @override
  String get description => 'Explore Dart files and scaffold repository/datasource impls + DI.';

  @override
  void register(Router router, ServerContext context) {
    (Project, Recipe, CodeIndex) load(Request req, [Map<String, Object?>? body]) {
      final project = context.projectOf(req, body);
      final recipe = Recipe.load(project);
      return (project, recipe, CodeIndex.scan(project, recipe));
    }

    // The resolved analysis takes a while the first time; start it now for
    // the default project so the first entity view doesn't wait as long.
    if (context.defaultProject case final root?) {
      unawaited(Future(() => ResolvedIndex.of(Project.open(root))).then((_) {}, onError: (Object e) {
        print('[dart-code] resolved analysis failed: $e');
      }));
    }

    router.get('/resolved/status', (Request req) => jsonResponse(ResolvedIndex.statusOf(context.projectOf(req))));

    /// Builds (or refreshes) the resolved index and returns its status.
    router.post('/resolved/warm', (Request req) async {
      final body = await readJsonBody(req);
      final project = context.projectOf(req, body);
      await ResolvedIndex.of(project);
      return jsonResponse(ResolvedIndex.statusOf(project));
    });

    /// One repository with its methods, every layer, callers and drift.
    router.get('/entity', (Request req) async {
      final (project, recipe, index) = load(req);
      final resolved = await ResolvedIndex.of(project);
      final graph = graphOf(index, recipe, req.url.queryParameters['name'] ?? '');
      return jsonResponse(entityJson(graph, resolved));
    });

    /// What the repository's layer files use from elsewhere.
    router.get('/dependencies', (Request req) async {
      final (project, recipe, index) = load(req);
      final resolved = await ResolvedIndex.of(project);
      final graph = graphOf(index, recipe, req.url.queryParameters['name'] ?? '');
      return jsonResponse(dependenciesJson(graph, resolved));
    });

    /// Cross-layer edit: `{repository, op, ...}`, previewed unless `apply`.
    router.post('/operation', (Request req) async {
      final body = await readJsonBody(req);
      final (project, recipe, index) = load(req, body);
      final resolved = await ResolvedIndex.of(project);
      final op = Operation(project, recipe, index, resolved, body);
      final plan = op.plan();
      if (body['apply'] != true) return jsonResponse(plan.toJson());
      return jsonResponse({'plan': plan.toJson(), ...await applyPlan(project, plan, tidy: op.tidy)});
    });

    router.get('/recipe', (Request req) {
      final project = context.projectOf(req);
      return jsonResponse({...Recipe.load(project).toJson(), 'overridden': project.exists(Recipe.configPath)});
    });

    /// Every Dart file with its top-level declarations and layer role.
    router.get('/index', (Request req) {
      final (_, recipe, index) = load(req);
      return jsonResponse({
        'files': [
          for (final f in index.files) {...f.toJson(), 'role': recipe.roleOf(f.path)},
        ],
      });
    });

    /// One file: declarations with members, imports, errors and source.
    router.get('/outline', (Request req) {
      final project = context.projectOf(req);
      final path = req.url.queryParameters['path'] ?? '';
      if (p.extension(path) != '.dart') throw BadRequest('Not a Dart file: $path');
      final f = project.file(path);
      if (!f.existsSync()) throw BadRequest('File not found: $path');
      final outline = outlineFile(f, path);
      return jsonResponse({
        ...outline.toJson(full: true),
        'role': Recipe.load(project).roleOf(path),
        'source': outline.source,
      });
    });

    /// Where is [name] used? Plain-text search over the index (no resolution).
    router.get('/references', (Request req) {
      final (_, _, index) = load(req);
      final name = req.url.queryParameters['name'] ?? '';
      if (name.isEmpty) throw BadRequest('Missing ?name=');
      final re = RegExp('\\b${RegExp.escape(name)}\\b');
      return jsonResponse({
        'name': name,
        'files': [
          for (final f in index.files)
            if (re.hasMatch(f.source))
              {
                'path': f.path,
                'lines': [
                  for (final (i, l) in f.source.split('\n').indexed)
                    if (re.hasMatch(l)) {'line': i + 1, 'text': l.trim()},
                ],
              },
        ],
      });
    });

    /// Repository interfaces and what each one is missing.
    router.get('/architecture', (Request req) {
      final (_, recipe, index) = load(req);
      return jsonResponse({
        'recipe': recipe.toJson(),
        'repositories': [
          for (final (f, d) in repositoryInterfaces(index, recipe))
            repositoryStatus(index, recipe, f, d).toJson(),
        ],
      });
    });

    router.post('/scaffold/preview', (Request req) async {
      final body = await readJsonBody(req);
      final (project, recipe, index) = load(req, body);
      return jsonResponse(planRepository(project, index, recipe, _required(body, 'repository')).toJson());
    });

    router.post('/scaffold/apply', (Request req) async {
      final body = await readJsonBody(req);
      final (project, recipe, index) = load(req, body);
      final plan = planRepository(project, index, recipe, _required(body, 'repository'));
      return jsonResponse({
        'plan': plan.toJson(),
        ...await applyPlan(project, plan, tidy: body['tidy'] as bool? ?? true),
      });
    });

    /// Create a repository interface from a name + member signatures, plus
    /// everything [planRepository] would add. `apply: false` only previews.
    router.post('/repository/new', (Request req) async {
      final body = await readJsonBody(req);
      final (project, recipe, index) = load(req, body);
      final plan = planNewRepository(project, index, recipe,
          name: _required(body, 'name'),
          members: body['members'] as String? ?? '',
          imports: (body['imports'] as List? ?? const []).cast<String>());
      if (body['apply'] != true) return jsonResponse(plan.toJson());
      return jsonResponse({
        'plan': plan.toJson(),
        ...await applyPlan(project, plan, tidy: body['tidy'] as bool? ?? true),
      });
    });

    router.get('/watch', (Request req) => jsonResponse(
        _watcher.toJson(since: int.tryParse(req.url.queryParameters['since'] ?? '') ?? 0)));

    router.post('/watch', (Request req) async {
      final body = await readJsonBody(req);
      if (body['enabled'] == true) {
        _watcher.start(context.projectOf(req, body), autoApply: body['autoApply'] as bool? ?? false);
      } else {
        _watcher.stop();
      }
      return jsonResponse(_watcher.toJson());
    });
  }
}

String _required(Map<String, Object?> body, String key) {
  final v = body[key];
  if (v is! String || v.trim().isEmpty) throw BadRequest('Missing "$key".');
  return v.trim();
}
