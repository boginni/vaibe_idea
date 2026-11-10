import 'dart:convert';
import 'dart:io';

import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;

/// Env profiles: plain `.env` files in `<project>/.envs/` (so Flutter's
/// `--dart-define-from-file` and the IDE can use them directly) plus
/// `.envs/profiles.json` for each profile's category and description.
///
/// `.envs/` gets its own `.gitignore` (`*`) on first write: profiles usually
/// hold credentials and must never be committed by accident.
class EnvStore {
  EnvStore(this.project);

  final Project project;

  static const dirName = '.envs';
  static const rootEnv = '.env';
  static const categories = ['debug', 'feature', 'test', 'release', 'other'];
  static final _validName = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$');

  Directory get dir => project.dir(dirName);
  File get _metaFile => File(p.join(dir.path, 'profiles.json'));

  File fileOf(String name) {
    _checkName(name);
    return File(p.join(dir.path, '$name.env'));
  }

  /// The file passed to `--dart-define-from-file`: a profile, the root `.env`
  /// (name `.env`), or none (empty name).
  File? envFileFor(String? profile) {
    if (profile == null || profile.isEmpty) return null;
    final file = profile == rootEnv ? project.file(rootEnv) : fileOf(profile);
    if (!file.existsSync()) throw BadRequest('Env profile not found: $profile');
    return file;
  }

  void _checkName(String name) {
    if (!_validName.hasMatch(name) || name.endsWith('.env')) {
      throw BadRequest('Invalid profile name "$name": letters, digits, "_", "-" and "." only.');
    }
  }

  void _ensureDir() {
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final ignore = File(p.join(dir.path, '.gitignore'));
    if (!ignore.existsSync()) {
      ignore.writeAsStringSync('# Env profiles hold credentials: keep the whole folder out of git.\n*\n');
    }
  }

  Map<String, Object?> _meta() {
    if (!_metaFile.existsSync()) return {};
    try {
      return (jsonDecode(_metaFile.readAsStringSync()) as Map).cast<String, Object?>();
    } on FormatException {
      return {};
    }
  }

