import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context.dart';
import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/source/line_info.dart';
import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;

import 'architecture.dart';

/// One place where a top-level declaration or class member is declared or
/// referenced, found by the resolved analyzer.
class Occurrence {
  Occurrence({
    required this.key,
    required this.path,
    required this.offset,
    required this.length,
    required this.line,
    required this.declaration,
    required this.enclosingClass,
    required this.enclosingMember,
    required this.text,
  });

  /// See [elementKey].
  final String key;
  final String path;
  final int offset;
  final int length;
  final int line;

  /// The name token of the declaration itself (not a use of it).
  final bool declaration;

  /// Class (or mixin, enum, extension) and member the occurrence sits in.
  final String? enclosingClass;
  final String? enclosingMember;

  /// The source line, trimmed.
  final String text;

  Map<String, Object?> toJson() => {
        'path': path,
        'line': line,
        'offset': offset,
        'class': enclosingClass,
        'member': enclosingMember,
        'text': text,
      };
}

/// `<declaring file>#Class.member`, `<declaring file>#Class` or
/// `<declaring file>#function`. The file is project-relative when inside the
/// project, otherwise the library uri (`package:dio/dio.dart`, `dart:core`).
String? elementKey(Element? element, Project project) {
  var e = element?.baseElement;
  if (e == null || e is LocalElement || e is LibraryElement || e is PrefixElement) return null;
  if (e is PropertyAccessorElement && !e.isOriginDeclaration) e = e.variable;
  final name = e.name;
  if (name == null || name.isEmpty) return null;
  final where = declaringFile(e, project);
  if (where == null) return null;
  final parent = e.enclosingElement;
  if (e is ConstructorElement) return '$where#${parent?.name}.${name == 'new' ? '' : name}()';
  if (parent is InstanceElement) return '$where#${parent.name}.$name${e is SetterElement ? '=' : ''}';
  if (parent is LibraryElement) return '$where#$name${e is SetterElement ? '=' : ''}';
  return null;
}

String? declaringFile(Element e, Project project) {
  final source = e.firstFragment.libraryFragment?.source;
  if (source == null) return null;
  final full = source.fullName;
  if (p.isWithin(project.root, full)) return project.relative(full);
  return e.library?.uri.toString() ?? source.uri.toString();
}

/// Where something lives, for the dependency view.
String originOf(String where, Project project) {
  if (where.startsWith('dart:')) return 'dart sdk';
  if (where.startsWith('package:')) {
    final pkg = where.substring(8).split('/').first;
    return project.exists('packages/$pkg/pubspec.yaml') ? 'workspace package' : 'pub package';
  }
  if (where.startsWith('packages/')) return 'workspace package';
  return 'this project';
}

/// Resolved (type-checked) analysis of the project, kept warm in memory.
///
/// The syntax-only [CodeIndex] can't tell whose `getAll` a call refers to;
/// this can. Built once per project, then only changed files (and files that
/// referenced them) are re-resolved.
class ResolvedIndex {
  ResolvedIndex._(this.project, this.recipe, this._collection);

  final Project project;
  final Recipe recipe;
  final AnalysisContextCollection _collection;

  /// Occurrences per file, with the file's mtime when it was resolved.
  final _files = <String, (DateTime, List<Occurrence>)>{};

  /// Every key that appears in the file, per file (for "who references X").
  final Map<String, List<Occurrence>> _byKey = {};
  bool _byKeyDirty = true;

  DateTime? builtAt;
  Duration? lastRefresh;
  int filesResolved = 0;

  static final _instances = <String, ResolvedIndex>{};
  static final _building = <String, Future<ResolvedIndex>>{};

