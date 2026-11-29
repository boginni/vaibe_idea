import 'package:local_server_client/local_server_client.dart';

const moduleName = 'app-runner';

/// Typed calls to local_server's `app-runner` module.
class RunnerApi {
  RunnerApi(this.client);

  final LocalServerClient client;
  ModuleClient get _m => client.module(moduleName);

  Future<RunnerStatus> status() async => RunnerStatus(await _m.get('/status'));

  Future<ProfileList> profiles() async => ProfileList(await _m.get('/profiles'));

  Future<Profile> profile(String name) async => Profile(await _m.get('/profile', {'name': name}));

  Future<Profile> create(
    String name, {
    String? from,
    String? category,
    String? description,
    bool importEnv = false,
  }) async => Profile(
    await _m.post('/profile/create', {
      'name': name,
      'from': ?from,
      'category': ?category,
      'description': ?description,
      'importEnv': importEnv,
    }),
  );

  /// Saves metadata and/or the configuration; [newName] renames.
  Future<Profile> save(
    String name, {
    String? category,
    String? description,
    RunConfig? config,
    String? newName,
  }) async => Profile(
    await _m.post('/profile/save', {
      'name': name,
      'category': ?category,
      'description': ?description,
      if (config != null) 'config': config.toJson(),
      'newName': ?newName,
    }),
  );

  Future<void> delete(String name) => _m.post('/profile/delete', {'name': name});

  Future<void> activate(String? name) => _m.post('/profile/activate', {'name': name});

  /// A profile file's content; null for binary files.
  Future<String?> fileText(String name, String path) async =>
      (await _m.get('/profile/file', {'name': name, 'path': path}))['text'] as String?;

  /// Adds or replaces [path] (project-relative) with [text], the project's
  /// current file ([fromProject]; empty if it has none) or a file on disk
  /// ([fromPath]).
  Future<Profile> putFile(String name, String path, {String? text, bool fromProject = false, String? fromPath}) async =>
      Profile(
        await _m.post('/profile/file/put', {
          'name': name,
          'path': path,
          'text': ?text,
          'fromProject': fromProject,
          'fromPath': ?fromPath,
        }),
      );

  Future<Profile> removeFile(String name, String path) async =>
      Profile(await _m.post('/profile/file/remove', {'name': name, 'path': path}));

  /// Swaps [name]'s files into the project now, or restores the project's
  /// own files (null). Returns what changed.
  Future<List<String>> applyFiles(String? name) async =>
      ((await _m.post('/files/apply', {'name': name}))['notes'] as List).cast();

  Future<List<EnvKey>> keys() async => [
    for (final k in (await _m.get('/keys'))['keys'] as List) EnvKey((k as Map).cast()),
  ];

  Future<List<Device>> devices({bool refresh = false}) async => [
    for (final d in (await _m.get('/devices', {if (refresh) 'refresh': '1'}))['devices'] as List)
      Device((d as Map).cast()),
  ];

  /// Applies [profile]'s files and starts its configuration. No profile: the
  /// project's own files and a debug run.
  Future<Session> launch({String? profile, String? device}) async =>
      Session(await _m.post('/launch', {'profile': profile, 'device': ?device}));

  Future<String> reload(String id, {bool full = false}) async =>
      (await _m.post('/reload', {'id': id, 'full': full}))['message'] as String? ?? '';

  Future<Session> stop(String id) async => Session(await _m.post('/stop', {'id': id}));

  /// The session and its output after [since].
  Future<(Session, List<LogLine>)> session(String id, {int since = 0}) async {
    final res = await _m.get('/session', {'id': id, 'since': '$since'});
    return (Session(res), [for (final l in res['lines'] as List) LogLine((l as Map).cast())]);
  }

  Future<List<Session>> sessions() async => [
    for (final s in (await _m.get('/sessions'))['sessions'] as List) Session((s as Map).cast()),
  ];

  Future<void> clearFinished() => _m.post('/sessions/clear', {});
}

class RunnerStatus {
  RunnerStatus(this.json);
  final Map<String, Object?> json;

  String get flutter => json['flutter'] as String? ?? 'flutter';
  List<String> get modes => (json['modes'] as List).cast();
  List<String> get buildPlatforms => (json['buildPlatforms'] as List).cast();
  List<String> get categories => (json['categories'] as List).cast();
}

