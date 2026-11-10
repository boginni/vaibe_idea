import 'dart:io';

import 'package:analyzer/dart/ast/ast.dart';
import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;

import 'architecture.dart';
import 'outline.dart';

/// One file the scaffold wants to create or modify.
class PlannedChange {
  PlannedChange(this.path, this.action, this.content, {this.before, this.reason = ''});

  final String path;

  /// `create`, `modify` or `delete`.
  final String action;
  final String content;
  final String? before;
  final String reason;

  Map<String, Object?> toJson() =>
      {'path': path, 'action': action, 'content': content, 'before': before, 'reason': reason};
}

class ScaffoldPlan {
  ScaffoldPlan(this.repository);

  final String repository;
  final List<PlannedChange> changes = [];
  final List<String> warnings = [];

  /// Merges edits to the same file so each path appears once.
  void put(PlannedChange change) {
    final i = changes.indexWhere((c) => c.path == change.path);
    if (i < 0) {
      changes.add(change);
    } else {
      final old = changes[i];
      changes[i] = PlannedChange(change.path, old.action, change.content,
          before: old.before, reason: '${old.reason}; ${change.reason}');
    }
  }

  String? pending(String path) {
    for (final c in changes) {
      if (c.path == path) return c.content;
    }
    return null;
  }

  Map<String, Object?> toJson() => {
        'repository': repository,
        'changes': [for (final c in changes) c.toJson()],
        'warnings': warnings,
      };
}

// ---------------------------------------------------------------------------
// Planning
// ---------------------------------------------------------------------------

