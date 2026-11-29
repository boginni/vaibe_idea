import 'dart:convert';
import 'dart:io';

import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;

import 'profile_files.dart';

/// Profiles: named sets of project files plus run configurations, one per
/// situation (local debug, a feature being tested, QA, release...).
///
/// ```
/// .envs/
///   .gitignore          `*`: profiles hold credentials, never committed
///   state.json          which profile is active
///   applied.json        which profile's files are in the project (ProfileFiles)
///   .originals/         the project's own versions of swapped files
///   qa/
///     profile.json      category, description, run configurations
///     files/            the files, at their project paths:
///       .env
///       lib/firebase_options.dart
///       android/app/google-services.json
/// ```
///
/// A run or build applies the profile's files to the project, then runs a
/// [RunConfig]; a `.env` (or any file) reaches the app only through a
/// config's `defineFiles` (`--dart-define-from-file`).
class ProfileStore {
  ProfileStore(this.project) {
    _migrate();
  }

  final Project project;

  static const dirName = '.envs';
  static const categories = ['debug', 'feature', 'test', 'release', 'other'];
  static final _validName = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$');

  Directory get dir => project.dir(dirName);
  File get _stateFile => File(p.join(dir.path, 'state.json'));
  late final files = ProfileFiles(project, dir);

  Directory _profileDir(String name) => Directory(p.join(dir.path, name));
  File _metaFile(String name) => File(p.join(dir.path, name, 'profile.json'));

  void checkName(String name) {
    if (!_validName.hasMatch(name) || name.endsWith('.json') || name.endsWith('.env')) {
      throw BadRequest('Invalid profile name "$name": letters, digits, "_", "-" and "." only.');
    }
  }

  bool exists(String name) => _validName.hasMatch(name) && _metaFile(name).existsSync();

  void requireProfile(String name) {
    checkName(name);
    if (!exists(name)) throw BadRequest('Profile not found: $name');
  }

  void _ensureDir() {
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final ignore = File(p.join(dir.path, '.gitignore'));
    if (!ignore.existsSync()) {
      ignore.writeAsStringSync('# Profiles hold credentials: keep the whole folder out of git.\n*\n');
    }
  }

  Map<String, Object?> _readJson(File f) {
    if (!f.existsSync()) return {};
    try {
      return (jsonDecode(f.readAsStringSync()) as Map).cast<String, Object?>();
    } on FormatException {
      return {};
    }
  }

  void _writeJson(File f, Map<String, Object?> j) {
    _ensureDir();
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(j));
  }

  String? get active {
    final name = _readJson(_stateFile)['active'] as String?;
    return name != null && exists(name) ? name : null;
  }

  set active(String? name) {
    if (name != null) requireProfile(name);
    _writeJson(_stateFile, {..._readJson(_stateFile), 'active': name});
  }

  List<String> names() {
    if (!dir.existsSync()) return const [];
    return [
      for (final d in dir.listSync().whereType<Directory>())
        if (p.basename(d.path) case final name when exists(name)) name,
    ]..sort();
  }

  List<Map<String, Object?>> list() => [
    for (final name in names())
      () {
        final meta = _readJson(_metaFile(name));
        return {
          'name': name,
          'category': _category(meta['category']),
          'description': meta['description'] as String? ?? '',
          'files': files.paths(name).length,
          'configs': (meta['configs'] as List? ?? const []).length,
        };
      }(),
  ];

  Map<String, Object?> read(String name) {
    requireProfile(name);
    final meta = _readJson(_metaFile(name));
    return {
      'name': name,
      'dir': project.relative(_profileDir(name).path),
      'category': _category(meta['category']),
      'description': meta['description'] as String? ?? '',
      'files': files.list(name),
      'configs': [for (final c in configs(name)) c.toJson()],
    };
  }

  List<RunConfig> configs(String name) => [
    for (final c in _readJson(_metaFile(name))['configs'] as List? ?? const []) RunConfig.fromJson((c as Map).cast()),
  ];

  String _category(Object? c) => categories.contains(c) ? c as String : 'other';

  /// New profile: empty, a copy of [from] (files and configs), or with the
  /// project's current `.env` ([importEnv]).
  Map<String, Object?> create(
    String name, {
    String? from,
    String? category,
    String? description,
    bool importEnv = false,
  }) {
    checkName(name);
    if (exists(name)) throw BadRequest('Profile "$name" already exists.');
    var configs = RunConfig.defaults();
    if (from != null && from.isNotEmpty) {
      requireProfile(from);
      configs = this.configs(from);
      files.copy(from, name);
    } else if (importEnv && project.exists('.env')) {
      files.put(name, '.env', fromProject: true);
      configs = RunConfig.defaults(defineFiles: ['.env']);
    }
    _writeJson(_metaFile(name), {
      'category': _category(category),
      'description': description ?? '',
      'configs': [for (final c in configs) c.toJson()],
    });
    return read(name);
  }

  /// Updates metadata and/or run configurations; [newName] renames.
  Map<String, Object?> save(
    String name, {
    String? category,
    String? description,
    List<RunConfig>? configs,
    String? newName,
  }) {
    requireProfile(name);
    final meta = _readJson(_metaFile(name));
    if (category != null) meta['category'] = _category(category);
    if (description != null) meta['description'] = description;
    if (configs != null) meta['configs'] = [for (final c in configs) c.toJson()];
    if (newName != null && newName != name) {
      checkName(newName);
      if (exists(newName) || _profileDir(newName).existsSync()) throw BadRequest('Profile "$newName" already exists.');
      final wasActive = active == name;
      _profileDir(name).renameSync(_profileDir(newName).path);
      files.renamed(name, newName);
      name = newName;
      if (wasActive) active = name;
    }
    _writeJson(_metaFile(name), meta);
    return read(name);
  }

  void delete(String name) {
    requireProfile(name);
    final wasActive = active == name;
    files.deleting(name);
    _profileDir(name).deleteSync(recursive: true);
    if (wasActive) active = null;
  }

  /// Profiles of the first version were `.envs/<name>.env` plus
  /// `.envs/profiles.json`: each becomes a profile whose `.env` is that file,
  /// with run configurations that pass it. The old files move to
  /// `.envs/.migrated/`.
  void _migrate() {
    if (!dir.existsSync()) return;
    final old = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.env')).toList();
    final oldMeta = File(p.join(dir.path, 'profiles.json'));
    if (old.isEmpty && !oldMeta.existsSync()) return;
    final meta = _readJson(oldMeta);
    final info = ((meta['profiles'] as Map?) ?? {}).cast<String, Object?>();
    final moved = Directory(p.join(dir.path, '.migrated'))..createSync(recursive: true);
    for (final f in old) {
      final name = p.basenameWithoutExtension(f.path);
      if (!_validName.hasMatch(name) || exists(name)) continue;
      final i = ((info[name] as Map?) ?? {}).cast<String, Object?>();
      // Files added by the short-lived "files next to the env" layout.
      final loose = _profileDir(name);
      if (loose.existsSync()) {
        final staged = Directory('${loose.path}.files');
        loose.renameSync(staged.path);
        Directory(p.join(loose.path)).createSync();
        staged.renameSync(files.dirOf(name).path);
      }
      final target = File(p.join(files.dirOf(name).path, '.env'));
      target.parent.createSync(recursive: true);
      f.copySync(target.path);
      _writeJson(_metaFile(name), {
        'category': _category(i['category']),
        'description': i['description'] as String? ?? '',
        'configs': [
          for (final c in RunConfig.defaults(defineFiles: ['.env'])) c.toJson(),
        ],
      });
      f.renameSync(p.join(moved.path, p.basename(f.path)));
    }
    if (oldMeta.existsSync()) {
      final wasActive = meta['active'] as String?;
      oldMeta.renameSync(p.join(moved.path, 'profiles.json'));
      if (wasActive != null && exists(wasActive) && active == null) active = wasActive;
    }
  }
}

