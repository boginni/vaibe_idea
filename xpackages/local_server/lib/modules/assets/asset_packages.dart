import 'dart:io';

import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;

/// Local packages under `packages/` that ship assets, each with a generated
/// class of path constants (like `SmartpadAssets.placeholderImageJpg`).
///
/// The generated file is owned by this tool: every change to the assets
/// rewrites it and the package's `flutter: assets:` list, so nobody has to
/// run a generate script by hand.
const packagesDir = 'packages';
const assetsDir = 'assets';

final _validSegment = RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_. -]{0,99}$');
final _validPackage = RegExp(r'^[a-z][a-z0-9_]{0,63}$');
final _validClass = RegExp(r'^[A-Z][A-Za-z0-9]{0,63}$');

/// `2.0x/`, `3.0x/`: Flutter picks these variants by itself.
final _variantDir = RegExp(r'^\d+(\.\d+)?x$');

class AssetPackage {
  AssetPackage(this.project, this.name) {
    if (!_validPackage.hasMatch(name)) throw BadRequest('Bad package name: $name');
    if (!project.exists(p.join(packagesDir, name, 'pubspec.yaml'))) {
      throw BadRequest('No package $name in $packagesDir/.');
    }
  }

  final Project project;
  final String name;

  String get dir => p.join(packagesDir, name);
  String get assetsRel => p.join(dir, assetsDir);
  Directory get assetsDirectory => project.dir(assetsRel);
  File get pubspec => project.file(p.join(dir, 'pubspec.yaml'));

  static List<String> names(Project project) {
    final root = project.dir(packagesDir);
    if (!root.existsSync()) return const [];
    return [
      for (final d in root.listSync().whereType<Directory>())
        if (File(p.join(d.path, 'pubspec.yaml')).existsSync() && _validPackage.hasMatch(p.basename(d.path)))
          p.basename(d.path),
    ]..sort();
  }

  /// Has an `assets/` folder or declares assets in its pubspec.
  bool get hasAssets => assetsDirectory.existsSync() || readAssetEntries(pubspec.readAsStringSync()) != null;

  // --- the generated class ------------------------------------------------

  /// The existing generated class: the file under lib/ with an
  /// `abstract final class X` holding `packages/<name>/` strings.
  ({String file, String className})? findClass() {
    final lib = project.dir(p.join(dir, 'lib'));
    if (!lib.existsSync()) return null;
    final classPattern = RegExp(r'abstract\s+final\s+class\s+(\w+)');
    final files = lib.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')).toList()
      ..sort((a, b) => a.path.length.compareTo(b.path.length));
    for (final f in files) {
      final text = f.readAsStringSync();
      final match = classPattern.firstMatch(text);
      if (match != null && (text.contains("'packages/$name/") || _emptyClass.hasMatch(text))) {
        return (file: project.relative(f.path), className: match[1]!);
      }
    }
    return null;
  }

  String get defaultClassName => classNameFor(name);
  String get defaultClassFile => p.join(dir, 'lib', 'src', '$name.dart');

  // --- scanning -------------------------------------------------------------

  /// Asset files, relative to the package (`assets/icons/home.svg`), sorted.
  List<String> files() {
    final root = assetsDirectory;
    if (!root.existsSync()) return const [];
    final out = <String>[];
    void walk(Directory d) {
      for (final e in d.listSync()..sort((a, b) => a.path.compareTo(b.path))) {
        final base = p.basename(e.path);
        if (base.startsWith('.')) continue;
        if (e is Directory) {
          if (!_variantDir.hasMatch(base)) walk(e);
        } else if (e is File) {
          out.add(p.relative(e.path, from: project.resolve(dir)));
        }
      }
    }

    walk(root);
    return out;
  }

  /// Folders under assets/ (including `assets` itself), relative to the package.
  List<String> folders() {
    final root = assetsDirectory;
    if (!root.existsSync()) return const [];
    return [
      assetsDir,
      for (final d in root.listSync(recursive: true).whereType<Directory>())
        if (!p.split(p.relative(d.path, from: root.path)).any((s) => s.startsWith('.') || _variantDir.hasMatch(s)))
          p.relative(d.path, from: project.resolve(dir)),
    ]..sort();
  }

  /// Folders Flutter must be told about: every one that holds files.
  List<String> wantedEntries() =>
      {for (final f in files()) '${p.posix.joinAll(p.split(p.dirname(f)))}/'}.toList()..sort();

  // --- operations ---------------------------------------------------------------

