import 'package:local_server_client/local_server_client.dart';

const moduleName = 'app-setup';

/// Typed calls to local_server's `app-setup` module.
class SetupApi {
  SetupApi(this.client);

  final LocalServerClient client;
  ModuleClient get _m => client.module(moduleName);

  Future<ProjectInfo> project() async => ProjectInfo(await _m.get('/project'));

  Future<List<({String name, String from})>> types(String query) async => [
    for (final t in (await _m.get('/types', {'q': query}))['types'] as List)
      (name: (t as Map)['name'] as String, from: t['from'] as String),
  ];

  Future<Preview> preview({required bool app, required Map<String, Object?> spec}) async =>
      Preview(await _m.post(app ? '/app/preview' : '/feature/preview', {'spec': spec}));

  Future<Created> create({required bool app, required Map<String, Object?> spec, bool overwrite = false}) async =>
      Created(await _m.post(app ? '/app/create' : '/feature/create', {'spec': spec, 'overwrite': overwrite}));
}

class ProjectInfo {
  ProjectInfo(this.json);

  final Map<String, Object?> json;

  String get root => json['root'] as String;
  String? get packageName => json['packageName'] as String?;
  bool get hasCore => json['hasCore'] == true;
  List<String> get features => (json['features'] as List).cast<String>();

  late final List<RouteGroup> groups = [for (final g in json['groups'] as List) RouteGroup((g as Map).cast())];

  Map<String, Object?> get _helpers => (json['helpers'] as Map).cast();
  bool get hasCoreDependencies => _helpers['coreDependencies'] != null;
  bool get hasResponsiveBuilder => _helpers['responsiveBuilder'] != null;
  bool get hasGenericPages => _helpers['genericLoading'] != null || _helpers['genericFailure'] != null;

  Map<String, bool> get packages => (json['packages'] as Map).cast<String, bool>();
}

class RouteGroup {
  RouteGroup(this.json);

  final Map<String, Object?> json;

  String get id => json['id'] as String;
  String get label => json['label'] as String;
  String get file => json['file'] as String;
  String get featuresDir => json['featuresDir'] as String;

  /// URL prefix of routes in this group (`/` or `/shell`).
  String get path => json['path'] as String;
}

class PreviewFile {
  PreviewFile(this.json);

  final Map<String, Object?> json;

  String get path => json['path'] as String;
  String get content => json['content'] as String;

  /// create, replace or modify.
  String get action => json['action'] as String;
}

class Preview {
  Preview(this.json);

  final Map<String, Object?> json;

  late final List<PreviewFile> files = [for (final f in json['files'] as List) PreviewFile((f as Map).cast())];
  List<String> get notes => (json['notes'] as List? ?? const []).cast<String>();
}

class Created {
  Created(this.json);

  final Map<String, Object?> json;

  List<String> get written => (json['written'] as List).cast<String>();
  List<String> get notes => (json['notes'] as List? ?? const []).cast<String>();
  bool get formatted => (json['format'] as Map?)?['ok'] != false;
  String get formatOutput => (json['format'] as Map?)?['output'] as String? ?? '';
}