/// How to run or build with a profile: `flutter run`/`flutter build` options
/// and which of the profile's files go to `--dart-define-from-file`.
class RunConfig {
  RunConfig({
    required this.id,
    required this.name,
    this.kind = 'run',
    this.mode = 'debug',
    this.platform = 'apk',
    this.target = '',
    this.flavor = '',
    this.device = '',
    this.defineFiles = const [],
    this.extraArgs = const [],
  });

  static const kinds = ['run', 'build'];
  static const modes = ['debug', 'profile', 'release'];
  static const buildPlatforms = ['apk', 'appbundle', 'ios', 'ipa', 'linux', 'macos', 'windows', 'web'];

  factory RunConfig.fromJson(Map<String, Object?> j) {
    String str(String k, [String d = '']) => (j[k] as String? ?? d).trim();
    List<String> strs(String k) => [
      for (final x in j[k] as List? ?? const [])
        if ('$x'.trim().isNotEmpty) '$x'.trim(),
    ];
    final c = RunConfig(
      id: str('id').isEmpty ? _newId() : str('id'),
      name: str('name', 'Run'),
      kind: str('kind', 'run'),
      mode: str('mode', 'debug'),
      platform: str('platform', 'apk'),
      target: str('target'),
      flavor: str('flavor'),
      device: str('device'),
      defineFiles: strs('defineFiles'),
      extraArgs: strs('extraArgs'),
    );
    if (!kinds.contains(c.kind)) throw BadRequest('${c.name}: kind must be run or build.');
    if (!modes.contains(c.mode)) throw BadRequest('${c.name}: mode must be one of ${modes.join(', ')}.');
    if (c.kind == 'build' && !buildPlatforms.contains(c.platform)) {
      throw BadRequest('${c.name}: platform must be one of ${buildPlatforms.join(', ')}.');
    }
    return c;
  }

  static var _counter = 0;
  static String _newId() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_counter++}';

  /// What a new profile starts with.
  static List<RunConfig> defaults({List<String> defineFiles = const []}) => [
    RunConfig(id: _newId(), name: 'Debug', defineFiles: defineFiles),
    RunConfig(id: _newId(), name: 'Release', mode: 'release', defineFiles: defineFiles),
    RunConfig(
      id: _newId(),
      name: 'Build APK',
      kind: 'build',
      mode: 'release',
      platform: 'apk',
      defineFiles: defineFiles,
    ),
  ];

  final String id;
  final String name;

  /// `run` or `build`.
  final String kind;
  final String mode;

  /// Build platform (`kind == 'build'`).
  final String platform;

  /// Entry point; empty: lib/main.dart.
  final String target;
  final String flavor;

  /// Device id for runs; empty: the one picked in the toolbar.
  final String device;

  /// Profile files (project paths) passed with `--dart-define-from-file`.
  final List<String> defineFiles;
  final List<String> extraArgs;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'kind': kind,
    'mode': mode,
    'platform': platform,
    'target': target,
    'flavor': flavor,
    'device': device,
    'defineFiles': defineFiles,
    'extraArgs': extraArgs,
  };

  /// `flutter` arguments, the profile's files already in the project.
  List<String> args({required String? device}) => [
    if (kind == 'run') ...['run', '--machine', '-d', device!] else ...['build', platform],
    '--$mode',
    '-t',
    target.isEmpty ? 'lib/main.dart' : target,
    if (flavor.isNotEmpty) ...['--flavor', flavor],
    for (final f in defineFiles) '--dart-define-from-file=$f',
    ...extraArgs,
  ];
}