  /// Checks [rel] (relative to the package) is a valid path inside assets/.
  String checkAssetPath(String rel, {bool allowRoot = false}) {
    final norm = p.posix.normalize(rel.replaceAll(r'\', '/'));
    final parts = p.posix.split(norm);
    if (parts.first != assetsDir || (parts.length == 1 && !allowRoot)) {
      throw BadRequest('Path must be inside $assetsDir/: $rel');
    }
    for (final s in parts.skip(1)) {
      if (s == '..' || !_validSegment.hasMatch(s)) throw BadRequest('Bad name "$s" in $rel');
    }
    return norm;
  }

  File fileAt(String rel) => project.file(p.join(dir, checkAssetPath(rel)));
}

final _emptyClass = RegExp(r'abstract\s+final\s+class\s+\w+\s*\{\s*\}');

/// Whether [text] is only a generated class (plus comments), so rewriting the
/// whole file loses nothing.
bool isGeneratedOnly(String text) {
  final rest = text
      .replaceFirst(RegExp(r'abstract\s+final\s+class\s+\w+\s*\{[^}]*\}'), '')
      .replaceAll(RegExp(r'//[^\n]*'), '')
      .trim();
  return rest.isEmpty;
}

String _capitalize(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// `smartpad_assets` → `SmartpadAssets`.
String classNameFor(String package) => package.split('_').where((w) => w.isNotEmpty).map(_capitalize).join();

void checkClassName(String name) {
  if (!_validClass.hasMatch(name)) throw BadRequest('Class name must be UpperCamelCase: $name');
}

void checkPackageName(String name) {
  if (!_validPackage.hasMatch(name)) {
    throw BadRequest('Package name must be lower_snake_case: $name');
  }
}

// --- naming -------------------------------------------------------------------

const _reserved = {
  'abstract', 'as', 'assert', 'async', 'await', 'base', 'break', 'case', 'catch', 'class', 'const', //
  'continue', 'covariant', 'default', 'deferred', 'do', 'dynamic', 'else', 'enum', 'export', 'extends',
  'extension', 'external', 'factory', 'false', 'final', 'finally', 'for', 'function', 'get', 'hide', 'if',
  'implements', 'import', 'in', 'interface', 'is', 'late', 'library', 'mixin', 'new', 'null', 'of', 'on',
  'operator', 'part', 'required', 'rethrow', 'return', 'sealed', 'set', 'show', 'static', 'super', 'switch',
  'sync', 'this', 'throw', 'true', 'try', 'type', 'typedef', 'var', 'void', 'when', 'while', 'with', 'yield',
};

/// `assets/icons/home_filled.svg` → `iconsHomeFilledSvg`
/// (`assets/placeholder_image.jpg` → `placeholderImageJpg`).
String constantName(String rel) {
  final under = p.posix.split(rel.replaceAll(r'\', '/')).skip(1).join('/');
  final words = under.split(RegExp(r'[^A-Za-z0-9]+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return 'asset';
  var name = [
    words.first[0].toLowerCase() + words.first.substring(1),
    for (final w in words.skip(1)) _capitalize(w),
  ].join();
  if (RegExp(r'^[0-9]').hasMatch(name)) name = 'asset${_capitalize(name)}';
  if (_reserved.contains(name)) name = '${name}Asset';
  return name;
}

class AssetConstant {
  AssetConstant(this.file, this.name, this.value);

  /// Relative to the package.
  final String file;
  final String name;

  /// What the constant holds: `packages/<pkg>/<file>`.
  final String value;
}

/// One constant per file; names that collide get a number.
List<AssetConstant> constantsFor(AssetPackage pkg, List<String> files) {
  final used = <String, int>{};
  return [
    for (final f in files)
      () {
        final base = constantName(f);
        final n = used[base] = (used[base] ?? 0) + 1;
        return AssetConstant(f, n == 1 ? base : '$base$n', 'packages/${pkg.name}/${p.posix.joinAll(p.split(f))}');
      }(),
  ];
}

/// The class, formatted the way `dart format` leaves it (80 columns).
String generateClass(String className, List<AssetConstant> constants) {
  if (constants.isEmpty) return 'abstract final class $className {}\n';
  final b = StringBuffer('abstract final class $className {\n');
  for (final c in constants) {
    final value = "'${c.value.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$')}'";
    final line = '  static const ${c.name} = $value;';
    b.writeln(line.length <= 80 ? line : '  static const ${c.name} =\n      $value;');
  }
  b.writeln('}');
  return b.toString();
}

/// Constant names declared in an existing generated file.
Set<String> declaredConstants(String text) =>
    {for (final m in RegExp(r'static\s+const\s+(\w+)\s*=').allMatches(text)) m[1]!};

// --- pubspec `flutter: assets:` ----------------------------------------------------

/// The `flutter: assets:` entries, or null when there is no such list.
List<String>? readAssetEntries(String pubspec) {
  final block = _assetsBlock(pubspec.split('\n'));
  return block?.entries;
}

({int keyLine, int start, int end, String indent, List<String> entries})? _assetsBlock(List<String> lines) {
  final flutter = lines.indexWhere((l) => RegExp(r'^flutter:\s*(#.*)?$').hasMatch(l));
  if (flutter < 0) return null;
  for (var i = flutter + 1; i < lines.length; i++) {
    final l = lines[i];
    if (l.isNotEmpty && !l.startsWith(' ') && !l.startsWith('#')) return null; // next top-level key
    if (RegExp(r'^  assets:\s*(#.*)?$').hasMatch(l)) {
      final entries = <String>[];
      var end = i + 1;
      String? indent;
      while (end < lines.length) {
        final m = RegExp(r'^(\s+)-\s*(.+?)\s*$').firstMatch(lines[end]);
        if (m != null && m[1]!.length > 2) {
          indent ??= m[1];
          entries.add(m[2]!.replaceAll(RegExp(r'''^['"]|['"]$'''), ''));
          end++;
        } else if (lines[end].trim().isEmpty || lines[end].trimLeft().startsWith('#')) {
          // Blank lines or comments inside the list: only keep going if more entries follow.
          final next = lines.indexWhere((x) => x.trim().isNotEmpty && !x.trimLeft().startsWith('#'), end);
          if (next < 0 || !RegExp(r'^\s{3,}-').hasMatch(lines[next])) break;
          end++;
        } else {
          break;
        }
      }
      return (keyLine: i, start: i + 1, end: end, indent: indent ?? '    ', entries: entries);
    }
  }
  return null;
}

/// Makes the list name exactly the asset folders that hold files ([wanted]),
/// keeping entries that point outside assets/ (other files the package lists).
/// Returns the new text, or null when nothing changes.
String? syncAssetEntries(String pubspec, List<String> wanted) {
  final lines = pubspec.split('\n');
  final block = _assetsBlock(lines);
  final current = block?.entries ?? const <String>[];
  bool ours(String e) => e == '$assetsDir/' || e.startsWith('$assetsDir/');
  final keep = [for (final e in current) if (!ours(e)) e];
  final next = [...keep, ...wanted];
  if (next.isEmpty && block == null) return null;
  if (block != null && _sameList(current, next)) return null;
  final indent = block?.indent ?? '    ';
  final entryLines = [for (final e in next) '$indent- $e'];
  if (block != null) {
    if (next.isEmpty) {
      lines.removeRange(block.keyLine, block.end);
    } else {
      lines.replaceRange(block.start, block.end, entryLines);
    }
  } else {
    final flutter = lines.indexWhere((l) => RegExp(r'^flutter:\s*(#.*)?$').hasMatch(l));
    if (flutter < 0) {
      while (lines.isNotEmpty && lines.last.trim().isEmpty) {
        lines.removeLast();
      }
      lines.addAll(['', 'flutter:', '  assets:', ...entryLines, '']);
    } else {
      lines.insertAll(flutter + 1, ['  assets:', ...entryLines]);
    }
  }
  var out = lines.join('\n');
  if (!out.endsWith('\n')) out += '\n';
  return out;
}

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

// --- references in code --------------------------------------------------------------

/// Dart files that may use the generated classes: the app and every package.
Iterable<File> dartSources(Project project) sync* {
  final roots = [
    'lib',
    'test',
    for (final pkg in AssetPackage.names(project)) ...[p.join(packagesDir, pkg, 'lib'), p.join(packagesDir, pkg, 'test')],
  ];
  for (final r in roots) {
    final d = project.dir(r);
    if (!d.existsSync()) continue;
    for (final f in d.listSync(recursive: true, followLinks: false)) {
      if (f is File && f.path.endsWith('.dart')) yield f;
    }
  }
}

/// How often each `ClassName.constant` appears in the code.
Map<String, int> countUsages(Project project, String className, {String? skipFile}) {
  final pattern = RegExp('\\b${RegExp.escape(className)}\\.(\\w+)');
  final skip = skipFile == null ? null : project.resolve(skipFile);
  final counts = <String, int>{};
  for (final f in dartSources(project)) {
    if (f.path == skip) continue;
    final text = f.readAsStringSync();
    if (!text.contains(className)) continue;
    for (final m in pattern.allMatches(text)) {
      counts[m[1]!] = (counts[m[1]!] ?? 0) + 1;
    }
  }
  return counts;
}

/// Rewrites `ClassName.old` to `ClassName.new` for each entry of [renames].
/// Returns the changed files (project-relative).
List<String> updateReferences(Project project, String className, Map<String, String> renames, {String? skipFile}) {
  if (renames.isEmpty) return const [];
  final skip = skipFile == null ? null : project.resolve(skipFile);
  final pattern = RegExp('\\b${RegExp.escape(className)}\\.(\\w+)\\b');
  final changed = <String>[];
  for (final f in dartSources(project)) {
    if (f.path == skip) continue;
    final text = f.readAsStringSync();
    if (!text.contains(className)) continue;
    final out = text.replaceAllMapped(pattern, (m) {
      final to = renames[m[1]!];
      return to == null ? m[0]! : '$className.$to';
    });
    if (out != text) {
      f.writeAsStringSync(out);
      changed.add(project.relative(f.path));
    }
  }
  return changed;
}
