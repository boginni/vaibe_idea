import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:local_server/local_server.dart';

import 'architecture.dart';
import 'outline.dart';
import 'resolved.dart';

typedef Decl = (FileOutline, TypeDecl);

/// One repository and every class that makes up its layers.
class RepositoryGraph {
  RepositoryGraph({
    required this.repo,
    required this.status,
    required this.impls,
    required this.datasource,
    required this.datasourceImpls,
  });

  final Decl repo;
  final RepositoryStatus status;

  /// Every concrete class implementing the repository; the primary impl first.
  final List<Decl> impls;
  final Decl? datasource;

  /// Every concrete datasource implementation (the datasource itself when
  /// it's a concrete class).
  final List<Decl> datasourceImpls;

  Decl? get primaryImpl => impls.firstOrNull;
  bool get datasourceConcrete => status.datasourceConcrete;

  /// Files of every layer, for "is this a caller or part of the repository?".
  Set<String> get layerFiles => {
        repo.$1.path,
        for (final d in impls) d.$1.path,
        ?datasource?.$1.path,
        for (final d in datasourceImpls) d.$1.path,
      };

  Set<String> get layerClasses => {
        repo.$2.name,
        for (final d in impls) d.$2.name,
        ?datasource?.$2.name,
        for (final d in datasourceImpls) d.$2.name,
      };
}

RepositoryGraph graphOf(CodeIndex index, Recipe recipe, String name) {
  final entry = index.find(name);
  if (entry == null || !entry.$2.isInterface) throw BadRequest('Repository interface $name not found.');
  final status = repositoryStatus(index, recipe, entry.$1, entry.$2);
  final impls = index.implementersOf(name, preferred: status.impl);
  final ds = index.find(status.datasource);
  final dsImpls = ds == null
      ? <Decl>[]
      : status.datasourceConcrete
          ? [ds]
          : index.implementersOf(ds.$2.name, preferred: status.datasourceImpl);
  return RepositoryGraph(repo: entry, status: status, impls: impls, datasource: ds, datasourceImpls: dsImpls);
}

MemberInfo? memberOf(TypeDecl decl, String name) =>
    decl.members.where((m) => m.kind != 'constructor' && m.key == name).firstOrNull;

/// How a repository impl method reaches the datasource.
class Forwarding {
  Forwarding(this.kind, this.targets);

  /// `forward` (calls datasource.sameName once), `renamed` (calls one
  /// datasource method with another name), `composed` (several calls or
  /// none of the above) or `none` (doesn't call the datasource).
  final String kind;
  final List<String> targets;

  /// The datasource member that follows this repository member, if any.
  String? get target => kind == 'forward' || kind == 'renamed' ? targets.single : null;

  Map<String, Object?> toJson() => {'kind': kind, 'targets': targets};
}

Forwarding forwardingOf(RepositoryGraph g, MemberInfo member) {
  final impl = g.primaryImpl;
  final ds = g.datasource;
  if (impl == null || ds == null) return Forwarding('none', const []);
  final fields = {
    for (final m in impl.$2.members)
      if (m.kind == 'field' && m.returnType?.replaceAll('?', '') == ds.$2.name) m.name,
  };
  MethodDeclaration? method;
  for (final c in impl.$1.unit.declarations.whereType<ClassDeclaration>()) {
    if (c.namePart.typeName.lexeme != impl.$2.name) continue;
    final body = c.body;
    if (body is! BlockClassBody) continue;
    for (final m in body.members.whereType<MethodDeclaration>()) {
      if ((m.isSetter ? '${m.name.lexeme}=' : m.name.lexeme) == member.key) method = m;
    }
  }
  if (method == null) return Forwarding('none', const []);
  final calls = _DatasourceCalls(fields);
  method.body.accept(calls);
  final names = calls.names;
  if (names.isEmpty) return Forwarding('none', const []);
  if (names.length == 1) {
    final only = names.single;
    return Forwarding(only == member.name ? 'forward' : 'renamed', [only]);
  }
  return Forwarding('composed', names.toSet().toList());
}

class _DatasourceCalls extends RecursiveAstVisitor<void> {
  _DatasourceCalls(this.fields);

  final Set<String> fields;
  final names = <String>[];

  bool _isField(Expression? e) =>
      (e is SimpleIdentifier && fields.contains(e.name)) ||
      (e is PropertyAccess && e.target is ThisExpression && fields.contains(e.propertyName.name));

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (_isField(node.target)) names.add(node.methodName.name);
    super.visitMethodInvocation(node);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    if (fields.contains(node.prefix.name)) names.add(node.identifier.name);
    super.visitPrefixedIdentifier(node);
  }
}

