import 'dart:io';

import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../app_runner/sessions.dart' show flutterFor;
import 'app_skeleton.dart';
import 'feature.dart';
import 'project_scan.dart';

/// Generates presenter features (route, controller, store, pages) the way
/// smartpad lays them out, and sets up that architecture in a new app.
/// Used by xpackages/app_setup.
///
/// Every change has a preview step that returns the files with their full
/// content, so nothing is written until the user has seen it.
class AppSetupModule implements ServerModule {
  @override
  String get name => 'app-setup';

  @override
  String get description => 'Presenter feature generator and app architecture setup.';

  @override
  void register(Router router, ServerContext context) {
    router.get('/project', (Request req) {
      final project = context.projectOf(req);
      return jsonResponse({
        'root': project.root,
        ...ProjectScan(project).toJson(),
        'hasCore': project.exists('$corePath/core_routes.dart'),
      });
    });

    router.get('/types', (Request req) {
      final project = context.projectOf(req);
      final q = (req.url.queryParameters['q'] ?? '').toLowerCase();
      final scan = ProjectScan(project);
      final names = [
        for (final MapEntry(:key, :value) in scan.types.entries)
          if (key.toLowerCase().contains(q)) (name: key, from: value),
      ]..sort((a, b) {
          // Prefix matches first, then shorter names.
          final pa = a.name.toLowerCase().startsWith(q) ? 0 : 1;
          final pb = b.name.toLowerCase().startsWith(q) ? 0 : 1;
          return pa != pb ? pa - pb : a.name.length.compareTo(b.name.length);
        });
      return jsonResponse({
        'types': [for (final t in names.take(40)) {'name': t.name, 'from': t.from}],
      });
    });

    Future<Response> handle(Request req, {required bool write, required bool app}) async {
      final body = await readJsonBody(req);
      final project = context.projectOf(req, body);
      final scan = ProjectScan(project);
      final spec = (body['spec'] as Map? ?? const {}).cast<String, Object?>();
      final List<GeneratedFile> files;
      final notes = <String>[];
      if (app) {
        final a = AppSpec.fromJson(spec);
        if (write && project.exists('$corePath/core_routes.dart') && body['overwrite'] != true) {
          throw BadRequest('This project already has $corePath/core_routes.dart (set up already).');
        }
        files = generateApp(project, a, scan);
        if (!scan.dependencies.contains('custom_go_router') && !project.exists('packages/custom_go_router/pubspec.yaml')) {
          notes.add('Add custom_go_router to pubspec.yaml (or copy the package into packages/).');
        }
        notes.add('Run `flutter pub get` afterwards.');
      } else {
        final f = FeatureSpec.fromJson(spec, scan);
        files = generateFeature(project, f);
        if (f.register && !files.any((x) => x.modifies)) {
          final listed = project.exists(f.group.file) &&
              project.file(f.group.file).readAsStringSync().contains(RegExp('\\b${f.name}Routes?\\(|\\b${f.name}RouteConfig\\('));
          notes.add(listed
              ? '${f.group.file} already registers it.'
              : 'Couldn\'t find the routes list in ${f.group.file}; register it by hand.');
        }
        if (f.unresolvedTypes.isNotEmpty) {
          notes.add('Not found in the project, import yourself: ${f.unresolvedTypes.join(', ')}.');
        }
        if (f.useGeneric && (!f.genericLoading && f.state('loading') != null || !f.genericFailure && f.state('failure') != null)) {
          notes.add('Generic state pages not found in the project; generated feature pages instead.');
        }
        if (!scan.dependencies.contains('custom_go_router')) notes.add('custom_go_router is not in pubspec.yaml yet.');
      }

      if (!write) {
        return jsonResponse({'files': [for (final f in files) f.toJson(project)], 'notes': notes});
      }

      final clashes = [for (final f in files) if (!f.modifies && f.content.isNotEmpty && project.exists(f.path)) f.path];
      if (clashes.isNotEmpty && body['overwrite'] != true && !app) {
        throw BadRequest('Already exist (tick "Replace existing files"): ${clashes.join(', ')}');
      }
      for (final f in files) {
        if (f.path.endsWith('.gitkeep') && project.exists(p.dirname(f.path))) continue;
        final file = project.file(f.path);
        file.parent.createSync(recursive: true);
        file.writeAsStringSync(f.content);
      }
      final format = body['format'] == false
          ? null
          : await _format(project, [for (final f in files) if (f.path.endsWith('.dart')) f.path]);
      return jsonResponse({
        'written': [for (final f in files) f.path],
        'notes': notes,
        'format': ?format,
      });
    }

    router.post('/feature/preview', (Request req) => handle(req, write: false, app: false));
    router.post('/feature/create', (Request req) => handle(req, write: true, app: false));
    router.post('/app/preview', (Request req) => handle(req, write: false, app: true));
    router.post('/app/create', (Request req) => handle(req, write: true, app: true));
  }

  /// `dart format` with the project's own SDK and analysis_options (it also
  /// catches syntax errors in what was generated).
  Future<Map<String, Object?>> _format(Project project, List<String> paths) async {
    if (paths.isEmpty) return {'ok': true};
    final flutter = flutterFor(project.root);
    final dart = p.isAbsolute(flutter)
        ? p.join(p.dirname(flutter), 'cache', 'dart-sdk', 'bin', Platform.isWindows ? 'dart.exe' : 'dart')
        : 'dart';
    try {
      final r = await Process.run(dart, ['format', ...paths], workingDirectory: project.root)
          .timeout(const Duration(seconds: 60));
      return {'ok': r.exitCode == 0, 'output': '${r.stdout}${r.stderr}'.trim()};
    } catch (e) {
      return {'ok': false, 'output': 'Could not run $dart format: $e'};
    }
  }
}
