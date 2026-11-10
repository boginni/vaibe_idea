import 'dart:convert';
import 'dart:io';

import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'asset_packages.dart';

/// Assets of the local packages (`packages/*/assets`) and the class of path
/// constants generated for them. Used by xpackages/asset_manager.
///
/// Every change (upload, rename, move, delete, new folder) regenerates the
/// class and the pubspec's `flutter: assets:` list in the same request.
/// Renames can also rewrite `Class.oldName` to `Class.newName` in the code.
class AssetsModule implements ServerModule {
  @override
  String get name => 'assets';

  @override
  String get description => 'Assets of local packages and their generated path constants.';

  @override
  void register(Router router, ServerContext context) {
    router.get('/packages', (Request req) {
      final project = context.projectOf(req);
      return jsonResponse({
        'packagesDir': packagesDir,
        'packages': [
          for (final n in AssetPackage.names(project))
            () {
              final pkg = AssetPackage(project, n);
              if (!pkg.hasAssets) return {'name': n, 'hasAssets': false};
              final state = _State(pkg);
              return {
                'name': n,
                'hasAssets': true,
                'className': state.className,
                'setUp': state.classFile != null,
                'assetCount': state.files.length,
                'inSync': state.inSync,
              };
            }(),
        ],
      });
    });

    router.get('/package', (Request req) {
      final project = context.projectOf(req);
      return jsonResponse(_State(_package(project, req.url.queryParameters['name'])).toJson(usages: true));
    });

    Future<Response> mutate(
      Request req,
      Map<String, Object?> Function(AssetPackage pkg, Map<String, Object?> body) action,
    ) async {
      final body = await readJsonBody(req);
      final project = context.projectOf(req, body);
      final pkg = _package(project, body['package'] as String?);
      final report = action(pkg, body);
      final written = _sync(pkg);
      return jsonResponse({
        'report': {...report, 'written': written},
        'package': _State(pkg).toJson(usages: true),
      });
    }

    router.post('/generate', (Request req) => mutate(req, (pkg, body) => {}));

    router.post('/setup', (Request req) => mutate(req, (pkg, body) {
          final className = body['className'] as String? ?? pkg.defaultClassName;
          checkClassName(className);
          return {'created': _setUp(pkg, className)};
        }));

    router.post('/create-package', (Request req) async {
      final body = await readJsonBody(req);
      final project = context.projectOf(req, body);
      final name = body['name'] as String? ?? '';
      checkPackageName(name);
      final className = body['className'] as String? ?? classNameFor(name);
      checkClassName(className);
      if (project.exists(p.join(packagesDir, name))) throw BadRequest('$packagesDir/$name already exists.');
      final created = _createPackage(project, name, body['description'] as String? ?? 'Assets');
      final pkg = AssetPackage(project, name);
      created.addAll(_setUp(pkg, className));
      final written = _sync(pkg);
      return jsonResponse({
        'report': {'created': created, 'written': written, 'next': 'Run `flutter pub get` in the project.'},
        'package': _State(pkg).toJson(usages: true),
      });
    });

    router.post('/upload', (Request req) => mutate(req, (pkg, body) {
          final folder = pkg.checkAssetPath(body['folder'] as String? ?? assetsDir, allowRoot: true);
          final overwrite = body['overwrite'] == true;
          final files = [for (final f in body['files'] as List? ?? const []) (f as Map).cast<String, Object?>()];
          if (files.isEmpty) throw BadRequest('No files.');
          final targets = [for (final f in files) pkg.fileAt(p.posix.join(folder, f['name'] as String? ?? ''))];
          final existing = [for (final t in targets) if (t.existsSync()) p.basename(t.path)];
          if (existing.isNotEmpty && !overwrite) throw BadRequest('Already exists: ${existing.join(', ')}');
          for (final (i, f) in files.indexed) {
            targets[i].parent.createSync(recursive: true);
            targets[i].writeAsBytesSync(base64Decode(f['data'] as String? ?? ''));
          }
          return {'added': [for (final t in targets) pkg.project.relative(t.path)], 'replaced': existing};
        }));

    router.post('/folder', (Request req) => mutate(req, (pkg, body) {
          final rel = pkg.checkAssetPath(body['path'] as String? ?? '');
          final d = pkg.project.dir(p.join(pkg.dir, rel));
          if (d.existsSync()) throw BadRequest('$rel already exists.');
          d.createSync(recursive: true);
          return {'created': [p.join(pkg.dir, rel)]};
        }));

    router.post('/rename', (Request req) => mutate(req, (pkg, body) {
          final from = pkg.checkAssetPath(body['from'] as String? ?? '');
          final to = pkg.checkAssetPath(body['to'] as String? ?? '');
          if (from == to) return {};
          if (p.posix.isWithin(from, to)) throw BadRequest('Cannot move a folder into itself.');
          final source = pkg.project.resolve(p.join(pkg.dir, from));
          final target = pkg.project.resolve(p.join(pkg.dir, to));
          final type = FileSystemEntity.typeSync(source);
          if (type == FileSystemEntityType.notFound) throw BadRequest('Not found: $from');
          if (FileSystemEntity.typeSync(target) != FileSystemEntityType.notFound) {
            throw BadRequest('Already exists: $to');
          }

          String moved(String f) => f == from ? to : (p.posix.isWithin(from, f) ? p.posix.join(to, p.posix.relative(f, from: from)) : f);
          final before = {for (final c in constantsFor(pkg, pkg.files())) c.file: c.name};
          Directory(p.dirname(target)).createSync(recursive: true);
          if (type == FileSystemEntityType.directory) {
            Directory(source).renameSync(target);
          } else {
            File(source).renameSync(target);
          }
          final after = {for (final c in constantsFor(pkg, pkg.files())) c.file: c.name};
          final renames = <String, String>{
            for (final MapEntry(key: f, value: old) in before.entries)
              if (after[moved(f)] case final now? when now != old) old: now,
          };
          final state = _State(pkg);
          final references = body['updateReferences'] == false || state.classFile == null
              ? const <String>[]
              : updateReferences(pkg.project, state.className, renames, skipFile: state.classFile);
          return {
            'renamed': {for (final e in renames.entries) e.key: e.value},
            'references': references,
          };
        }));

    router.post('/delete', (Request req) => mutate(req, (pkg, body) {
          final paths = [for (final x in body['paths'] as List? ?? const []) pkg.checkAssetPath(x as String)];
          if (paths.isEmpty) throw BadRequest('Nothing to delete.');
          final deleted = <String>[];
          for (final rel in paths) {
            final full = pkg.project.resolve(p.join(pkg.dir, rel));
            switch (FileSystemEntity.typeSync(full)) {
              case FileSystemEntityType.directory:
                Directory(full).deleteSync(recursive: true);
              case FileSystemEntityType.notFound:
                continue;
              default:
                File(full).deleteSync();
            }
            deleted.add(p.join(pkg.dir, rel));
          }
          return {'deleted': deleted};
        }));
  }