  void _saveMeta(Map<String, Object?> meta) {
    _ensureDir();
    _metaFile.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(meta));
  }

  Map<String, Object?> _info(Map<String, Object?> meta, String name) =>
      ((meta['profiles'] as Map?)?[name] as Map?)?.cast<String, Object?>() ?? const {};

  void _setInfo(String name, Map<String, Object?>? info) {
    final meta = _meta();
    final profiles = ((meta['profiles'] as Map?) ?? {}).cast<String, Object?>();
    if (info == null) {
      profiles.remove(name);
    } else {
      profiles[name] = info;
    }
    meta['profiles'] = profiles;
    _saveMeta(meta);
  }

  String? get active {
    final name = _meta()['active'] as String?;
    if (name == null) return null;
    if (name == rootEnv) return project.exists(rootEnv) ? name : null;
    return fileOf(name).existsSync() ? name : null;
  }

  set active(String? name) {
    if (name != null && name != rootEnv) _checkName(name);
    _saveMeta({..._meta(), 'active': name});
  }

  List<Map<String, Object?>> list() {
    if (!dir.existsSync()) return const [];
    final meta = _meta();
    final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.env')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    return [
      for (final f in files)
        if (p.basenameWithoutExtension(f.path) case final name when _validName.hasMatch(name))
          _summary(name, f, _info(meta, name)),
    ];
  }

  Map<String, Object?> _summary(String name, File file, Map<String, Object?> info) {
    final vars = parseEnv(file.readAsStringSync());
    return {
      'name': name,
      'file': project.relative(file.path),
      'category': info['category'] as String? ?? 'other',
      'description': info['description'] as String? ?? '',
      'enabled': vars.where((v) => v.enabled).length,
      'modified': file.lastModifiedSync().toIso8601String(),
    };
  }

  Map<String, Object?> read(String name) {
    final file = name == rootEnv ? project.file(rootEnv) : fileOf(name);
    if (!file.existsSync()) throw BadRequest('Env profile not found: $name');
    final text = file.readAsStringSync();
    return {
      ...name == rootEnv
          ? {'name': name, 'file': rootEnv, 'category': 'other', 'description': 'The project\'s own .env'}
          : _summary(name, file, _info(_meta(), name)),
      'text': text,
      'vars': [for (final v in parseEnv(text)) v.toJson()],
    };
  }

  /// New profile, empty or copied from another profile, `.env` or `.env.example`.
  Map<String, Object?> create(String name, {String? from, String? category, String? description}) {
    final file = fileOf(name);
    if (file.existsSync()) throw BadRequest('Profile "$name" already exists.');
    var text = '';
    if (from != null && from.isNotEmpty) {
      final source = from == rootEnv || from == '.env.example' ? project.file(from) : fileOf(from);
      if (!source.existsSync()) throw BadRequest('Not found: $from');
      text = source.readAsStringSync();
    }
    _ensureDir();
    file.writeAsStringSync(text);
    _setInfo(name, {'category': _category(category), 'description': description ?? ''});
    return read(name);
  }

  String _category(String? c) => categories.contains(c) ? c! : 'other';

  /// Saves text (raw edit) or vars (table edit, keeping comments and order),
  /// plus metadata; [newName] renames.
  Map<String, Object?> save(
    String name, {
    String? text,
    List<EnvVar>? vars,
    String? category,
    String? description,
    String? newName,
  }) {
    if (name == rootEnv) {
      final file = project.file(rootEnv);
      if (text != null) file.writeAsStringSync(text);
      if (vars != null) file.writeAsStringSync(applyVars(file.existsSync() ? file.readAsStringSync() : '', vars));
      return read(rootEnv);
    }
    var file = fileOf(name);
    if (!file.existsSync()) throw BadRequest('Env profile not found: $name');
    if (text != null) file.writeAsStringSync(text);
    if (vars != null) file.writeAsStringSync(applyVars(file.readAsStringSync(), vars));
    final info = {..._info(_meta(), name)};
    if (category != null) info['category'] = _category(category);
    if (description != null) info['description'] = description;
    if (newName != null && newName != name) {
      final target = fileOf(newName);
      if (target.existsSync()) throw BadRequest('Profile "$newName" already exists.');
      file = file.renameSync(target.path);
      _setInfo(name, null);
      if (_meta()['active'] == name) active = newName;
      name = newName;
    }
    _setInfo(name, info);
    return read(name);
  }

  void delete(String name) {
    final file = fileOf(name);
    if (file.existsSync()) file.deleteSync();
    _setInfo(name, null);
    if (_meta()['active'] == name) active = null;
  }

  /// Copies a profile over the project's `.env` (what CI and the IDE's run
  /// configuration read). The previous `.env` goes to `.envs/.env.backup`.
  String applyToRoot(String name) {
    final source = fileOf(name);
    if (!source.existsSync()) throw BadRequest('Env profile not found: $name');
    final root = project.file(rootEnv);
    String? backup;
    if (root.existsSync()) {
      _ensureDir();
      backup = p.join(dir.path, '.env.backup');
      root.copySync(backup);
    }
    root.writeAsStringSync(source.readAsStringSync());
    return backup == null ? '' : project.relative(backup);
  }
}

/// One `KEY=value` line; `# KEY=value` is a disabled one.
class EnvVar {
  EnvVar(this.key, this.value, {this.enabled = true});

  factory EnvVar.fromJson(Map<String, Object?> j) {
    final key = (j['key'] as String? ?? '').trim();
    if (!_key.hasMatch(key)) throw BadRequest('Invalid variable name: "$key"');
    final value = '${j['value'] ?? ''}';
    if (value.contains('\n')) throw BadRequest('$key: values can\'t span lines.');
    return EnvVar(key, value, enabled: j['enabled'] != false);
  }

