import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:local_server_client/local_server_client.dart';

const moduleName = 'dart-code';

/// Connection, project index and the currently opened file.
class ExplorerState extends ChangeNotifier {
  ExplorerState({required String serverUrl}) : client = LocalServerClient(serverUrl);

  LocalServerClient client;
  ModuleClient get api => client.module(moduleName);

  ServerInfo? info;
  String? get projectRoot => client.project;
  Map<String, Object?>? recipe;

  List<Map<String, Object?>> files = const [];

  /// Every declared name in the project, used to make types clickable.
  Set<String> knownTypes = const {};

  String? error;
  int _busy = 0;
  bool get busy => _busy > 0;
  bool get connected => info != null;

  Future<T?> run<T>(Future<T> Function() task) async {
    _busy++;
    error = null;
    notifyListeners();
    try {
      return await task();
    } catch (e) {
      error = '$e';
      return null;
    } finally {
      _busy--;
      notifyListeners();
    }
  }

  Future<void> connect(String serverUrl, {String? project}) => run(() async {
        client = LocalServerClient(serverUrl);
        info = null;
        final i = await client.info();
        i.requireModule(moduleName);
        info = i;
        final target = (project?.isNotEmpty ?? false) ? project : i.defaultProject;
        if (target != null) await _open(target);
      });

  Future<void> openProject(String root) => run(() => _open(root));

  Future<void> _open(String root) async {
    client.project = root;
    recipe = await api.get('/recipe');
    await _reindex();
  }

  Future<void> reindex() => run(_reindex);

  Future<void> _reindex() async {
    files = ((await api.get('/index'))['files'] as List).cast<Map<String, Object?>>();
    knownTypes = {
      for (final f in files)
        for (final d in (f['declarations'] as List).cast<Map>()) d['name'] as String,
    };
  }

  /// Opens the file in the IDE; errors go to [error] like any other call.
  Future<void> openInIde(String path, {int? line}) => run(() => client.openInIde(path, line: line));
}
