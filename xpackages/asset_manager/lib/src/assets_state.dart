import 'package:flutter/foundation.dart';
import 'package:local_server_client/local_server_client.dart';

import 'assets_api.dart';

/// Packages, the one being shown and the folder open in it.
class AssetsState extends ChangeNotifier {
  AssetsState(String serverUrl) : api = AssetsApi(LocalServerClient(serverUrl));

  AssetsApi api;
  String? error;
  String? notice;
  bool connected = false;
  bool busy = false;
  String? projectRoot;

  List<PackageSummary> packages = const [];
  AssetPackage? package;
  String folder = 'assets';
  String filter = '';

  /// Bumped after every change so previews reload (same URL, new bytes).
  int revision = 0;

  Future<void> connect(String serverUrl, {String? project}) async {
    try {
      api = AssetsApi(LocalServerClient(serverUrl));
      final info = await api.client.info();
      info.requireModule(moduleName);
      api.client.project = project ?? info.defaultProject;
      projectRoot = api.client.project;
      connected = true;
      await refresh();
      final first = packages.where((p) => p.setUp).firstOrNull ?? packages.where((p) => p.hasAssets).firstOrNull;
      if (first != null) await open(first.name);
    } catch (e) {
      report(e);
    }
  }

  void report(Object e) {
    error = '$e';
    notifyListeners();
  }

  void clearError() {
    error = null;
    notifyListeners();
  }

  void say(String? message) {
    notice = message;
    notifyListeners();
  }

  /// Re-reads everything from disk (picks up files changed outside the app).
  Future<void> refresh() async {
    try {
      packages = await api.packages();
      if (package case final p?) package = await api.package(p.name);
      _keepFolder();
      revision++;
      notifyListeners();
    } catch (e) {
      report(e);
    }
  }

  Future<void> open(String name) async {
    try {
      package = await api.package(name);
      folder = 'assets';
      filter = '';
      notifyListeners();
    } catch (e) {
      report(e);
    }
  }

  void openFolder(String path) {
    folder = path;
    notifyListeners();
  }

  void setFilter(String value) {
    filter = value;
    notifyListeners();
  }

  void _keepFolder() {
    final p = package;
    if (p != null && !p.folders.contains(folder)) folder = 'assets';
  }

  /// What the grid shows: the open folder, or matches anywhere when filtering.
  List<Asset> get visible {
    final p = package;
    if (p == null) return const [];
    final f = filter.trim().toLowerCase();
    if (f.isNotEmpty) {
      return [
        for (final a in p.assets)
          if (a.path.toLowerCase().contains(f) || a.constant.toLowerCase().contains(f)) a,
      ];
    }
    return [
      for (final a in p.assets)
        if (a.folder == folder) a,
    ];
  }

  int countIn(String folderPath) => package?.assets.where((a) => a.folder == folderPath).length ?? 0;

  // --- changes ----------------------------------------------------------------

  /// Runs [action], shows the new package state and says what was written.
  Future<Change?> _apply(Future<Change> Function() action, String Function(Change c) describe) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      final change = await action();
      package = change.package;
      _keepFolder();
      revision++;
      packages = await api.packages();
      final written = change.written;
      notice = [
        describe(change),
        if (written.isNotEmpty) 'Updated ${written.map((w) => w.split('/').last).join(', ')}.',
      ].where((s) => s.isNotEmpty).join(' ');
      return change;
    } catch (e) {
      error = '$e';
      return null;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  String get _pkg => package!.name;

  Future<void> generate() => _apply(() => api.generate(_pkg), (_) => 'Generated.');

  Future<void> setUp(String name, {String? className}) async {
    final change = await _apply(() => api.setUp(name, className: className), (c) => 'Set up ${c.package.className}.');
    if (change != null) folder = 'assets';
  }

  Future<void> createPackage(String name, {String? className, String? description}) async {
    final change = await _apply(
      () => api.createPackage(name, className: className, description: description),
      (c) => 'Created packages/$name and added it to the app\'s pubspec. Run `flutter pub get`.',
    );
    if (change != null) folder = 'assets';
  }

  Future<bool> upload(List<(String, Uint8List)> files, {bool overwrite = false}) async =>
      await _apply(
        () => api.upload(_pkg, folder, files, overwrite: overwrite),
        (_) => 'Added ${files.length == 1 ? files.single.$1 : '${files.length} files'}.',
      ) !=
      null;

  Future<void> createFolder(String name) async {
    final path = '$folder/$name';
    final change = await _apply(() => api.createFolder(_pkg, path), (_) => 'Created $path.');
    if (change != null) openFolder(path);
  }

  Future<void> rename(String from, String to, {bool updateReferences = true}) async {
    final movedFolder = folder == from || folder.startsWith('$from/') ? to + folder.substring(from.length) : null;
    final change = await _apply(() => api.rename(_pkg, from, to, updateReferences: updateReferences), (c) {
      final renamed = c.renamed.entries.map((e) => '${e.key} → ${e.value}').join(', ');
      final refs = c.references;
      return [
        'Moved $from → $to.',
        if (renamed.isNotEmpty) 'Renamed $renamed.',
        if (refs.isNotEmpty) 'Updated references in ${refs.length} file${refs.length == 1 ? '' : 's'}.',
      ].join(' ');
    });
    if (change != null && movedFolder != null) openFolder(movedFolder);
  }

  Future<void> delete(List<String> paths) => _apply(
    () => api.delete(_pkg, paths),
    (_) => 'Deleted ${paths.length == 1 ? paths.single : '${paths.length} items'}.',
  );
}