/// Works out everything needed so [repositoryName] has a datasource
/// interface + impl, a repository impl, all members, and DI registrations.
/// Nothing is written; see [applyPlan].
ScaffoldPlan planRepository(Project project, CodeIndex index, Recipe recipe, String repositoryName,
    {ScaffoldPlan? into}) {
  final plan = into ?? ScaffoldPlan(repositoryName);
  final entry = index.find(repositoryName);
  if (entry == null) throw BadRequest('Class $repositoryName not found under ${recipe.scanRoots}.');
  final (repoFile, repo) = entry;
  if (repoFile.hasErrors) {
    plan.warnings.add('${repoFile.path} has syntax errors; fix them first: ${repoFile.errors.first}');
    return plan;
  }
  final status = repositoryStatus(index, recipe, repoFile, repo);
  final api = repo.instanceApi.toList();
  final dsName = status.datasource;

  // Members the repository impl will forward, i.e. what the datasource must offer.
  final forwarded = status.impl == null ? api : api.where((m) => status.missingInImpl.contains(m.key)).toList();

  // 1. Datasource interface.
  final dsPath = status.datasourceFile ?? p.join(recipe.datasourceDir, '${snakeCase(dsName)}.dart');
  if (status.datasourceFile == null) {
    plan.put(PlannedChange(dsPath, 'create', _file(
      imports: _carryImports(repoFile, dsPath, drop: {recipe.resultImport}),
      body: 'abstract class $dsName {\n${forwarded.map(_datasourceMember).join('\n\n')}\n}\n',
    ), reason: 'datasource interface'));
  } else if (status.missingInDatasource.isNotEmpty) {
    final members = forwarded.where((m) => status.missingInDatasource.contains(m.key));
    _appendMembers(project, plan, index, dsPath, dsName,
        members.map(status.datasourceConcrete ? _datasourceImplMember : _datasourceMember),
        imports: _carryImports(repoFile, dsPath, drop: {recipe.resultImport}),
        reason: 'add ${status.missingInDatasource.join(', ')} to $dsName');
  }

  // 2. Datasource impl.
  final dsImplName = status.datasourceImpl ?? '$dsName${recipe.implSuffix}';
  final dsImplPath = status.datasourceImplFile ?? p.join(recipe.datasourceImplDir, '${snakeCase(dsName)}_impl.dart');
  if (status.datasourceImpl == null) {
    final dsApi = {
      for (final m in index.find(dsName)?.$2.instanceApi ?? const <MemberInfo>[]) m.key: m,
      for (final m in forwarded) m.key: _unwrapped(m),
    }.values;
    plan.put(PlannedChange(dsImplPath, 'create', _file(
      imports: {
        ..._carryImports(repoFile, dsImplPath, drop: {recipe.resultImport}),
        _relative(dsImplPath, dsPath),
      },
      body: 'class $dsImplName implements $dsName {\n'
          '${dsApi.map(_datasourceImplMember).join('\n\n')}\n}\n',
    ), reason: 'datasource impl'));
  } else if (status.missingInDatasourceImpl.isNotEmpty) {
    final dsApi = {
      for (final m in index.find(dsName)?.$2.instanceApi ?? const <MemberInfo>[]) m.key: m,
      for (final m in forwarded) m.key: _unwrapped(m),
    };
    final members = status.missingInDatasourceImpl.map((k) => dsApi[k]).nonNulls;
    _appendMembers(project, plan, index, dsImplPath, dsImplName, members.map(_datasourceImplMember),
        imports: _carryImports(repoFile, dsImplPath, drop: {recipe.resultImport}),
        reason: 'add ${status.missingInDatasourceImpl.join(', ')} to $dsImplName');
  }

  // 3. Repository impl.
  final implName = status.impl ?? '$repositoryName${recipe.implSuffix}';
  final implPath = status.implFile ?? p.join(recipe.repositoryImplDir, '${snakeCase(repositoryName)}_impl.dart');
  if (status.impl == null) {
    plan.put(PlannedChange(implPath, 'create', _file(
      imports: {
        ..._carryImports(repoFile, implPath),
        _relative(implPath, repoFile.path),
        _relative(implPath, dsPath),
      },
      body: 'class $implName implements $repositoryName {\n'
          '  const $implName(this.datasource);\n\n'
          '  final $dsName datasource;\n\n'
          '${api.map((m) => _repositoryImplMember(m, 'datasource')).join('\n\n')}\n}\n',
    ), reason: 'repository impl'));
  } else if (status.missingInImpl.isNotEmpty) {
    final field = index.find(implName)?.$2.members
            .where((m) => m.kind == 'field' && m.returnType == dsName)
            .firstOrNull
            ?.name ??
        'datasource';
    final members = api.where((m) => status.missingInImpl.contains(m.key));
    _appendMembers(project, plan, index, implPath, implName, members.map((m) => _repositoryImplMember(m, field)),
        imports: _carryImports(repoFile, implPath),
        reason: 'add ${status.missingInImpl.join(', ')} to $implName');
  }

  // 4. Dependency injection.
  final registrations = <String>[];
  final diImports = <String>{};
  if (status.datasourceRegisteredIn.isEmpty) {
    registrations.add('$_getIt.registerFactory<$dsName>(${_factory(index, dsImplName)});');
    diImports..add(_relative(recipe.diFile, dsPath))..add(_relative(recipe.diFile, dsImplPath));
  }
  if (status.repositoryRegisteredIn.isEmpty) {
    registrations.add('$_getIt.registerFactory<$repositoryName>(${_factory(index, implName, defaultArgs: 1)});');
    diImports..add(_relative(recipe.diFile, repoFile.path))..add(_relative(recipe.diFile, implPath));
  }
  if (registrations.isNotEmpty) _register(project, plan, index, recipe, registrations, diImports);

  if (plan.changes.isEmpty) plan.warnings.add('$repositoryName is already complete.');
  return plan;
}

