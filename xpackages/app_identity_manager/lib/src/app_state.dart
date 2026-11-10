import 'package:flutter/foundation.dart';

import 'api.dart';

const platforms = ['android', 'ios', 'linux'];

/// Connection + loaded project data shared by every page.
class AppState extends ChangeNotifier {
  AppState({required String serverUrl}) : _api = ApiClient(serverUrl);

  ApiClient _api;
  ApiClient get api => _api;

  Map<String, Object?>? serverInfo;
  String? projectRoot;
  Map<String, Object?>? project;
  String? error;
  bool busy = false;
  final List<ShellResult> history = [];

  /// Bumped after every write so icon previews skip the browser cache.
  int revision = 0;

  bool get connected => serverInfo != null;
  bool get execAllowed => serverInfo?['allowExec'] == true;

  Map<String, Object?> idsFor(String platform) =>
      ((project?['ids'] as Map?)?[platform] as Map?)?.cast<String, Object?>() ?? const {};

  List<Map<String, Object?>> iconsFor(String platform) =>
      ((project?['icons'] as Map?)?[platform] as List?)
          ?.cast<Map>()
          .map((e) => e.cast<String, Object?>())
          .toList() ??
      const [];

  bool hasPlatform(String platform) =>
      ((project?['platformDirs'] as Map?)?[platform] as bool?) ?? false;

  Future<T?> _run<T>(Future<T> Function() task) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      return await task();
    } catch (e) {
      error = '$e';
      return null;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> connect(String serverUrl, {String? root}) => _run(() async {
        _api = ApiClient(serverUrl.replaceAll(RegExp(r'/+$'), ''));
        serverInfo = null;
        final info = await _api.info();
        final modules = (info['modules'] as List? ?? const []).map((m) => (m as Map)['name']);
        if (!modules.contains('app-identity')) {
          throw ApiException('Server at $serverUrl has no "app-identity" module.');
        }
        serverInfo = info;
        final target = (root?.isNotEmpty ?? false) ? root : serverInfo!['defaultProject'] as String?;
        if (target != null) await _load(target);
      });

  Future<void> openProject(String root) => _run(() => _load(root));

  Future<void> refresh() async {
    if (projectRoot != null) await openProject(projectRoot!);
  }

  Future<void> _load(String root) async {
    project = await _api.project(root);
    projectRoot = project!['root'] as String;
    revision++;
  }

  Future<Map<String, ChangeReport>?> setIds(Map<String, String> ids) => _run(() async {
        final res = await _api.setIds(projectRoot!, ids);
        await _load(projectRoot!);
        return (res['reports'] as Map).map(
            (k, v) => MapEntry(k as String, ChangeReport.fromJson(v)));
      });

  Future<ChangeReport?> setIcon({
    required Uint8List image,
    required List<String> platforms,
    required String background,
    required bool androidAdaptive,
    required double androidForegroundScale,
  }) =>
      _run(() async {
        final res = await _api.setIcon(projectRoot!,
            image: image,
            platforms: platforms,
            background: background,
            androidAdaptive: androidAdaptive,
            androidForegroundScale: androidForegroundScale);
        await _load(projectRoot!);
        return ChangeReport.fromJson(res['report']);
      });

  Future<ShellResult?> exec(String command) => _run(() async {
        final result = await _api.exec(projectRoot!, command);
        history.insert(0, result);
        return result;
      });

  Uri fileUrl(String path) => _api.fileUrl(projectRoot!, path, revision);
}