String _norm(String? s) => (s ?? '').replaceAll(RegExp(r'\s+'), '').replaceAll(',)', ')').replaceAll(',}', '}');

/// Whether [actual] has the same signature as [expected] (return type and
/// parameters, ignoring whitespace and trailing commas).
bool sameSignature(MemberInfo expected, MemberInfo actual) =>
    _norm(expected.returnType) == _norm(actual.returnType) &&
    _norm(expected.parametersSource) == _norm(actual.parametersSource) &&
    _norm(expected.typeParameters) == _norm(actual.typeParameters);

/// What one layer has for a repository member.
Map<String, Object?> _layer(Decl? decl, String? memberName, {MemberInfo? expected, bool unwrap = false}) {
  if (decl == null) return {'present': false};
  final m = memberName == null ? null : memberOf(decl.$2, memberName);
  final base = {'class': decl.$2.name, 'file': decl.$1.path};
  if (m == null) return {...base, 'present': false, 'member': memberName};
  final want = expected == null ? null : (unwrap ? _unwrapMember(expected) : expected);
  return {
    ...base,
    'present': true,
    'member': m.name,
    'line': m.line,
    'signature': m.signature,
    'matches': want == null || sameSignature(want, m),
    'source': decl.$1.source.substring(m.offset, m.end),
  };
}

