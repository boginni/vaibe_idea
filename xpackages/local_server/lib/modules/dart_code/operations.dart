import 'package:analyzer/dart/ast/ast.dart';
import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;

import 'architecture.dart';
import 'entity.dart';
import 'outline.dart';
import 'resolved.dart';
import 'scaffold.dart';

/// Cross-layer edits on one repository ("change once, every layer follows").
///
/// Each operation becomes a [ScaffoldPlan], previewed as diffs and applied
/// with [applyPlan]. Edits replace exact source ranges from the parser or the
/// resolved index, never find-and-replace. Callers are only changed where the
/// resolved index knows the call targets this repository; anything else is
/// left for the IDE and listed in the plan's warnings.
class Operation {
  Operation(this.project, this.recipe, this.index, this.resolved, this.body)
      : graph = graphOf(index, recipe, _required(body, 'repository'));

  final Project project;
  final Recipe recipe;
  final CodeIndex index;
  final ResolvedIndex resolved;
  final Map<String, Object?> body;
  final RepositoryGraph graph;

  late final _edits = _EditSet(project);

  String get repoName => graph.repo.$2.name;

  /// Whether applying should `dart format` the touched files.
  bool tidy = false;

  ScaffoldPlan plan() {
    final op = _required(body, 'op');
    final plan = switch (op) {
      'renameMethod' => _renameMethod(),
      'changeReturnType' => _changeReturnType(),
      'addMethod' => _addMethod(),
      'deleteMethod' => _deleteMethod(),
      'renameRepository' => _renameRepository(),
      'sync' => _sync(),
      _ => throw BadRequest('Unknown op "$op".'),
    };
    if (plan.changes.isEmpty && plan.warnings.isEmpty) plan.warnings.add('Nothing to change.');
    return plan;
  }

  MemberInfo _member() {
    final name = _required(body, 'member');
    final m = memberOf(graph.repo.$2, name);
    if (m == null) throw BadRequest('$repoName has no member $name.');
    return m;
  }

  /// Renames every declaration and use of [keys] from [from] to [to].
  int _renameKeys(Iterable<String> keys, String from, String to) {
    var uses = 0;
    for (final key in keys) {
      for (final o in resolved.all(key)) {
        if (_edits.replace(o.path, o.offset, o.length, to, expect: from) && !o.declaration) uses++;
      }
    }
    return uses;
  }

  // -------------------------------------------------------------------------

  ScaffoldPlan _renameMethod() {
    final m = _member();
    final to = _identifier(body, 'newName');
    final plan = ScaffoldPlan(repoName);
    if (to == m.name) return plan;
    if (memberOf(graph.repo.$2, to) != null) throw BadRequest('$repoName already has $to.');

    final repoKeys = repositoryMemberKeys(graph, m.key);
    final layerFiles = graph.layerFiles;
    final callers = {
      for (final k in repoKeys)
        for (final o in resolved.references(k))
          if (!layerFiles.contains(o.path)) o.path,
    };
    final uses = _renameKeys(repoKeys, m.name, to);

    final fwd = forwardingOf(graph, m);
    final target = fwd.target;
    final followDatasource =
        fwd.kind == 'forward' || (fwd.kind == 'renamed' && body['renameDatasource'] == true);
    if (target != null && followDatasource) {
      if (graph.datasource case final ds? when memberOf(ds.$2, to) != null) {
        throw BadRequest('${ds.$2.name} already has $to.');
      }
      _renameKeys(datasourceMemberKeys(graph, target), target, to);
    } else if (fwd.kind == 'renamed') {
      plan.warnings.add('The impl calls datasource.$target; it keeps that name. '
          'Tick "rename the datasource method too" to rename it as well.');
    } else if (fwd.kind == 'composed') {
      plan.warnings.add('The impl combines ${fwd.targets.join(', ')}; the datasource is left as is (manual).');
    }
    plan.warnings.add('Renames $uses use(s) of ${m.name}, in ${callers.length} caller file(s).');
    return _finish(plan, 'rename ${m.name} → $to');
  }