class ProfileList {
  ProfileList(Map<String, Object?> j)
    : active = j['active'] as String?,
      applied = j['applied'] as String?,
      projectEnv = j['projectEnv'] == true,
      profiles = [for (final p in j['profiles'] as List) ProfileSummary((p as Map).cast())];

  final String? active;

  /// The profile whose files are in the project now.
  final String? applied;

  /// Whether the project has a `.env` a new profile can start from.
  final bool projectEnv;
  final List<ProfileSummary> profiles;
}

class ProfileSummary {
  ProfileSummary(Map<String, Object?> j)
    : name = j['name'] as String,
      category = j['category'] as String? ?? 'other',
      description = j['description'] as String? ?? '',
      fileCount = j['files'] is int ? j['files'] as int : (j['files'] as List? ?? const []).length,
      config = RunConfig.fromJson(((j['config'] as Map?) ?? {}).cast());

  final String name;
  final String category;
  final String description;
  final int fileCount;

  /// How the profile runs or builds.
  final RunConfig config;
}

/// A profile: its configuration (how to run or build) and the project files
/// it swaps in before each run or build.
class Profile extends ProfileSummary {
  Profile(super.j)
    : dir = j['dir'] as String? ?? '',
      files = [for (final f in j['files'] as List? ?? const []) ProfileFile((f as Map).cast())];

  /// `.envs/<name>`.
  final String dir;
  final List<ProfileFile> files;
}

/// A project file a profile swaps in.
class ProfileFile {
  ProfileFile(Map<String, Object?> j)
    : path = j['path'] as String,
      size = j['size'] as int? ?? 0,
      binary = j['binary'] == true,
      inProject = j['inProject'] == true,
      sameAsProject = j['sameAsProject'] == true;

  /// Project-relative, e.g. `android/app/google-services.json`.
  final String path;
  final int size;
  final bool binary;

  /// The project has a file at [path] / with exactly this content.
  final bool inProject;
  final bool sameAsProject;

  String get name => path.split('/').last;

  /// `.env`, `.env.qa`, `prod.env`: edited as a table of variables.
  bool get isEnv => !binary && (name.startsWith('.env') || name.endsWith('.env'));
}

/// A profile's configuration: `flutter run`/`flutter build` options and
/// which of its files go to `--dart-define-from-file`.
class RunConfig {
  const RunConfig({
    this.kind = 'run',
    this.mode = 'debug',
    this.platform = 'apk',
    this.target = '',
    this.flavor = '',
    this.device = '',
    this.defineFiles = const [],
    this.extraArgs = const [],
  });

  factory RunConfig.fromJson(Map<String, Object?> j) => RunConfig(
    kind: j['kind'] as String? ?? 'run',
    mode: j['mode'] as String? ?? 'debug',
    platform: j['platform'] as String? ?? 'apk',
    target: j['target'] as String? ?? '',
    flavor: j['flavor'] as String? ?? '',
    device: j['device'] as String? ?? '',
    defineFiles: (j['defineFiles'] as List? ?? const []).cast(),
    extraArgs: (j['extraArgs'] as List? ?? const []).cast(),
  );

  /// `run` or `build`.
  final String kind;
  final String mode;
  final String platform;

  /// Entry point; empty: lib/main.dart.
  final String target;
  final String flavor;

  /// Device id; empty: the toolbar's.
  final String device;

  /// Profile files passed with `--dart-define-from-file`.
  final List<String> defineFiles;
  final List<String> extraArgs;

  bool get isRun => kind == 'run';

  RunConfig copyWith({
    String? kind,
    String? mode,
    String? platform,
    String? target,
    String? flavor,
    String? device,
    List<String>? defineFiles,
    List<String>? extraArgs,
  }) => RunConfig(
    kind: kind ?? this.kind,
    mode: mode ?? this.mode,
    platform: platform ?? this.platform,
    target: target ?? this.target,
    flavor: flavor ?? this.flavor,
    device: device ?? this.device,
    defineFiles: defineFiles ?? this.defineFiles,
    extraArgs: extraArgs ?? this.extraArgs,
  );

  Map<String, Object?> toJson() => {
    'kind': kind,
    'mode': mode,
    'platform': platform,
    'target': target,
    'flavor': flavor,
    'device': device,
    'defineFiles': defineFiles,
    'extraArgs': extraArgs,
  };