  AssetPackage _package(Project project, String? name) {
    if (name == null || name.isEmpty) throw BadRequest('Missing "package".');
    return AssetPackage(project, name);
  }

  /// Rewrites the generated class and the pubspec list when they differ from
  /// what the files on disk call for. Returns the files written.
  List<String> _sync(AssetPackage pkg) {
    final state = _State(pkg);
    final written = <String>[];
    if (state.classFile case final file? when !state.codeInSync) {
      if (!state.generatedOnly) {
        throw BadRequest('$file has code besides the generated class; not overwriting it.');
      }
      pkg.project.file(file).writeAsStringSync(state.nextCode);
      written.add(file);
    }
    if (state.nextPubspec case final text?) {
      pkg.pubspec.writeAsStringSync(text);
      written.add(pkg.project.relative(pkg.pubspec.path));
    }
    return written;
  }

  /// Gives a package an assets/ folder and an (empty) generated class,
  /// exported from its main library. Returns the files created or changed.
  List<String> _setUp(AssetPackage pkg, String className) {
    final changed = <String>[];
    if (!pkg.assetsDirectory.existsSync()) {
      pkg.assetsDirectory.createSync(recursive: true);
      changed.add(pkg.assetsRel);
    }
    if (pkg.findClass() == null) {
      final file = pkg.project.file(pkg.defaultClassFile);
      if (file.existsSync()) throw BadRequest('${pkg.defaultClassFile} exists and is not a generated asset class.');
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(generateClass(className, const []));
      changed.add(pkg.defaultClassFile);

      final barrelRel = p.join(pkg.dir, 'lib', '${pkg.name}.dart');
      final barrel = pkg.project.file(barrelRel);
      final export = "export 'src/${pkg.name}.dart';";
      final text = barrel.existsSync() ? barrel.readAsStringSync() : '';
      if (!text.contains(export)) {
        barrel.writeAsStringSync(text.isEmpty || text.endsWith('\n') ? '$text$export\n' : '$text\n$export\n');
        changed.add(barrelRel);
      }
    }
    return changed;
  }