/// A brand new repository interface (+ everything [planRepository] adds).
ScaffoldPlan planNewRepository(Project project, CodeIndex index, Recipe recipe,
    {required String name, required String members, List<String> imports = const []}) {
  final base = name.trim().replaceAll(RegExp('${recipe.repositorySuffix}\$'), '');
  if (!RegExp(r'^[A-Z][A-Za-z0-9]*$').hasMatch(base)) {
    throw BadRequest('Name must be UpperCamelCase, e.g. "Customer".');
  }
  final repoName = '$base${recipe.repositorySuffix}';
  if (index.find(repoName) != null) throw BadRequest('$repoName already exists.');
  final path = p.join(recipe.repositoryDir, '${snakeCase(repoName)}.dart');
  final body = members
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .map((l) => '  ${l.endsWith(';') ? l : '$l;'}')
      .join('\n\n');
  final source = _file(
    imports: {recipe.resultImport, ...imports.where((i) => i.trim().isNotEmpty)},
    body: 'abstract interface class $repoName {\n$body\n}\n',
  );
  final outline = outlineSource(source, path);
  if (outline.hasErrors) throw BadRequest('Generated interface does not parse: ${outline.errors.first}');
  final plan = ScaffoldPlan(repoName)..put(PlannedChange(path, 'create', source, reason: 'repository interface'));
  return planRepository(project, index.withFile(outline), recipe, repoName, into: plan);
}

// ---------------------------------------------------------------------------
// Applying
// ---------------------------------------------------------------------------

/// Writes the plan, then `dart format`s every touched file and removes unused
/// imports from the new ones with `dart fix`.
Future<Map<String, Object?>> applyPlan(Project project, ScaffoldPlan plan, {bool tidy = true}) async {
  for (final c in plan.changes) {
    final f = project.file(c.path);
    if (c.action == 'create' && f.existsSync()) {
      throw BadRequest('${c.path} appeared since the preview; refresh and try again.');
    }
    if (c.action != 'create' && (!f.existsSync() || f.readAsStringSync() != c.before)) {
      throw BadRequest('${c.path} changed since the preview; refresh and try again.');
    }
  }
  for (final c in plan.changes.where((c) => c.action == 'delete')) {
    project.file(c.path).deleteSync();
  }
  for (final c in plan.changes.where((c) => c.action != 'delete')) {
    final f = project.file(c.path);
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(c.content);
  }

  final logs = <Map<String, Object?>>[];
  final kept = [for (final c in plan.changes) if (c.action != 'delete') c.path];
  if (tidy && kept.isNotEmpty) {
    final dart = Platform.resolvedExecutable;
    final created = [for (final c in plan.changes) if (c.action == 'create') c.path];
    for (final path in created) {
      logs.add(await _run(project, dart, ['fix', '--apply', '--code=unused_import', path]));
    }
    logs.add(await _run(project, dart, ['format', ...kept]));
  }
  return {'written': [for (final c in plan.changes) c.path], 'tidy': logs};
}

Future<Map<String, Object?>> _run(Project project, String exe, List<String> args) async {
  final r = await Process.run(exe, args, workingDirectory: project.root);
  return {'command': 'dart ${args.join(' ')}', 'exitCode': r.exitCode, 'output': '${r.stdout}${r.stderr}'.trim()};
}

// ---------------------------------------------------------------------------
// Code generation helpers
// ---------------------------------------------------------------------------

String _file({required Set<String> imports, required String body}) {
  final pkg = imports.where((i) => i.contains(':')).toList()..sort();
  final rel = imports.where((i) => !i.contains(':')).toList()..sort();
  final b = StringBuffer();
  for (final group in [pkg, rel]) {
    if (group.isEmpty) continue;
    for (final i in group) {
      b.writeln("import '$i';");
    }
    b.writeln();
  }
  b.write(body);
  return b.toString();
}

/// Imports of [from], re-pointed so they work from [targetPath].
Set<String> _carryImports(FileOutline from, String targetPath, {Set<String> drop = const {}}) => {
      for (final i in from.imports)
        if (!drop.contains(i.uri))
          i.isRelative ? _relative(targetPath, p.normalize(p.join(p.dirname(from.path), i.uri))) : i.uri,
    };