  ScaffoldPlan _changeReturnType() {
    final m = _member();
    final type = _required(body, 'returnType');
    if (outlineSource('abstract class X { $type f(); }', 'x.dart').hasErrors) {
      throw BadRequest('Not a valid type: $type');
    }
    final plan = ScaffoldPlan(repoName);
    void set(Decl d, String member, String newType) {
      final x = memberOf(d.$2, member);
      if (x == null) return;
      if (x.returnTypeOffset == null) {
        plan.warnings.add('${d.$2.name}.$member has no declared return type; set it by hand.');
        return;
      }
      _edits.replace(d.$1.path, x.returnTypeOffset!, x.returnTypeEnd! - x.returnTypeOffset!, newType);
    }

    set(graph.repo, m.key, type);
    for (final d in graph.impls) {
      set(d, m.key, type);
    }
    final fwd = forwardingOf(graph, m);
    if (fwd.target case final t?) {
      final unwrapped = unwrapResult(type);
      if (graph.datasource case final ds? when !graph.datasourceConcrete) set(ds, t, unwrapped);
      for (final d in graph.datasourceImpls) {
        set(d, t, unwrapped);
      }
    } else if (fwd.kind == 'composed') {
      plan.warnings.add('The impl combines ${fwd.targets.join(', ')}; the datasource is left as is (manual).');
    }
    final callers = _callers(m);
    if (callers.isNotEmpty) {
      plan.warnings.add('${callers.length} call site(s) are left as they are; check them in the IDE.');
    }
    plan.warnings.add('Method bodies are not changed; they may need edits for the new type.');
    return _finish(plan, '${m.name} returns $type');
  }

  ScaffoldPlan _addMethod() {
    final signature = _required(body, 'signature').replaceAll(RegExp(r';\s*$'), '');
    final probe = outlineSource('abstract class X {\n  $signature;\n}\n', 'x.dart');
    final added = probe.declarations.firstOrNull?.members.firstOrNull;
    if (probe.hasErrors || added == null) {
      throw BadRequest('Not a valid member signature: $signature${probe.errors.isEmpty ? '' : ' (${probe.errors.first})'}');
    }
    if (memberOf(graph.repo.$2, added.key) != null) throw BadRequest('$repoName already has ${added.key}.');

    final (repoFile, repo) = graph.repo;
    final plan = ScaffoldPlan(repoName);
    final source = repoFile.source.replaceRange(repo.bodyEnd!, repo.bodyEnd!, '\n  $signature;\n');
    plan.put(PlannedChange(repoFile.path, 'modify', source, before: repoFile.source, reason: 'add ${added.name}'));
    final updated = index.withFile(outlineSource(source, repoFile.path));
    planRepository(project, updated, recipe, repoName, into: plan);
    plan.warnings.removeWhere((w) => w.endsWith('is already complete.'));

    // planRepository fills the primary impl and datasource impl; the others
    // (mocks, debug variants) get a stub so they still implement everything.
    for (final (f, d) in graph.impls.skip(1)) {
      if (memberOf(d, added.key) == null) {
        appendMembers(project, plan, updated, f.path, d.name, [stubMember(added)],
            imports: carryImports(repoFile, f.path), reason: 'stub ${added.name} in ${d.name}');
      }
    }
    if (!graph.datasourceConcrete) {
      for (final (f, d) in graph.datasourceImpls.skip(1)) {
        if (memberOf(d, added.key) == null) {
          appendMembers(project, plan, updated, f.path, d.name, [stubMember(unwrappedMember(added))],
              imports: carryImports(repoFile, f.path, drop: {recipe.resultImport}),
              reason: 'stub ${added.name} in ${d.name}');
        }
      }
    }
    tidy = true;
    return plan;
  }

  ScaffoldPlan _deleteMethod() {
    final m = _member();
    final plan = ScaffoldPlan(repoName);
    void remove(Decl d, String member) {
      final x = memberOf(d.$2, member);
      if (x != null) _edits.removeMember(d.$1.path, d.$1.source, x);
    }

    remove(graph.repo, m.key);
    for (final d in graph.impls) {
      remove(d, m.key);
    }
    final fwd = forwardingOf(graph, m);
    if (fwd.target case final t?) {
      final layerFiles = graph.layerFiles;
      final otherUses = {
        for (final k in datasourceMemberKeys(graph, t))
          for (final o in resolved.references(k))
            if (!layerFiles.contains(o.path)) '${o.path}:${o.line}',
      };
      final calledElsewhere = graph.repo.$2.instanceApi
          .where((other) => other.key != m.key && forwardingOf(graph, other).targets.contains(t));
      if (otherUses.isNotEmpty || calledElsewhere.isNotEmpty) {
        plan.warnings.add('datasource.$t is kept: still used by '
            '${[...calledElsewhere.map((o) => '$repoName.${o.name}'), ...otherUses].join(', ')}.');
      } else {
        if (graph.datasource case final ds? when !graph.datasourceConcrete) remove(ds, t);
        for (final d in graph.datasourceImpls) {
          remove(d, t);
        }
      }
    } else if (fwd.kind == 'composed') {
      plan.warnings.add('The impl combines ${fwd.targets.join(', ')}; those datasource methods are kept.');
    }
    final callers = _callers(m);
    if (callers.isNotEmpty) {
      plan.warnings.add('${callers.length} call site(s) will break and are left for the IDE: '
          '${callers.take(8).map((o) => '${o.path}:${o.line}').join(', ')}${callers.length > 8 ? ', …' : ''}');
    }
    return _finish(plan, 'delete ${m.name}');
  }