  /// The index for [project], building it on first use and refreshing it
  /// otherwise. Concurrent callers share one build.
  static Future<ResolvedIndex> of(Project project) async {
    final pending = _building[project.root];
    if (pending != null) return pending;
    final future = () async {
      final recipe = Recipe.load(project);
      var index = _instances[project.root];
      if (index == null || index.recipe.toJson().toString() != recipe.toJson().toString()) {
        index = ResolvedIndex._(
          project,
          recipe,
          AnalysisContextCollection(includedPaths: [
            for (final root in recipe.scanRoots)
              if (project.dir(root).existsSync()) project.resolve(root),
          ]),
        );
        _instances[project.root] = index;
      }
      await index._refresh();
      return index;
    }();
    _building[project.root] = future;
    try {
      return await future;
    } finally {
      _building.remove(project.root);
    }
  }

  /// Status without triggering a build.
  static Map<String, Object?> statusOf(Project project) {
    final index = _instances[project.root];
    return {
      'building': _building.containsKey(project.root),
      'ready': index?.builtAt != null,
      'files': index?._files.length ?? 0,
      'builtAt': index?.builtAt?.toIso8601String(),
      'lastRefreshMs': index?.lastRefresh?.inMilliseconds,
      'lastFilesResolved': index?.filesResolved,
    };
  }

  /// Dart files under the scan roots that the analyzer covers (files listed
  /// under `analyzer: exclude:` in analysis_options.yaml are skipped).
  List<File> _dartFiles() => [
        for (final root in recipe.scanRoots)
          if (project.dir(root).existsSync())
            for (final f in project.dir(root).listSync(recursive: true, followLinks: false))
              if (f is File && f.path.endsWith('.dart') && _context(f.path) != null) f,
      ];

  AnalysisContext? _context(String fullPath) {
    for (final context in _collection.contexts) {
      if (context.contextRoot.isAnalyzed(fullPath)) return context;
    }
    return null;
  }

  Future<void> _refresh() async {
    final watch = Stopwatch()..start();
    final current = {for (final f in _dartFiles()) project.relative(f.path): f.lastModifiedSync()};
    final changed = <String>{
      for (final MapEntry(key: path, value: stamp) in current.entries)
        if (_files[path]?.$1 != stamp) path,
      for (final path in _files.keys)
        if (!current.containsKey(path)) path,
    };
    if (changed.isEmpty && builtAt != null) {
      lastRefresh = watch.elapsed;
      filesResolved = 0;
      return;
    }

    final firstBuild = builtAt == null;
    if (!firstBuild) {
      for (final path in changed) {
        final full = project.resolve(path);
        (_context(full) ?? _collection.contexts.first).changeFile(full);
      }
      for (final context in _collection.contexts) {
        await context.applyPendingFileChanges();
      }
    }

    // Files that referenced something declared in a changed file may resolve
    // differently now (e.g. a renamed method), so redo them too.
    final redo = firstBuild
        ? current.keys.toSet()
        : {
            ...changed.where(current.containsKey),
            for (final MapEntry(key: path, value: (_, occurrences)) in _files.entries)
              if (current.containsKey(path) && occurrences.any((o) => changed.any((c) => o.key.startsWith('$c#'))))
                path,
          };
    for (final path in changed.where((c) => !current.containsKey(c))) {
      _files.remove(path);
    }
    for (final path in redo) {
      final full = project.resolve(path);
      final result = await _context(full)!.currentSession.getResolvedUnit(full);
      if (result is ResolvedUnitResult) {
        final visitor = _Collector(project, path, result.lineInfo, result.content);
        result.unit.accept(visitor);
        _files[path] = (current[path]!, visitor.out);
      }
    }
    _byKeyDirty = true;
    builtAt ??= DateTime.now();
    filesResolved = redo.length;
    lastRefresh = watch.elapsed;
  }

  Map<String, List<Occurrence>> get byKey {
    if (_byKeyDirty) {
      _byKey.clear();
      for (final (_, occurrences) in _files.values) {
        for (final o in occurrences) {
          (_byKey[o.key] ??= []).add(o);
        }
      }
      _byKeyDirty = false;
    }
    return _byKey;
  }

  List<Occurrence> occurrencesIn(String path) => _files[path]?.$2 ?? const [];

  /// Uses (not declarations) of [key].
  List<Occurrence> references(String key) => [...?byKey[key]?.where((o) => !o.declaration)];

