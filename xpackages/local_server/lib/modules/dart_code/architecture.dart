import 'dart:convert';
import 'dart:io';

import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;

import 'outline.dart';

/// Where each layer lives and how things are named. Defaults match smartpad;
/// a project can override any key in `.local_server/dart_code.json`.
class Recipe {
  Recipe({
    this.repositoryDir = 'lib/src/domain/repositories',
    this.repositorySuffix = 'Repository',
    this.repositoryImplDir = 'lib/src/data/repositories',
    this.datasourceDir = 'lib/src/data/i_datasource',
    this.datasourceSuffix = 'Datasource',
    this.datasourceImplDir = 'lib/src/data/datasource',
    this.implSuffix = 'Impl',
    this.diFile = 'lib/src/presenter/core/core_dependencies.dart',
    this.diMethod = '_init',
    this.resultImport = 'package:error_handler_with_result/error_handler_with_result.dart',
    this.scanRoots = const ['lib'],
  });

  factory Recipe.fromJson(Map<String, Object?> j) {
    final d = Recipe();
    return Recipe(
      repositoryDir: j['repositoryDir'] as String? ?? d.repositoryDir,
      repositorySuffix: j['repositorySuffix'] as String? ?? d.repositorySuffix,
      repositoryImplDir: j['repositoryImplDir'] as String? ?? d.repositoryImplDir,
      datasourceDir: j['datasourceDir'] as String? ?? d.datasourceDir,
      datasourceSuffix: j['datasourceSuffix'] as String? ?? d.datasourceSuffix,
      datasourceImplDir: j['datasourceImplDir'] as String? ?? d.datasourceImplDir,
      implSuffix: j['implSuffix'] as String? ?? d.implSuffix,
      diFile: j['diFile'] as String? ?? d.diFile,
      diMethod: j['diMethod'] as String? ?? d.diMethod,
      resultImport: j['resultImport'] as String? ?? d.resultImport,
      scanRoots: (j['scanRoots'] as List?)?.cast<String>() ?? d.scanRoots,
    );
  }

  static const configPath = '.local_server/dart_code.json';

  static Recipe load(Project project) {
    if (!project.exists(configPath)) return Recipe();
    return Recipe.fromJson(
        jsonDecode(project.file(configPath).readAsStringSync()) as Map<String, Object?>);
  }

  final String repositoryDir;
  final String repositorySuffix;
  final String repositoryImplDir;
  final String datasourceDir;
  final String datasourceSuffix;
  final String datasourceImplDir;
  final String implSuffix;
  final String diFile;

  /// Method in [diFile] whose body receives the registrations.
  final String diMethod;
  final String resultImport;
  final List<String> scanRoots;

  /// Folder → role label, used to tag files in the explorer.
  Map<String, String> get roles => {
        repositoryDir: 'repository',
        repositoryImplDir: 'repository impl',
        datasourceDir: 'datasource',
        datasourceImplDir: 'datasource impl',
        diFile: 'dependency injection',
      };

  String? roleOf(String path) {
    for (final MapEntry(key: dir, value: role) in roles.entries) {
      if (path == dir || p.isWithin(dir, path)) return role;
    }
    return null;
  }

  Map<String, Object?> toJson() => {
        'repositoryDir': repositoryDir,
        'repositorySuffix': repositorySuffix,
        'repositoryImplDir': repositoryImplDir,
        'datasourceDir': datasourceDir,
        'datasourceSuffix': datasourceSuffix,
        'datasourceImplDir': datasourceImplDir,
        'implSuffix': implSuffix,
        'diFile': diFile,
        'diMethod': diMethod,
        'resultImport': resultImport,
        'scanRoots': scanRoots,
        'configPath': configPath,
      };
}

/// Every Dart file under the recipe's scan roots, parsed.
class CodeIndex {
  CodeIndex(this.files);

  final List<FileOutline> files;