  /// A workspace package like the existing ones, added to the app's dependencies.
  List<String> _createPackage(Project project, String name, String description) {
    final dir = p.join(packagesDir, name);
    final rootPubspec = project.file('pubspec.yaml');
    final rootText = rootPubspec.readAsStringSync();
    final sdk = RegExp(r'^environment:\s*\n\s+sdk:\s*(.+)$', multiLine: true).firstMatch(rootText)?[1]?.trim() ?? '^3.6.0';
    project.dir(dir).createSync(recursive: true);
    project.file(p.join(dir, 'pubspec.yaml')).writeAsStringSync('''
name: $name
description: ${jsonEncode(description)}
version: 0.0.1
publish_to: 'none'

environment:
  sdk: $sdk

resolution: workspace

dependencies:
  flutter:
    sdk: flutter

flutter:
  assets:
    - assets/
''');
    final created = [p.join(dir, 'pubspec.yaml')];

    // Same lints as a sibling package.
    for (final other in AssetPackage.names(project)) {
      final options = project.file(p.join(packagesDir, other, 'analysis_options.yaml'));
      if (other != name && options.existsSync()) {
        options.copySync(project.resolve(p.join(dir, 'analysis_options.yaml')));
        created.add(p.join(dir, 'analysis_options.yaml'));
        break;
      }
    }

    // The app depends on it, next to the other local packages.
    final lines = rootText.split('\n');
    final deps = lines.indexWhere((l) => l.trimRight() == 'dependencies:');
    if (deps >= 0) {
      var insertAt = deps + 1;
      for (var i = deps + 1; i < lines.length; i++) {
        final l = lines[i];
        if (l.isNotEmpty && !l.startsWith(' ') && !l.startsWith('#')) break;
        if (RegExp(r'^\s+path:\s*packages/').hasMatch(l)) insertAt = i + 1;
      }
      lines.insertAll(insertAt, ['  $name:', '    path: $dir']);
      rootPubspec.writeAsStringSync(lines.join('\n'));
      created.add('pubspec.yaml');
    }
    return created;
  }
}

/// Everything known about one package's assets, computed from disk.
class _State {
  _State(this.pkg) {
    final found = pkg.findClass();
    classFile = found?.file;
    className = found?.className ?? pkg.defaultClassName;
    files = pkg.files();
    constants = constantsFor(pkg, files);
    nextCode = generateClass(className, constants);
    currentCode = classFile == null ? null : pkg.project.file(classFile!).readAsStringSync();
    generatedOnly = currentCode == null || isGeneratedOnly(currentCode!);

    final pubspecText = pkg.pubspec.readAsStringSync();
    pubspecEntries = readAssetEntries(pubspecText);
    var wanted = pkg.wantedEntries();
    if (wanted.isEmpty && pkg.assetsDirectory.existsSync()) wanted = ['$assetsDir/'];
    wantedEntries = wanted;
    // Packages without a generated class aren't managed yet (see /setup).
    nextPubspec = classFile != null ? syncAssetEntries(pubspecText, wanted) : null;
  }

  final AssetPackage pkg;
  String? classFile;
  late final String className;
  late final List<String> files;
  late final List<AssetConstant> constants;
  late final String nextCode;
  String? currentCode;
  late final bool generatedOnly;
  List<String>? pubspecEntries;
  late final List<String> wantedEntries;
  String? nextPubspec;

  bool get codeInSync => classFile == null || currentCode == nextCode;
  bool get inSync => codeInSync && nextPubspec == null;

  Map<String, Object?> toJson({bool usages = false}) {
    final counts = usages && classFile != null
        ? countUsages(pkg.project, className, skipFile: classFile)
        : const <String, int>{};
    final next = {for (final c in constants) c.name};
    final removed = currentCode == null ? const <String>{} : declaredConstants(currentCode!).difference(next);
    return {
      'name': pkg.name,
      'dir': pkg.dir,
      'hasAssets': pkg.hasAssets,
      'className': className,
      'classFile': classFile,
      'setUp': classFile != null,
      'generatedOnly': generatedOnly,
      'folders': pkg.folders(),
      'assets': [
        for (final c in constants)
          {
            'path': c.file,
            'projectPath': p.join(pkg.dir, c.file),
            'constant': c.name,
            'value': c.value,
            'size': pkg.project.file(p.join(pkg.dir, c.file)).lengthSync(),
            'usages': counts[c.name] ?? 0,
          },
      ],
      'code': {'current': currentCode, 'next': nextCode, 'inSync': codeInSync},
      'pubspec': {'current': pubspecEntries, 'wanted': wantedEntries, 'inSync': nextPubspec == null},
      // Constants the regenerated class won't have but the code still uses.
      'broken': [
        for (final name in removed)
          if ((counts[name] ?? 0) > 0) {'constant': name, 'usages': counts[name]},
      ],
      'inSync': inSync,
    };
  }
}