  /// Declarations and uses of [key].
  List<Occurrence> all(String key) => [...?byKey[key]];
}

class _Collector extends RecursiveAstVisitor<void> {
  _Collector(this.project, this.path, this.lines, this.content);

  final Project project;
  final String path;
  final LineInfo lines;
  final String content;
  final out = <Occurrence>[];
  final _seen = <int>{};

  String? _class;
  String? _member;

  void _add(Element? element, Token token, {bool declaration = false}) {
    final key = elementKey(element, project);
    if (key == null || !_seen.add(token.offset)) return;
    final line = lines.getLocation(token.offset).lineNumber;
    final start = lines.getOffsetOfLine(line - 1);
    final end = line < lines.lineCount ? lines.getOffsetOfLine(line) : content.length;
    out.add(Occurrence(
      key: key,
      path: path,
      offset: token.offset,
      length: token.length,
      line: line,
      declaration: declaration,
      enclosingClass: _class,
      enclosingMember: _member,
      text: content.substring(start, end).trim(),
    ));
  }

  void _inClass(String name, Element? element, Token nameToken, void Function() visit) {
    final saved = _class;
    _class = name;
    _add(element, nameToken, declaration: true);
    visit();
    _class = saved;
  }

  void _inMember(String name, void Function() visit) {
    final saved = _member;
    _member = name;
    visit();
    _member = saved;
  }

  @override
  void visitClassDeclaration(ClassDeclaration node) => _inClass(node.namePart.typeName.lexeme,
      node.declaredFragment?.element, node.namePart.typeName, () => super.visitClassDeclaration(node));

  @override
  void visitMixinDeclaration(MixinDeclaration node) =>
      _inClass(node.name.lexeme, node.declaredFragment?.element, node.name, () => super.visitMixinDeclaration(node));

  @override
  void visitEnumDeclaration(EnumDeclaration node) => _inClass(node.namePart.typeName.lexeme,
      node.declaredFragment?.element, node.namePart.typeName, () => super.visitEnumDeclaration(node));

  @override
  void visitExtensionDeclaration(ExtensionDeclaration node) {
    final name = node.name;
    if (name == null) return super.visitExtensionDeclaration(node);
    _inClass(name.lexeme, node.declaredFragment?.element, name, () => super.visitExtensionDeclaration(node));
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    _add(node.declaredFragment?.element, node.name, declaration: true);
    _inMember(node.name.lexeme, () => super.visitMethodDeclaration(node));
  }

  @override
  void visitConstructorDeclaration(ConstructorDeclaration node) {
    final typeName = node.typeName;
    if (typeName != null) _add(node.declaredFragment?.element.enclosingElement, typeName.token, declaration: true);
    _inMember(node.name?.lexeme ?? (typeName?.name ?? ''), () => super.visitConstructorDeclaration(node));
  }

  @override
  void visitFieldDeclaration(FieldDeclaration node) {
    for (final v in node.fields.variables) {
      _add(v.declaredFragment?.element, v.name, declaration: true);
    }
    _inMember(node.fields.variables.first.name.lexeme, () => super.visitFieldDeclaration(node));
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    if (node.parent is CompilationUnit) {
      _add(node.declaredFragment?.element, node.name, declaration: true);
      _inMember(node.name.lexeme, () => super.visitFunctionDeclaration(node));
    } else {
      super.visitFunctionDeclaration(node);
    }
  }

  @override
  void visitTopLevelVariableDeclaration(TopLevelVariableDeclaration node) {
    for (final v in node.variables.variables) {
      _add(v.declaredFragment?.element, v.name, declaration: true);
    }
    _inMember(node.variables.variables.first.name.lexeme, () => super.visitTopLevelVariableDeclaration(node));
  }

  @override
  void visitNamedType(NamedType node) {
    _add(node.element, node.name);
    super.visitNamedType(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    _add(node.element, node.token);
    super.visitSimpleIdentifier(node);
  }
}