  static CodeIndex scan(Project project, Recipe recipe) {
    final files = <FileOutline>[];
    for (final root in recipe.scanRoots) {
      final dir = project.dir(root);
      if (!dir.existsSync()) continue;
      for (final f in dir.listSync(recursive: true, followLinks: false)) {
        if (f is File && f.path.endsWith('.dart')) {
          files.add(outlineFile(f, project.relative(f.path)));
        }
      }
    }
    files.sort((a, b) => a.path.compareTo(b.path));
    return CodeIndex(files);
  }

  /// Adds / replaces a file (e.g. one that is only being previewed).
  CodeIndex withFile(FileOutline outline) =>
      CodeIndex([...files.where((f) => f.path != outline.path), outline]);

  FileOutline? fileByPath(String path) {
    for (final f in files) {
      if (f.path == path) return f;
    }
    return null;
  }

  (FileOutline, TypeDecl)? find(String name) {
    for (final f in files) {
      final d = f.find(name);
      if (d != null) return (f, d);
    }
    return null;
  }

  /// Classes that `implements` (or extend) [name], best match first.
  List<(FileOutline, TypeDecl)> implementersOf(String name, {String? preferred}) {
    bool matches(String type) => type == name || type.startsWith('$name<');
    final found = [
      for (final f in files)
        for (final d in f.declarations)
          if (d.kind == 'class' &&
              !d.modifiers.contains('abstract') &&
              (d.implementsTypes.any(matches) || (d.extendsType != null && matches(d.extendsType!))))
            (f, d),
    ];
    found.sort((a, b) => (a.$2.name == preferred ? 0 : 1).compareTo(b.$2.name == preferred ? 0 : 1));
    return found;
  }

  /// Files that register [type] with get_it (`registerFactory<T>`, ...).
  List<String> registrationsOf(String type) {
    final re = RegExp('\\.register\\w*<${RegExp.escape(type)}>\\s*\\(');
    return [
      for (final f in files)
        if (f.source.contains('register') && re.hasMatch(f.source)) f.path,
    ];
  }
}

String snakeCase(String name) => name
    .replaceAllMapped(RegExp(r'(?<=[a-z0-9])([A-Z])'), (m) => '_${m[1]}')
    .replaceAllMapped(RegExp(r'(?<=[A-Z])([A-Z][a-z])'), (m) => '_${m[1]}')
    .toLowerCase();

/// `Future<Result<T>>` → `Future<T>`, `Result<T>` → `T`, `Result` → `void`.
String unwrapResult(String? type) {
  if (type == null) return 'dynamic';
  final t = type.replaceAll(' ', '');
  for (final wrapper in ['Future', 'FutureOr', 'Stream']) {
    final m = RegExp('^$wrapper<Result(?:<(.*)>)?>(\\??)\$').firstMatch(t);
    if (m != null) return '$wrapper<${_spaced(m[1] ?? 'void')}>${m[2]}';
  }
  final m = RegExp(r'^Result(?:<(.*)>)?(\??)$').firstMatch(t);
  if (m != null) return _spaced(m[1] ?? 'void');
  return type;
}

String _spaced(String t) => t.replaceAll(',', ', ');

/// Status of one repository across all layers.
class RepositoryStatus {
  RepositoryStatus({
    required this.name,
    required this.file,
    required this.datasource,
    required this.datasourceFile,
    required this.datasourceConcrete,
    required this.datasourceImpl,
    required this.datasourceImplFile,
    required this.impl,
    required this.implFile,
    required this.repositoryRegisteredIn,
    required this.datasourceRegisteredIn,
    required this.missingInImpl,
    required this.missingInDatasource,
    required this.missingInDatasourceImpl,
    required this.syntaxErrors,
  });

  final String name;
  final String file;
  final String datasource;
  final String? datasourceFile;

  /// The datasource is a concrete class without a separate interface.
  final bool datasourceConcrete;
  final String? datasourceImpl;
  final String? datasourceImplFile;
  final String? impl;
  final String? implFile;
  final List<String> repositoryRegisteredIn;
  final List<String> datasourceRegisteredIn;
  final List<String> missingInImpl;
  final List<String> missingInDatasource;
  final List<String> missingInDatasourceImpl;
  final bool syntaxErrors;