MemberInfo _unwrapMember(MemberInfo m) => MemberInfo(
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

/// Keys (see [elementKey]) of [member] in the interface and every impl.
List<String> repositoryMemberKeys(RepositoryGraph g, String member) => [
      '${g.repo.$1.path}#${g.repo.$2.name}.$member',
      for (final (f, d) in g.impls) '${f.path}#${d.name}.$member',
    ];

List<String> datasourceMemberKeys(RepositoryGraph g, String member) => {
      if (g.datasource case final ds?) '${ds.$1.path}#${ds.$2.name}.$member',
      for (final (f, d) in g.datasourceImpls) '${f.path}#${d.name}.$member',
    }.toList();

/// Members that differ from the interface in some layer (the "drift").
List<Map<String, Object?>> driftOf(RepositoryGraph g) {
  final out = <Map<String, Object?>>[];
  for (final m in g.repo.$2.instanceApi) {
    final fwd = forwardingOf(g, m);
    final layers = <String>[
      for (final (_, d) in g.impls)
        if (memberOf(d, m.key) case final x? when !sameSignature(m, x)) d.name,
      if (fwd.target case final t?) ...[
        if (g.datasource case final ds? when !g.datasourceConcrete)
          if (memberOf(ds.$2, t) case final x? when !sameSignature(_rename(_unwrapMember(m), t), x)) ds.$2.name,
        for (final (_, d) in g.datasourceImpls)
          if (memberOf(d, t) case final x? when !sameSignature(_rename(_unwrapMember(m), t), x)) d.name,
      ],
    ];
    if (layers.isNotEmpty) out.add({'member': m.key, 'layers': layers});
  }
  return out;
}

MemberInfo _rename(MemberInfo m, String name) => MemberInfo(
      kind: m.kind,
      name: name,
      returnType: m.returnType,
      typeParameters: m.typeParameters,
      parametersSource: m.parametersSource,
      params: m.params,
      isStatic: m.isStatic,
      signature: m.signature,
      line: m.line,
    );

/// Everything the entity view shows for one repository.
Map<String, Object?> entityJson(RepositoryGraph g, ResolvedIndex resolved) {
  final (repoFile, repo) = g.repo;
  final layerFiles = g.layerFiles;
  final layerClasses = g.layerClasses;

  Map<String, Object?> declJson(Decl d, {bool primary = false}) =>
      {'name': d.$2.name, 'file': d.$1.path, 'line': d.$2.line, 'primary': primary};

  final members = <Map<String, Object?>>[];
  final callsByClass = <String, Map<String, List<Map<String, Object?>>>>{};
  for (final m in repo.instanceApi) {
    final fwd = forwardingOf(g, m);
    final dsMember = fwd.target ?? m.key;
    final callers = [
      for (final key in repositoryMemberKeys(g, m.key))
        for (final o in resolved.references(key))
          if (!layerFiles.contains(o.path)) o,
    ]..sort((a, b) => a.path != b.path ? a.path.compareTo(b.path) : a.line.compareTo(b.line));
    for (final o in callers) {
      ((callsByClass[o.enclosingClass ?? o.path] ??= {})[m.key] ??= []).add(o.toJson());
    }
    members.add({
      'name': m.name,
      'key': m.key,
      'kind': m.kind,
      'signature': m.signature,
      'returnType': m.returnType,
      'params': [for (final x in m.params) x.toJson()],
      'line': m.line,
      'source': repoFile.source.substring(m.offset, m.end),
      'forwarding': fwd.toJson(),
      'callers': [for (final o in callers) o.toJson()],
      'layers': {
        'impls': [for (final d in g.impls) _layer(d, m.key, expected: m)],
        'datasource': g.datasourceConcrete
            ? {'present': true, 'concrete': true}
            : _layer(g.datasource, dsMember, expected: fwd.target == null ? null : _rename(m, dsMember), unwrap: true),
        'datasourceImpls': [
          for (final d in g.datasourceImpls)
            _layer(d, dsMember, expected: fwd.target == null ? null : _rename(m, dsMember), unwrap: true),
        ],
      },
    });
  }

  // Classes that mention the repository type without calling it (fields,
  // constructor params, DI) are consumers too.
  final typeRefs = [
    for (final o in resolved.references('${repoFile.path}#${repo.name}'))
      if (!layerClasses.contains(o.enclosingClass) && !layerFiles.contains(o.path)) o,
  ];
  final consumerPaths = <String, String>{};
  for (final o in typeRefs) {
    callsByClass.putIfAbsent(o.enclosingClass ?? o.path, () => {});
    consumerPaths[o.enclosingClass ?? o.path] ??= o.path;
  }
  for (final calls in callsByClass.entries) {
    final first = calls.value.values.expand((l) => l).firstOrNull;
    if (first != null) consumerPaths[calls.key] ??= first['path'] as String;
  }

  return {
    'name': repo.name,
    'file': repoFile.path,
    'line': repo.line,
    'status': g.status.toJson(),
    'impls': [for (final (i, d) in g.impls.indexed) declJson(d, primary: i == 0)],
    'datasource': g.datasource == null
        ? null
        : {...declJson(g.datasource!), 'concrete': g.datasourceConcrete},
    'datasourceImpls': [for (final d in g.datasourceImpls) declJson(d)],
    'members': members,
    'consumers': [
      for (final MapEntry(key: name, value: calls) in callsByClass.entries)
        {
          'class': name,
          'path': consumerPaths[name],
          'references': [
            for (final o in typeRefs)
              if ((o.enclosingClass ?? o.path) == name) o.toJson(),
          ],
          'calls': calls,
        },
    ]..sort((a, b) => '${a['class']}'.compareTo('${b['class']}')),
    'drift': driftOf(g),
    'resolved': ResolvedIndex.statusOf(resolved.project),
  };
}

/// Everything the repository's layer files use that is declared elsewhere,
/// grouped by where it comes from.
Map<String, Object?> dependenciesJson(RepositoryGraph g, ResolvedIndex resolved) {
  final layerFiles = g.layerFiles;
  final items = <String, Map<String, Object?>>{};
  for (final path in layerFiles) {
    for (final o in resolved.occurrencesIn(path)) {
      if (o.declaration) continue;
      final hash = o.key.indexOf('#');
      final where = o.key.substring(0, hash);
      if (layerFiles.contains(where)) continue;
      // `Dio.get` and `Dio` are one dependency: Dio.
      final name = o.key.substring(hash + 1).split('.').first.replaceAll('=', '');
      final item = items.putIfAbsent('$where#$name', () => {
            'name': name,
            'where': where,
            'origin': originOf(where, resolved.project),
            'usedIn': <String>{},
            'count': 0,
          });
      (item['usedIn'] as Set<String>).add(path);
      item['count'] = (item['count'] as int) + 1;
    }
  }
  final groups = <String, List<Map<String, Object?>>>{};
  for (final item in items.values) {
    (groups[item['origin'] as String] ??= []).add({...item, 'usedIn': (item['usedIn'] as Set).toList()..sort()});
  }
  const order = ['this project', 'workspace package', 'pub package', 'dart sdk'];
  return {
    'repository': g.repo.$2.name,
    'layerFiles': layerFiles.toList()..sort(),
    'groups': [
      for (final origin in order)
        if (groups[origin] case final list?)
          {
            'origin': origin,
            'items': list..sort((a, b) => '${a['where']}${a['name']}'.compareTo('${b['where']}${b['name']}')),
          },
    ],
  };
}
