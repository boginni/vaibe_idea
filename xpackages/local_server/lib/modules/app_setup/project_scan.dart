import 'dart:io';

import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;

/// Where the presenter layer lives (the layout smartpad uses).
const presenterRoot = 'lib/src/presenter';
const corePath = '$presenterRoot/core';

/// A route that has child routes: `class XRoutes extends CustomGoRoute` in
/// `<dir>/<snake>_routes.dart`, or the app's root list in core_routes.dart.
class RouteGroup {
  RouteGroup({
    required this.id,
    required this.label,
    required this.file,
    required this.featuresDir,
    this.configClass,
    this.basePath,
    this.chain = const [],
  });

  /// The group's own path segment (`shell`).
  final String? basePath;

  /// `core` for the root list, else the group's file.
  final String id;
  final String label;

  /// File holding the list new routes are added to.
  final String file;

  /// Where features of this group go (`<dir>/routes` or the presenter root).
  final String featuresDir;

  /// `ShellRouteConfig`: its `basePath` prefixes child paths. Null for the root.
  final String? configClass;

  /// Config classes from the outermost group down to this one, with the files
  /// declaring them: child paths are `/${A.basePath}/${B.basePath}/...`.
  final List<({String configClass, String file, String basePath})> chain;

  bool get isRoot => configClass == null;

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'file': file,
    'featuresDir': featuresDir,
    'configClass': configClass,
    'path': isRoot ? '/' : '/${chain.map((c) => c.basePath).join('/')}',
  };
}

/// What exists in the project that generated code builds on.
class ProjectScan {
  ProjectScan(this.project) {
    _scan();
  }

  final Project project;

  final groups = <RouteGroup>[];

  /// `ClassName` → import target: a project-relative file, or `package:...`.
  final types = <String, String>{};

  /// Helpers generated code may use, by class name → file.
  String? coreDependencies;
  String? responsiveBuilder;
  String? genericLoading;
  String? genericFailure;

  /// Existing features: `<x>_route.dart` / `<x>_routes.dart` files.
  final features = <String>[];

  String? packageName;
  final dependencies = <String>{};

  static final _classDecl = RegExp(
    r'^(?:abstract\s+|sealed\s+|final\s+|base\s+|interface\s+|mixin\s+)*(?:class|mixin|enum|typedef|extension\s+type)\s+([A-Z]\w*)',
    multiLine: true,
  );

  void _scan() {
    final pubspec = project.file('pubspec.yaml').readAsStringSync();
    packageName = RegExp(r'^name:\s*(\S+)', multiLine: true).firstMatch(pubspec)?[1];
    for (final m in RegExp(r'^  ([a-z_][a-z0-9_]*):', multiLine: true).allMatches(pubspec)) {
      dependencies.add(m[1]!);
    }

    final lib = project.dir('lib');
    if (lib.existsSync()) {
      for (final f in lib.listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart') || f.path.endsWith('.g.dart')) continue;
        final rel = project.relative(f.path);
        final text = f.readAsStringSync();
        for (final m in _classDecl.allMatches(text)) {
          types.putIfAbsent(m[1]!, () => rel);
        }
        if (rel.startsWith(presenterRoot) && RegExp(r'_routes?\.dart$').hasMatch(rel)) features.add(rel);
      }
    }
    // Local packages: types are reached through the package's main library.
    final packages = project.dir('packages');
    if (packages.existsSync()) {
      for (final pkg in packages.listSync().whereType<Directory>()) {
        final name = p.basename(pkg.path);
        final pkgLib = Directory(p.join(pkg.path, 'lib'));
        if (!pkgLib.existsSync() || !File(p.join(pkgLib.path, '$name.dart')).existsSync()) continue;
        for (final f in pkgLib.listSync(recursive: true).whereType<File>()) {
          if (!f.path.endsWith('.dart')) continue;
          for (final m in _classDecl.allMatches(f.readAsStringSync())) {
            types.putIfAbsent(m[1]!, () => 'package:$name/$name.dart');
          }
        }
      }
    }
    features.sort();

    coreDependencies = _local('CoreDependencies');
    responsiveBuilder = _local('ResponsiveBuilder');
    genericLoading = _local('GenericLoadingStatePage');
    genericFailure = _local('GenericFailureStatePage');

    _scanGroups();
  }

  String? _local(String type) {
    final t = types[type];
    return t == null || t.startsWith('package:') ? null : t;
  }

