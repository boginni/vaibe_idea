import 'dart:convert';
import 'dart:typed_data';

import 'package:local_server_client/local_server_client.dart';

const moduleName = 'assets';

/// Typed calls to local_server's `assets` module. Every change returns the
/// package as it is afterwards (the generated class already rewritten).
class AssetsApi {
  AssetsApi(this.client);

  final LocalServerClient client;
  ModuleClient get _m => client.module(moduleName);

  Future<List<PackageSummary>> packages() async => [
    for (final p in (await _m.get('/packages'))['packages'] as List) PackageSummary((p as Map).cast()),
  ];

  Future<AssetPackage> package(String name) async => AssetPackage(await _m.get('/package', {'name': name}));

  Future<Change> _change(String path, Map<String, Object?> body) async => Change(await _m.post(path, body));

  Future<Change> generate(String package) => _change('/generate', {'package': package});

  Future<Change> setUp(String package, {String? className}) =>
      _change('/setup', {'package': package, 'className': ?className});

  Future<Change> createPackage(String name, {String? className, String? description}) =>
      _change('/create-package', {'name': name, 'className': ?className, 'description': ?description});

  Future<Change> upload(String package, String folder, List<(String, Uint8List)> files, {bool overwrite = false}) =>
      _change('/upload', {
        'package': package,
        'folder': folder,
        'overwrite': overwrite,
        'files': [
          for (final (name, bytes) in files) {'name': name, 'data': base64Encode(bytes)},
        ],
      });

  Future<Change> createFolder(String package, String path) => _change('/folder', {'package': package, 'path': path});

  /// Renames or moves a file or folder; [updateReferences] rewrites
  /// `Class.oldName` → `Class.newName` in the code.
  Future<Change> rename(String package, String from, String to, {bool updateReferences = true}) =>
      _change('/rename', {'package': package, 'from': from, 'to': to, 'updateReferences': updateReferences});

  Future<Change> delete(String package, List<String> paths) => _change('/delete', {'package': package, 'paths': paths});
}

class PackageSummary {
  PackageSummary(this.json);

  final Map<String, Object?> json;

  String get name => json['name'] as String;
  bool get hasAssets => json['hasAssets'] == true;
  bool get setUp => json['setUp'] == true;
  String? get className => json['className'] as String?;
  int get assetCount => json['assetCount'] as int? ?? 0;
  bool get inSync => json['inSync'] != false;
}

class AssetPackage {
  AssetPackage(this.json);

  final Map<String, Object?> json;

  String get name => json['name'] as String;
  String get dir => json['dir'] as String;
  bool get setUp => json['setUp'] == true;
  String get className => json['className'] as String;
  String? get classFile => json['classFile'] as String?;
  bool get generatedOnly => json['generatedOnly'] != false;
  bool get inSync => json['inSync'] == true;

  /// Relative to the package, `assets` first.
  List<String> get folders => (json['folders'] as List).cast<String>();

  late final List<Asset> assets = [for (final a in json['assets'] as List) Asset((a as Map).cast(), className)];

  Map<String, Object?> get _code => (json['code'] as Map).cast();
  String? get currentCode => _code['current'] as String?;
  String get nextCode => _code['next'] as String;
  bool get codeInSync => _code['inSync'] == true;

  Map<String, Object?> get _pubspec => (json['pubspec'] as Map).cast();
  List<String>? get pubspecEntries => (_pubspec['current'] as List?)?.cast<String>();
  List<String> get wantedEntries => (_pubspec['wanted'] as List).cast<String>();
  bool get pubspecInSync => _pubspec['inSync'] == true;

  /// Constants the code uses that the regenerated class won't have.
  List<(String, int)> get broken => [
    for (final b in json['broken'] as List) ((b as Map)['constant'] as String, b['usages'] as int),
  ];
}

class Asset {
  Asset(this.json, this.className);

  final Map<String, Object?> json;
  final String className;

  /// Relative to the package: `assets/icons/home.svg`.
  String get path => json['path'] as String;

  /// Relative to the project, for `/api/file`.
  String get projectPath => json['projectPath'] as String;
  String get constant => json['constant'] as String;
  String get value => json['value'] as String;
  int get size => json['size'] as int;
  int get usages => json['usages'] as int;

  String get name => path.split('/').last;
  String get folder => path.substring(0, path.lastIndexOf('/'));
  String get extension => name.contains('.') ? name.split('.').last.toLowerCase() : '';
  String get reference => '$className.$constant';

  bool get isRaster => const {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'}.contains(extension);
  bool get isSvg => extension == 'svg';
}

class Change {
  Change(this.json);

  final Map<String, Object?> json;

  AssetPackage get package => AssetPackage((json['package'] as Map).cast());
  Map<String, Object?> get report => (json['report'] as Map).cast();

  List<String> get written => (report['written'] as List? ?? const []).cast<String>();
  List<String> get references => (report['references'] as List? ?? const []).cast<String>();
  Map<String, String> get renamed => (report['renamed'] as Map? ?? const {}).cast<String, String>();
}
