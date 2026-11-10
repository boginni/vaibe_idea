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

  Future<Profile> create(String name, {String? from, String? category, String? description}) async => Profile(
    await _m.post('/profile/create', {
      'name': name,
      'from': ?from,
      'category': ?category,
      'description': ?description,
    }),
  );

  /// Saves [vars] (keeps the file's comments) or raw [text], plus metadata.
  Future<Profile> save(
    String name, {
    List<EnvVar>? vars,
    String? text,
    String? category,
    String? description,
    String? newName,
  }) async => Profile(
    await _m.post('/profile/save', {
      'name': name,
      if (vars != null) 'vars': [for (final v in vars) v.toJson()],
      'text': ?text,
      'category': ?category,
      'description': ?description,
      'newName': ?newName,
    }),
  );

  Future<void> delete(String name) => _m.post('/profile/delete', {'name': name});

  Future<void> activate(String? name) => _m.post('/profile/activate', {'name': name});

  /// Copies the profile over the project's `.env`; returns the backup path.
  Future<String> applyToRoot(String name) async =>
      (await _m.post('/profile/apply-root', {'name': name}))['backup'] as String? ?? '';

  Future<List<EnvKey>> keys() async => [
    for (final k in (await _m.get('/keys'))['keys'] as List) EnvKey((k as Map).cast()),
  ];

  Future<List<Device>> devices({bool refresh = false}) async => [
    for (final d in (await _m.get('/devices', {if (refresh) 'refresh': '1'}))['devices'] as List)
      Device((d as Map).cast()),
  ];

  Future<Session> run({required String device, required String mode, String? profile, String? target}) async =>
      Session(await _m.post('/run', {'device': device, 'mode': mode, 'profile': ?profile, 'target': ?target}));

  Future<Session> build({required String platform, required String mode, String? profile, String? target}) async =>
      Session(await _m.post('/build', {'platform': platform, 'mode': mode, 'profile': ?profile, 'target': ?target}));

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
      rootEnv = j['rootEnv'] == true,
      example = j['example'] == true,
      profiles = [for (final p in j['profiles'] as List) ProfileSummary((p as Map).cast())];

  final String? active;

  /// Whether the project has its own `.env` / `.env.example` to start from.
  final bool rootEnv;
  final bool example;
  final List<ProfileSummary> profiles;
}

class ProfileSummary {
  ProfileSummary(Map<String, Object?> j)
    : name = j['name'] as String,
      file = j['file'] as String,
      category = j['category'] as String? ?? 'other',
      description = j['description'] as String? ?? '',
      enabled = j['enabled'] as int? ?? 0;

  final String name;
  final String file;
  final String category;
  final String description;

  /// Number of enabled variables.
  final int enabled;
}

class Profile extends ProfileSummary {
  Profile(super.j)
    : text = j['text'] as String? ?? '',
      vars = [for (final v in j['vars'] as List? ?? const []) EnvVar.fromJson((v as Map).cast())];

  final String text;
  final List<EnvVar> vars;
}

class EnvVar {
  EnvVar(this.key, this.value, {this.enabled = true});

  factory EnvVar.fromJson(Map<String, Object?> j) =>
      EnvVar(j['key'] as String, '${j['value'] ?? ''}', enabled: j['enabled'] != false);

  final String key;
  final String value;
  final bool enabled;

  EnvVar copyWith({String? key, String? value, bool? enabled}) =>
      EnvVar(key ?? this.key, value ?? this.value, enabled: enabled ?? this.enabled);

  Map<String, Object?> toJson() => {'key': key, 'value': value, 'enabled': enabled};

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

  /// The env file changed since this run started (defines are compiled in).
  bool get envChanged => json['envChanged'] == true;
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