  static final _key = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

  final String key;
  final String value;
  final bool enabled;

  String get line => '${enabled ? '' : '# '}$key=$value';

  Map<String, Object?> toJson() => {'key': key, 'value': value, 'enabled': enabled};
}

final _varLine = RegExp(r'^\s*(#\s*)?(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=(.*)$');

EnvVar? _parseLine(String line) {
  final m = _varLine.firstMatch(line);
  if (m == null) return null;
  return EnvVar(m[2]!, m[3]!.trim(), enabled: m[1] == null);
}

/// Variables in file order, one per key: an enabled line wins over
/// commented-out ones, otherwise the first one.
List<EnvVar> parseEnv(String text) {
  final byKey = <String, EnvVar>{};
  for (final line in const LineSplitter().convert(text)) {
    final v = _parseLine(line);
    if (v == null) continue;
    final existing = byKey[v.key];
    if (existing == null || (!existing.enabled && v.enabled)) byKey[v.key] = v;
  }
  return byKey.values.toList();
}

/// Rewrites [text] with [vars]: lines of kept keys are replaced in place
/// (comments, blank lines and order stay), removed keys are dropped and new
/// ones appended.
String applyVars(String text, List<EnvVar> vars) {
  final wanted = {for (final v in vars) v.key: v};
  final written = <String>{};
  final out = <String>[];
  for (final line in const LineSplitter().convert(text)) {
    final v = _parseLine(line);
    if (v == null) {
      out.add(line);
    } else if (wanted[v.key] case final next? when written.add(v.key)) {
      out.add(next.line);
    }
  }
  final added = vars.where((v) => !written.contains(v.key)).toList();
  if (added.isNotEmpty && out.isNotEmpty && out.last.trim().isNotEmpty) out.add('');
  out.addAll(added.map((v) => v.line));
  return '${out.join('\n')}\n';
}

/// Every `bool/int/String.fromEnvironment('KEY')` in the app and its local
/// packages: what a profile can set.
List<Map<String, Object?>> scanEnvKeys(Project project) {
  final pattern = RegExp(
    r'''\b(bool|int|String)\.(?:fromEnvironment|hasEnvironment)\(\s*['"]([A-Za-z_][A-Za-z0-9_]*)['"]\s*,?\s*(?:defaultValue:\s*([^)]*?)\s*,?\s*)?\)''',
  );
  final found = <String, Map<String, Object?>>{};
  void scan(Directory dir) {
    if (!dir.existsSync()) return;
    for (final f in dir.listSync(recursive: true, followLinks: false)) {
      if (f is! File || !f.path.endsWith('.dart') || f.path.endsWith('.g.dart')) continue;
      final text = f.readAsStringSync();
      if (!text.contains('Environment(')) continue;
      // Ignore commented-out lines (keeps offsets, so line numbers stay right).
      final code = text.replaceAllMapped(RegExp(r'^[ \t]*//[^\n]*', multiLine: true), (m) => ' ' * m[0]!.length);
      for (final m in pattern.allMatches(code)) {
        final key = m[2]!;
        found.putIfAbsent(key, () {
          var def = m[3]?.trim();
          if (def != null && def.length >= 2 && (def.startsWith("'") || def.startsWith('"'))) {
            def = def.substring(1, def.length - 1);
          }
          return {
            'key': key,
            'type': m[1],
            'default': def ?? (m[1] == 'bool' ? 'false' : m[1] == 'int' ? '0' : ''),
            'file': project.relative(f.path),
            'line': '\n'.allMatches(code.substring(0, m.start)).length + 1,
          };
        });
      }
    }
  }

  scan(project.dir('lib'));
  if (project.exists('packages')) {
    for (final pkg in project.dir('packages').listSync().whereType<Directory>()) {
      scan(Directory(p.join(pkg.path, 'lib')));
    }
  }
  return found.values.toList()..sort((a, b) => '${a['key']}'.compareTo('${b['key']}'));
}