  /// Renames the repository (and optionally its datasource) classes, moves
  /// files whose name follows the class, and fixes every import of them.
  ScaffoldPlan _renameRepository() {
    final suffix = recipe.repositorySuffix;
    final oldBase = repoName.substring(0, repoName.length - suffix.length);
    final newBase = _required(body, 'newName').replaceAll(RegExp('$suffix\$'), '');
    if (!RegExp(r'^[A-Z][A-Za-z0-9]*$').hasMatch(newBase)) {
      throw BadRequest('Name must be UpperCamelCase, e.g. "Customer".');
    }
    final plan = ScaffoldPlan(repoName);
    if (newBase == oldBase) return plan;

    // Old class → new class, for every layer whose name starts with the base.
    final classes = <Decl, String>{};
    void rename(Decl d) {
      if (d.$2.name.startsWith(oldBase)) classes[d] = '$newBase${d.$2.name.substring(oldBase.length)}';
    }

    classes[graph.repo] = '$newBase$suffix';
    graph.impls.forEach(rename);
    if (body['renameDatasource'] == true) {
      if (graph.datasource case final ds?) rename(ds);
      graph.datasourceImpls.forEach(rename);
    }
    for (final MapEntry(key: d, value: to) in classes.entries) {
      if (index.find(to) != null) throw BadRequest('$to already exists.');
      _renameKeys(['${d.$1.path}#${d.$2.name}'], d.$2.name, to);
    }

    // Files named after their class move with it (same folder unless the
    // interface gets a new one).
    final interfaceDir = (body['interfaceDir'] as String?)?.trim();
    final moves = <String, String>{};
    for (final MapEntry(key: d, value: to) in classes.entries) {
      final path = d.$1.path;
      if (p.basenameWithoutExtension(path) != snakeCase(d.$2.name)) continue;
      final dir = d == graph.repo && interfaceDir != null && interfaceDir.isNotEmpty ? interfaceDir : p.dirname(path);
      final target = p.join(dir, '${snakeCase(to)}.dart');
      if (project.exists(target)) throw BadRequest('$target already exists.');
      moves[path] = target;
    }
    _fixImports(moves);

    final names = classes.entries.map((e) => '${e.key.$2.name} → ${e.value}').join(', ');
    plan.warnings.add('Renames $names. Variable and field names (like ${_lowerFirst(repoName)}) are not changed.');
    return _finish(plan, 'rename $repoName', moves: moves);
  }

  /// Copies the interface's return type and parameters onto every layer
  /// that drifted from it.
  ScaffoldPlan _sync() {
    final plan = ScaffoldPlan(repoName);
    final only = body['member'] as String?;
    final drifts = driftOf(graph).where((d) => only == null || d['member'] == only).toList();
    if (drifts.isEmpty) return plan..warnings.add('Every layer already matches $repoName.');
    for (final drift in drifts) {
      final key = drift['member'] as String;
      final m = memberOf(graph.repo.$2, key)!;
      void copy(Decl d, String member, MemberInfo want) {
        final x = memberOf(d.$2, member);
        if (x == null || sameSignature(want, x)) return;
        final src = d.$1.path;
        if (x.returnTypeOffset != null && want.returnType != null) {
          _edits.replace(src, x.returnTypeOffset!, x.returnTypeEnd! - x.returnTypeOffset!, want.returnType!);
        }
        if (x.parametersOffset != null && want.parametersSource.isNotEmpty) {
          _edits.replace(src, x.parametersOffset!, x.parametersEnd! - x.parametersOffset!, want.parametersSource);
        }
      }

      for (final d in graph.impls) {
        copy(d, key, m);
      }
      if (forwardingOf(graph, m).target case final t?) {
        final ds = unwrappedMember(m);
        if (graph.datasource case final d? when !graph.datasourceConcrete) copy(d, t, ds);
        for (final d in graph.datasourceImpls) {
          copy(d, t, ds);
        }
      }
    }
    plan.warnings.add('Bodies are not changed; they may need edits for the new signature.');
    tidy = true;
    return _finish(plan, 'sync signatures with $repoName');
  }

  // -------------------------------------------------------------------------

  List<Occurrence> _callers(MemberInfo m) {
    final layerFiles = graph.layerFiles;
    return [
      for (final k in repositoryMemberKeys(graph, m.key))
        for (final o in resolved.references(k))
          if (!layerFiles.contains(o.path)) o,
    ];
  }