  bool get complete =>
      datasourceFile != null &&
      datasourceImpl != null &&
      impl != null &&
      repositoryRegisteredIn.isNotEmpty &&
      datasourceRegisteredIn.isNotEmpty &&
      missingInImpl.isEmpty &&
      missingInDatasource.isEmpty &&
      missingInDatasourceImpl.isEmpty;

  Map<String, Object?> toJson() => {
        'name': name,
        'file': file,
        'datasource': datasource,
        'datasourceFile': datasourceFile,
        'datasourceConcrete': datasourceConcrete,
        'datasourceImpl': datasourceImpl,
        'datasourceImplFile': datasourceImplFile,
        'impl': impl,
        'implFile': implFile,
        'repositoryRegisteredIn': repositoryRegisteredIn,
        'datasourceRegisteredIn': datasourceRegisteredIn,
        'missingInImpl': missingInImpl,
        'missingInDatasource': missingInDatasource,
        'missingInDatasourceImpl': missingInDatasourceImpl,
        'syntaxErrors': syntaxErrors,
        'complete': complete,
      };
}

/// All repository interfaces declared in [Recipe.repositoryDir].
List<(FileOutline, TypeDecl)> repositoryInterfaces(CodeIndex index, Recipe recipe) => [
      for (final f in index.files)
        if (p.isWithin(recipe.repositoryDir, f.path))
          for (final d in f.declarations)
            if (d.isInterface && d.name.endsWith(recipe.repositorySuffix)) (f, d),
    ];

RepositoryStatus repositoryStatus(CodeIndex index, Recipe recipe, FileOutline file, TypeDecl repo) {
  final implEntry = index.implementersOf(repo.name, preferred: '${repo.name}${recipe.implSuffix}').firstOrNull;

  // The datasource is whatever the impl stores; fall back to the naming rule.
  final base = repo.name.substring(0, repo.name.length - recipe.repositorySuffix.length);
  var datasource = '$base${recipe.datasourceSuffix}';
  if (implEntry != null) {
    for (final m in implEntry.$2.members) {
      final type = m.returnType;
      if (m.kind == 'field' && type != null && type.endsWith(recipe.datasourceSuffix)) {
        datasource = type;
        break;
      }
    }
  }
  final dsEntry = index.find(datasource);
  // A concrete datasource class (no interface) is its own implementation.
  final dsConcrete = dsEntry != null && dsEntry.$2.kind == 'class' && !dsEntry.$2.modifiers.contains('abstract');
  final dsImplEntry = dsEntry == null
      ? null
      : dsConcrete
          ? dsEntry
          : index.implementersOf(datasource, preferred: '$datasource${recipe.implSuffix}').firstOrNull;

  Set<String> keys(TypeDecl? d) => {for (final m in d?.instanceApi ?? const <MemberInfo>[]) m.key};
  final repoKeys = keys(repo).toList();
  final dsKeys = keys(dsEntry?.$2);
  final missingInImpl =
      implEntry == null ? const <String>[] : repoKeys.where((k) => !keys(implEntry.$2).contains(k)).toList();
  // The datasource only needs what the generated repository methods will call.
  final needed = implEntry == null ? repoKeys : missingInImpl;
  final missingInDatasource =
      dsEntry == null ? const <String>[] : needed.where((k) => !dsKeys.contains(k)).toList();

  return RepositoryStatus(
    name: repo.name,
    file: file.path,
    datasource: datasource,
    datasourceFile: dsEntry?.$1.path,
    datasourceConcrete: dsConcrete,
    datasourceImpl: dsImplEntry?.$2.name,
    datasourceImplFile: dsImplEntry?.$1.path,
    impl: implEntry?.$2.name,
    implFile: implEntry?.$1.path,
    repositoryRegisteredIn: index.registrationsOf(repo.name),
    datasourceRegisteredIn: index.registrationsOf(datasource),
    missingInImpl: missingInImpl,
    missingInDatasource: missingInDatasource,
    missingInDatasourceImpl: dsImplEntry == null || dsConcrete
        ? const []
        : {...dsKeys, ...missingInDatasource}.where((k) => !keys(dsImplEntry.$2).contains(k)).toList(),
    syntaxErrors: file.hasErrors,
  );
}