  /// Short description: `run · debug`, `build apk · release`.
  String get summary => [isRun ? 'run' : 'build $platform', mode, if (flavor.isNotEmpty) flavor].join(' · ');

  /// The flutter command it runs ([device] when not pinned).
  String command({String? device}) => [
    'flutter',
    if (isRun) ...[
      'run',
      '-d',
      this.device.isNotEmpty ? this.device : (device ?? '<device>'),
    ] else ...[
      'build',
      platform,
    ],
    '--$mode',
    if (target.isNotEmpty) ...['-t', target],
    if (flavor.isNotEmpty) ...['--flavor', flavor],
    for (final f in defineFiles) '--dart-define-from-file=$f',
    ...extraArgs,
  ].join(' ');

  @override
  bool operator ==(Object other) =>
      other is RunConfig &&
      other.kind == kind &&
      other.mode == mode &&
      other.platform == platform &&
      other.target == target &&
      other.flavor == flavor &&
      other.device == device &&
      other.defineFiles.join('\u0000') == defineFiles.join('\u0000') &&
      other.extraArgs.join('\u0000') == extraArgs.join('\u0000');

  @override
  int get hashCode => Object.hash(kind, mode, platform, target, flavor, device);
}

/// A variable of an env file (edited in the table view).
class EnvVar {
  EnvVar(this.key, this.value, {this.enabled = true});

  final String key;
  final String value;
  final bool enabled;

  EnvVar copyWith({String? key, String? value, bool? enabled}) =>
      EnvVar(key ?? this.key, value ?? this.value, enabled: enabled ?? this.enabled);

  @override
  bool operator ==(Object other) =>
      other is EnvVar && other.key == key && other.value == value && other.enabled == enabled;

  @override
  int get hashCode => Object.hash(key, value, enabled);
}

/// A `fromEnvironment` key the app's code reads.
class EnvKey {
  EnvKey(Map<String, Object?> j)
    : key = j['key'] as String,
      type = j['type'] as String? ?? 'String',
      defaultValue = j['default'] as String? ?? '',
      file = j['file'] as String? ?? '',
      line = j['line'] as int? ?? 1;

  final String key;

  /// `bool`, `int` or `String`.
  final String type;
  final String defaultValue;
  final String file;
  final int line;
}

class Device {
  Device(Map<String, Object?> j)
    : id = j['id'] as String,
      name = j['name'] as String? ?? '',
      platform = j['platform'] as String? ?? '',
      emulator = j['emulator'] == true,
      supported = j['supported'] != false;

  final String id;
  final String name;
  final String platform;
  final bool emulator;
  final bool supported;
}

class Session {
  Session(this.json);
  final Map<String, Object?> json;

  String get id => json['id'] as String;

  /// `run` or `build`.
  String get kind => json['kind'] as String;
  bool get isRun => kind == 'run';

  /// starting, running, reloading, stopping, stopped, failed (run);
  /// building, done, failed, stopped (build).
  String get state => json['state'] as String;
  bool get alive => json['alive'] == true;
  String get command => json['command'] as String? ?? '';
  String? get profile => json['profile'] as String?;
  String get mode => json['mode'] as String? ?? '';
  String? get device => json['device'] as String?;
  String? get platform => json['platform'] as String?;
  String? get progress => json['progress'] as String?;
  String? get devToolsUri => json['devToolsUri'] as String?;
  String? get webUrl => json['webUrl'] as String?;
  String? get artifact => json['artifact'] as String?;
  bool get supportsRestart => json['supportsRestart'] == true;
  bool get canReload => isRun && (state == 'running' || state == 'reloading');

  /// The profile's files changed since this started (they are applied, and
  /// defines compiled in, at launch).
  bool get profileChanged => json['envChanged'] == true;
  int get lastSeq => json['lastSeq'] as int? ?? 0;

  String get title => isRun ? 'Run ${device ?? ''}' : 'Build ${platform ?? ''}';
}

class LogLine {
  LogLine(Map<String, Object?> j)
    : seq = j['seq'] as int,
      kind = j['kind'] as String? ?? 'out',
      text = j['text'] as String? ?? '';

  final int seq;

  /// out, err, app, progress, system.
  final String kind;
  final String text;
}