  void _scanGroups() {
    final core = project.file('$corePath/core_routes.dart');
    if (core.existsSync()) {
      groups.add(RouteGroup(id: 'core', label: 'App (top level)', file: '$corePath/core_routes.dart', featuresDir: presenterRoot));
    }
    final found = <({String file, String routesClass, String configClass, String dir, String basePath})>[];
    final root = project.dir(presenterRoot);
    if (!root.existsSync()) return;
    for (final f in root.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('_routes.dart') || p.basename(f.path) == 'core_routes.dart') continue;
      final text = f.readAsStringSync();
      final routes = RegExp(r'class\s+(\w+)\s+extends\s+CustomGoRoute').firstMatch(text)?[1];
      final config = RegExp(r'class\s+(\w+RouteConfig)\s+extends\s+AppRouteConfig').firstMatch(text)?[1];
      if (routes == null || config == null || !text.contains('get routes')) continue;
      final rel = project.relative(f.path);
      final base = RegExp(r"basePath\s*=\s*'([^']*)'").firstMatch(text)?[1] ?? '?';
      found.add((file: rel, routesClass: routes, configClass: config, dir: p.dirname(rel), basePath: base));
    }
    found.sort((a, b) => a.file.compareTo(b.file));
    for (final g in found) {
      // Outer groups are the ones whose folder contains this one.
      final outer = [for (final o in found) if (o != g && p.isWithin(o.dir, g.dir)) o]
        ..sort((a, b) => a.dir.length.compareTo(b.dir.length));
      groups.add(
        RouteGroup(
          id: g.file,
          label: g.routesClass,
          file: g.file,
          featuresDir: '${g.dir}/routes',
          configClass: g.configClass,
          basePath: g.basePath,
          chain: [
            for (final o in outer) (configClass: o.configClass, file: o.file, basePath: o.basePath),
            (configClass: g.configClass, file: g.file, basePath: g.basePath),
          ],
        ),
      );
    }
  }

  RouteGroup group(String? id) {
    final g = groups.where((g) => g.id == (id ?? 'core')).firstOrNull;
    if (g == null) throw BadRequest('Unknown route group: $id');
    return g;
  }

  Map<String, Object?> toJson() => {
    'packageName': packageName,
    'presenterRoot': presenterRoot,
    'hasPresenter': project.exists(presenterRoot),
    'groups': [for (final g in groups) g.toJson()],
    'features': features,
    'helpers': {
      'coreDependencies': coreDependencies,
      'responsiveBuilder': responsiveBuilder,
      'genericLoading': genericLoading,
      'genericFailure': genericFailure,
    },
    'packages': {
      for (final d in ['custom_go_router', 'go_router', 'get_it']) d: dependencies.contains(d),
    },
  };
}

// --- naming ---------------------------------------------------------------------

/// `PdvVisitaMaterial` → `pdv_visita_material`.
String snakeCase(String s) => s
    .replaceAllMapped(RegExp('([a-z0-9])([A-Z])'), (m) => '${m[1]}_${m[2]}')
    .replaceAllMapped(RegExp('([A-Z])([A-Z][a-z])'), (m) => '${m[1]}_${m[2]}')
    .toLowerCase();

/// `pdv_visita` / `PdvVisita` → `pdvVisita`.
String lowerCamel(String s) {
  final pascal = pascalCase(s);
  return pascal.isEmpty ? pascal : pascal[0].toLowerCase() + pascal.substring(1);
}

/// `pdv_visita` / `pdvVisita` → `PdvVisita`.
String pascalCase(String s) => s
    .split(RegExp(r'[_\s-]+'))
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1))
    .join();

/// Import directive for [target] (project file or `package:`) from [fromFile].
String importFor(String fromFile, String target) =>
    target.startsWith('package:') || target.startsWith('dart:')
    ? "import '$target';"
    : "import '${p.posix.relative(target, from: p.posix.dirname(fromFile))}';";

/// Sorted import block: dart:, then package:, then relative.
String importBlock(String fromFile, Iterable<String> targets) {
  final lines = {for (final t in targets) importFor(fromFile, t)}.toList();
  int rank(String l) => l.contains("'dart:") ? 0 : (l.contains("'package:") ? 1 : 2);
  final groups = <int, List<String>>{};
  for (final l in lines) {
    (groups[rank(l)] ??= []).add(l);
  }
  return [
    for (final r in [0, 1, 2])
      if (groups[r] case final g?) (g..sort()).join('\n'),
  ].join('\n\n');
}

const builtInTypes = {
  'String', 'int', 'double', 'num', 'bool', 'List', 'Map', 'Set', 'Iterable', 'DateTime', 'Duration', //
  'Object', 'dynamic', 'void', 'Future', 'Stream', 'Uri', 'Function', 'Never', 'Record', 'BigInt',
  'Color', 'Widget', 'TextEditingController', 'ScrollController', 'FocusNode', 'ThemeMode', 'Locale',
};

/// Type names used in [type] (`List<PdvModel>?` → `PdvModel`), minus built-ins.
Iterable<String> referencedTypes(String type) =>
    RegExp(r'\b[A-Z]\w*').allMatches(type).map((m) => m[0]!).where((t) => !builtInTypes.contains(t));