  /// Re-points imports/exports of moved files, and the moved files' own
  /// relative imports when they change folder.
  void _fixImports(Map<String, String> moves) {
    if (moves.isEmpty) return;
    final package = _packageName();
    for (final file in index.files) {
      final from = file.path;
      final newFrom = moves[from] ?? from;
      for (final d in file.unit.directives.whereType<NamespaceDirective>()) {
        final uri = d.uri.stringValue;
        if (uri == null) continue;
        String? target;
        var packageStyle = false;
        if (uri.startsWith('package:$package/')) {
          target = p.join('lib', uri.substring('package:$package/'.length));
          packageStyle = true;
        } else if (!uri.contains(':')) {
          target = p.normalize(p.join(p.dirname(from), uri));
        }
        if (target == null) continue;
        final newTarget = moves[target] ?? target;
        if (newTarget == target && newFrom == from) continue;
        final newUri = packageStyle
            ? 'package:$package/${p.posix.relative(newTarget, from: 'lib')}'
            : p.posix.relative(newTarget, from: p.dirname(newFrom));
        if (newUri == uri) continue;
        final quote = file.source[d.uri.offset];
        _edits.replace(from, d.uri.offset, d.uri.length, '$quote$newUri$quote');
      }
    }
  }

  String _packageName() {
    final pubspec = project.file('pubspec.yaml').readAsStringSync();
    return RegExp(r'^name:\s*(\S+)', multiLine: true).firstMatch(pubspec)?[1] ?? '';
  }

  ScaffoldPlan _finish(ScaffoldPlan plan, String reason, {Map<String, String> moves = const {}}) {
    plan.warnings.addAll(_edits.problems);
    for (final MapEntry(key: path, value: content) in _edits.results().entries) {
      final before = project.file(path).readAsStringSync();
      final to = moves[path];
      if (to == null) {
        plan.put(PlannedChange(path, 'modify', content, before: before, reason: reason));
      } else {
        plan.put(PlannedChange(path, 'delete', '', before: before, reason: 'moved to $to'));
        plan.put(PlannedChange(to, 'create', content, reason: '$reason (from $path)'));
      }
    }
    for (final MapEntry(key: from, value: to) in moves.entries) {
      if (plan.pending(to) != null) continue;
      final before = project.file(from).readAsStringSync();
      plan.put(PlannedChange(from, 'delete', '', before: before, reason: 'moved to $to'));
      plan.put(PlannedChange(to, 'create', before, reason: 'moved from $from'));
    }
    return plan;
  }
}

/// Pending replacements per file, applied from the end so offsets stay valid.
class _EditSet {
  _EditSet(this.project);

  final Project project;
  final _byPath = <String, Map<int, (int, String)>>{};
  final _sources = <String, String>{};
  final problems = <String>[];

  String _source(String path) => _sources[path] ??= project.file(path).readAsStringSync();

  /// Replaces [length] chars at [offset]. With [expect], skips (and reports)
  /// the edit when the file no longer has that text there.
  bool replace(String path, int offset, int length, String text, {String? expect}) {
    final source = _source(path);
    if (expect != null && (offset + length > source.length || source.substring(offset, offset + length) != expect)) {
      problems.add('Skipped $path at offset $offset: expected "$expect" (file changed since it was indexed?).');
      return false;
    }
    final edits = _byPath[path] ??= {};
    if (edits.containsKey(offset)) return false;
    edits[offset] = (length, text);
    return true;
  }

  /// Removes a member with its doc comment, annotations and the blank line
  /// before it.
  void removeMember(String path, String source, MemberInfo m) {
    var start = m.offset;
    while (start > 0 && (source[start - 1] == ' ' || source[start - 1] == '\t')) {
      start--;
    }
    var end = m.end;
    if (end < source.length && source[end] == '\n') end++;
    // Drop one surrounding blank line so no double gap is left behind.
    if (start >= 2 && source[start - 1] == '\n' && source[start - 2] == '\n') start--;
    replace(path, start, end - start, '');
  }

  Map<String, String> results() {
    final out = <String, String>{};
    for (final MapEntry(key: path, value: edits) in _byPath.entries) {
      final offsets = edits.keys.toList()..sort();
      for (var i = 1; i < offsets.length; i++) {
        if (offsets[i - 1] + edits[offsets[i - 1]]!.$1 > offsets[i]) {
          throw BadRequest('Overlapping edits in $path; refresh and try again.');
        }
      }
      var source = _source(path);
      for (final offset in offsets.reversed) {
        final (length, text) = edits[offset]!;
        source = source.replaceRange(offset, offset + length, text);
      }
      if (source != _source(path)) out[path] = source;
    }
    return out;
  }
}

String _lowerFirst(String s) => s.isEmpty ? s : '${s[0].toLowerCase()}${s.substring(1)}';

String _required(Map<String, Object?> body, String key) {
  final v = body[key];
  if (v is! String || v.trim().isEmpty) throw BadRequest('Missing "$key".');
  return v.trim();
}

String _identifier(Map<String, Object?> body, String key) {
  final v = _required(body, key);
  if (!RegExp(r'^[a-z_$][A-Za-z0-9_$]*$').hasMatch(v)) throw BadRequest('"$v" is not a valid method name.');
  return v;
}