/// Import uri for [target] as seen from the file [from].
String _relative(String from, String target) =>
    p.posix.relative(target, from: p.dirname(from)).replaceAll(r'\', '/');

MemberInfo _unwrapped(MemberInfo m) => MemberInfo(
      kind: m.kind,
      name: m.name,
      returnType: m.kind == 'setter' ? m.returnType : unwrapResult(m.returnType),
      typeParameters: m.typeParameters,
      parametersSource: m.parametersSource,
      params: m.params,
      isStatic: m.isStatic,
      signature: m.signature,
      line: m.line,
    );

String _head(MemberInfo m) {
  final ret = m.returnType == null ? '' : '${m.returnType} ';
  return switch (m.kind) {
    'getter' => '${ret}get ${m.name}',
    'setter' => '${ret}set ${m.name}${m.parametersSource}',
    'operator' => '${ret}operator ${m.name}${m.parametersSource}',
    _ => '$ret${m.name}${m.typeParameters}${m.parametersSource}',
  };
}

String _datasourceMember(MemberInfo m) => '  ${_head(_unwrapped(m))};';

/// `@override` member that throws, for implementers we don't generate a body for.
String stubMember(MemberInfo m) => '  @override\n  ${_head(m)} => throw UnimplementedError();';

/// The member as it should look in the datasource layer (Result unwrapped).
MemberInfo unwrappedMember(MemberInfo m) => _unwrapped(m);

/// See [_appendMembers].
void appendMembers(Project project, ScaffoldPlan plan, CodeIndex index, String path, String className,
        Iterable<String> members,
        {required Set<String> imports, required String reason}) =>
    _appendMembers(project, plan, index, path, className, members, imports: imports, reason: reason);

/// Imports of [from] re-pointed for [targetPath].
Set<String> carryImports(FileOutline from, String targetPath, {Set<String> drop = const {}}) =>
    _carryImports(from, targetPath, drop: drop);

String _datasourceImplMember(MemberInfo m) {
  final u = _unwrapped(m);
  return '  @override\n  ${_head(u)} => throw UnimplementedError();';
}

/// Forwards to the datasource, wrapping in `Result` the way the project does.
String _repositoryImplMember(MemberInfo m, String field) {
  final head = '  @override\n  ${_head(m)}';
  final call = '$field.${m.name}${m.typeArguments}(${m.forwardArgs})';
  if (m.kind == 'getter') return '$head => $field.${m.name};';
  if (m.kind == 'setter') return '$head => $field.${m.name} = ${m.params.first.name};';

  final t = (m.returnType ?? '').replaceAll(' ', '');
  final asyncResult = RegExp(r'^Future<Result(?:<(.*)>)?>$').firstMatch(t);
  final syncResult = RegExp(r'^Result(?:<(.*)>)?$').firstMatch(t);
  const catchBlock = '    } catch (e, s) {\n      return Result.failureFromCatch(e, s);\n    }\n  }';
  if (asyncResult != null) {
    final isVoid = (asyncResult[1] ?? 'void') == 'void';
    return isVoid
        ? '$head async {\n    try {\n      await $call;\n      return const Result.success();\n$catchBlock'
        : '$head async {\n    try {\n      return Result.success(await $call);\n$catchBlock';
  }
  if (syncResult != null) {
    final isVoid = (syncResult[1] ?? 'void') == 'void';
    return isVoid
        ? '$head {\n    try {\n      $call;\n      return const Result.success();\n$catchBlock'
        : '$head {\n    try {\n      return Result.success($call);\n$catchBlock';
  }
  return '$head => $call;';
}

/// Placeholder for the GetIt variable; replaced with the DI method's parameter name.
const _getIt = '<getIt>';

/// `Impl.new` or `() => Impl(i.get(), ...)` depending on its constructor.
String _factory(CodeIndex index, String className, {int defaultArgs = 0}) {
  final decl = index.find(className)?.$2;
  final ctor = decl?.constructors.where((c) => c.name.isEmpty).firstOrNull;
  final positional = ctor == null
      ? defaultArgs
      : ctor.params.where((p) => !p.named && p.required).length;
  final named = ctor?.params.where((p) => p.named && p.required).map((p) => '${p.name}: $_getIt.get()') ?? const [];
  if (positional == 0 && named.isEmpty) return '$className.new';
  final args = [for (var k = 0; k < positional; k++) '$_getIt.get()', ...named];
  return '() => $className(${args.join(', ')})';
}

/// Adds [members] before the closing brace of [className] in [path].
void _appendMembers(Project project, ScaffoldPlan plan, CodeIndex index, String path, String className,
    Iterable<String> members,
    {required Set<String> imports, required String reason}) {
  final before = plan.pending(path) ?? project.file(path).readAsStringSync();
  final outline = outlineSource(before, path);
  final decl = outline.find(className);
  if (decl?.bodyEnd == null) {
    plan.warnings.add('Could not find the body of $className in $path; add ${members.length} member(s) by hand.');
    return;
  }
  var source = before.replaceRange(decl!.bodyEnd!, decl.bodyEnd!, '\n${members.join('\n\n')}\n');
  source = _addImports(outlineSource(source, path), source, imports);
  plan.put(PlannedChange(path, 'modify', source, before: project.file(path).readAsStringSync(), reason: reason));
}

/// Inserts registrations at the end of [Recipe.diMethod].
void _register(Project project, ScaffoldPlan plan, CodeIndex index, Recipe recipe, List<String> lines,
    Set<String> imports) {
  if (!project.exists(recipe.diFile)) {
    plan.warnings.add('DI file ${recipe.diFile} not found; register by hand:\n${lines.join('\n')}');
    return;
  }
  final before = plan.pending(recipe.diFile) ?? project.file(recipe.diFile).readAsStringSync();
  final outline = outlineSource(before, recipe.diFile);
  MethodDeclaration? method;
  for (final c in outline.unit.declarations.whereType<ClassDeclaration>()) {
    for (final m in c.body.members.whereType<MethodDeclaration>()) {
      if (m.name.lexeme == recipe.diMethod) method = m;
    }
  }
  final body = method?.body;
  if (body is! BlockFunctionBody) {
    plan.warnings.add('Method ${recipe.diMethod} not found in ${recipe.diFile}; register by hand:\n${lines.join('\n')}');
    return;
  }
  // Use the method's own GetIt parameter name.
  final getIt = method!.parameters?.parameters.firstOrNull?.name?.lexeme ?? 'i';
  final code = lines.map((l) => '    ${l.replaceAll(_getIt, getIt)}').join('\n');
  final at = body.block.rightBracket.offset;
  var source = before.replaceRange(at, at, '\n    // -- added by local_server dart-code\n$code\n  ');
  source = _addImports(outlineSource(source, recipe.diFile), source, imports);
  plan.put(PlannedChange(recipe.diFile, 'modify', source,
      before: project.file(recipe.diFile).readAsStringSync(), reason: 'register in DI'));
}

/// Adds missing imports, keeping each group (package / relative) sorted.
String _addImports(FileOutline outline, String source, Set<String> uris) {
  final existing = outline.imports;
  final have = {for (final i in existing) i.uri};
  final inserts = <(int, String)>[];
  for (final uri in uris.where((u) => !have.contains(u))) {
    final relative = !uri.contains(':');
    final group = existing.where((i) => i.isRelative == relative).toList();
    final next = group.where((i) => i.uri.compareTo(uri) > 0).firstOrNull;
    final line = "import '$uri';";
    if (next != null) {
      inserts.add((next.offset, '$line\n'));
    } else if (group.isNotEmpty) {
      inserts.add((group.last.end, '\n$line'));
    } else if (existing.isNotEmpty) {
      inserts.add((existing.last.end, '\n${relative ? '\n' : ''}$line'));
    } else {
      inserts.add((0, '$line\n\n'));
    }
  }
  // Same offset → keep alphabetical order; apply from the end of the file.
  inserts.sort((a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : b.$2.compareTo(a.$2));
  var out = source;
  for (final (offset, text) in inserts) {
    out = out.replaceRange(offset, offset, text);
  }
  return out;
}
