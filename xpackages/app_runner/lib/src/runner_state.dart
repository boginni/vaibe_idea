import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:local_server_client/local_server_client.dart';

import 'runner_api.dart';

/// What the editor shows: a profile file or a run configuration.
sealed class OpenItem {
  const OpenItem();
}

class OpenFile extends OpenItem {
  const OpenFile(this.path);
  final String path;
  @override
  bool operator ==(Object other) => other is OpenFile && other.path == path;
  @override
  int get hashCode => path.hashCode;
}

class OpenConfig extends OpenItem {
  const OpenConfig(this.id);
  final String id;
  @override
  bool operator ==(Object other) => other is OpenConfig && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

/// Everything the page shows: profiles (files + run configurations) and the
/// one being edited, devices, and sessions with their output.
class RunnerState extends ChangeNotifier {
  RunnerState(String serverUrl) : api = RunnerApi(LocalServerClient(serverUrl));

  RunnerApi api;
  String? error;
  String? notice;
  bool connected = false;
  String? projectRoot;
  RunnerStatus? status;

  // --- profiles -------------------------------------------------------------

  ProfileList? profiles;
  List<EnvKey> keys = const [];

  /// The profile shown in the editor and used by Run/Build (the server
  /// remembers it as the active one). Null: the project as it is.
  String? selected;
  Profile? loaded;

  /// The run configurations being edited; differ from [loaded]'s while unsaved.
  List<RunConfig> configs = const [];
  bool get configsDirty => loaded != null && !listEquals(configs, loaded!.configs);

  OpenItem? open;

  /// The open file's text: as saved ([fileText]) and as edited ([draft]).
  /// Null for binary files.
  String? fileText;
  String draft = '';
  bool get fileDirty => fileText != null && draft != fileText;

  bool get dirty => fileDirty || configsDirty;

  /// Bumped when [draft] is replaced from outside the editor (open, revert),
  /// so the editor rebuilds its rows and text field.
  int draftRevision = 0;

  ProfileFile? get openFile => switch (open) {
    OpenFile(:final path) => loaded?.files.where((f) => f.path == path).firstOrNull,
    _ => null,
  };

  RunConfig? get openConfig => switch (open) {
    OpenConfig(:final id) => configs.where((c) => c.id == id).firstOrNull,
    _ => null,
  };

  // --- run / build ------------------------------------------------------------

  List<Device> devices = const [];
  bool loadingDevices = false;
  String? device;

  /// The configuration Run (F5) starts; per profile.
  final _runConfigIds = <String?, String>{};

  /// Configurations the toolbar offers: the profile's, or the defaults when
  /// no profile is selected.
  List<RunConfig> get runConfigs => selected == null ? profiles?.defaultConfigs ?? const [] : configs;

  RunConfig? get runConfig {
    final list = runConfigs;
    return list.where((c) => c.id == _runConfigIds[selected]).firstOrNull ?? list.firstOrNull;
  }

  void pickRunConfig(String id) {
    _runConfigIds[selected] = id;
    notifyListeners();
  }

  List<Session> sessions = const [];
  String? shownSession;
  final logs = <String, List<LogLine>>{};
  Timer? _poll;
  bool _polling = false;

  Session? get current => sessions.where((s) => s.id == shownSession).firstOrNull;

  /// The newest live run (what the reload/stop buttons act on).
  Session? get liveRun => sessions.reversed.where((s) => s.isRun && s.alive).firstOrNull;

  Future<void> connect(String serverUrl, {String? project}) async {
    try {
      error = null;
      api = RunnerApi(LocalServerClient(serverUrl));
      final info = await api.client.info();
      info.requireModule(moduleName);
      api.client.project = project ?? info.defaultProject;
      projectRoot = api.client.project;
      status = await api.status();
      connected = true;
      notifyListeners();
      // Devices take seconds (flutter devices); don't wait for them.
      unawaited(loadDevices());
      await refreshSessions();
      shownSession = sessions.lastOrNull?.id;
      _poll = Timer.periodic(const Duration(milliseconds: 700), (_) => _tick());
      await Future.wait([reloadProfiles(selectActive: true), loadKeys()]);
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

  Future<void> reloadProfiles({bool selectActive = false}) async {
    try {
      profiles = await api.profiles();
      if (selectActive) {
        await select(profiles!.active, activate: false);
      } else {
        notifyListeners();
      }
    } catch (e) {
      report(e);
    }
  }

  Future<void> loadKeys() async {
    try {
      keys = await api.keys();
      notifyListeners();
    } catch (e) {
      report(e);
    }
  }

  /// Shows [name] in the editor and makes it the profile runs use. Unsaved
  /// edits must be saved or dropped first.
  Future<void> select(String? name, {bool activate = true}) async {
    try {
      loaded = name == null ? null : await api.profile(name);
      selected = name;
      configs = loaded?.configs ?? const [];
      if (activate) await api.activate(name);
      final file = loaded?.files.firstOrNull;
      final config = loaded?.configs.firstOrNull;
      await _openItem(
        file != null
            ? OpenFile(file.path)
            : config != null
            ? OpenConfig(config.id)
            : null,
      );
    } catch (e) {
      report(e);
    }
  }

  /// Opens a file or configuration; unsaved file edits must be handled first.
  Future<void> openItem(OpenItem? item) async {
    try {
      await _openItem(item);
    } catch (e) {
      report(e);
    }
  }

  Future<void> _openItem(OpenItem? item) async {
    open = item;
    fileText = null;
    if (item case OpenFile(:final path) when selected != null) {
      final file = loaded?.files.where((f) => f.path == path).firstOrNull;
      if (file != null && !file.binary) fileText = await api.fileText(selected!, path);
    }
    draft = fileText ?? '';
    draftRevision++;
    notifyListeners();
  }

  void edit(String text) {
    final wasDirty = dirty;
    draft = text;
    if (wasDirty != dirty) notifyListeners();
  }

  /// Drops unsaved edits of the open file and the configurations.
  void revert() {
    draft = fileText ?? '';
    configs = loaded?.configs ?? const [];
    if (open is OpenConfig && openConfig == null) open = null;
    draftRevision++;
    notifyListeners();
  }

  /// Saves the open file and the configurations.
  Future<bool> save() async {
    final name = selected;
    if (name == null || !dirty) return true;
    try {
      if (open case OpenFile(:final path) when fileDirty) {
        loaded = await api.putFile(name, path, text: draft);
        fileText = draft;
      }
      if (configsDirty) {
        loaded = await api.save(name, configs: configs);
        configs = loaded!.configs;
      }
      await reloadProfiles();
      return true;
    } catch (e) {
      report(e);
      return false;
    }
  }

  Future<void> saveInfo({String? category, String? description, String? newName}) async {
    final name = selected;
    if (name == null) return;
    try {
      // Metadata only: unsaved edits stay as they are.
      final saved = await api.save(name, category: category, description: description, newName: newName);
      loaded = saved;
      selected = saved.name;
      if (newName != null) {
        _runConfigIds[saved.name] = _runConfigIds.remove(name) ?? '';
        await api.activate(selected);
      }
      await reloadProfiles();
    } catch (e) {
      report(e);
    }
  }

  Future<void> create(
    String name, {
    String? from,
    String category = 'debug',
    String description = '',
    bool importEnv = false,
  }) async {
    try {
      await api.create(name, from: from, category: category, description: description, importEnv: importEnv);
      await reloadProfiles();
      await select(name);
    } catch (e) {
      report(e);
    }
  }

  Future<void> delete(String name) async {
    try {
      await api.delete(name);
      if (selected == name) await select(null);
      await reloadProfiles();
    } catch (e) {
      report(e);
    }
  }

  // --- profile files ----------------------------------------------------------

  /// Adds or replaces a file of the selected profile and opens it.
  Future<bool> putFile(String path, {String? text, bool fromProject = false, String? fromPath}) async {
    final name = selected;
    if (name == null) return false;
    try {
      loaded = await api.putFile(name, path, text: text, fromProject: fromProject, fromPath: fromPath);
      final clean = path.trim().replaceAll('\\', '/').replaceFirst(RegExp(r'^\./'), '');
      final saved = loaded!.files.where((f) => f.path == clean).firstOrNull;
      await reloadProfiles();
      await _openItem(saved == null ? open : OpenFile(saved.path));
      return true;
    } catch (e) {
      report(e);
      return false;
    }
  }

  Future<void> removeFile(String path) async {
    final name = selected;
    if (name == null) return;
    try {
      loaded = await api.removeFile(name, path);
      // Configs can't pass a file the profile no longer has.
      configs = [
        for (final c in configs) c.copyWith(defineFiles: [...c.defineFiles.where((f) => f != path)]),
      ];
      if (configsDirty) loaded = await api.save(name, configs: configs);
      await reloadProfiles();
      if (open == OpenFile(path)) await _openItem(null);
      notifyListeners();
    } catch (e) {
      report(e);
    }
  }

  /// Swaps the selected profile's files into the project now ([restore]: puts
  /// the project's own files back instead).
  Future<void> applyFiles({bool restore = false}) async {
    try {
      final notes = await api.applyFiles(restore ? null : selected);
      say(notes.isEmpty ? 'Project files already up to date.' : notes.join('\n'));
      if (selected case final name?) loaded = await api.profile(name);
      await reloadProfiles();
    } catch (e) {
      report(e);
    }
  }

  // --- run configurations -----------------------------------------------------

  void updateConfig(RunConfig config) {
    configs = [for (final c in configs) c.id == config.id ? config : c];
    notifyListeners();
  }

  void addConfig({RunConfig? from}) {
    final id = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final envs = loaded?.files.where((f) => f.isEnv).map((f) => f.path).take(1).toList() ?? const [];
    final config = from == null
        ? RunConfig(id: id, name: 'Run ${configs.length + 1}', defineFiles: envs)
        : RunConfig.fromJson({...from.toJson(), 'id': id, 'name': '${from.name} copy'});
    configs = [...configs, config];
    open = OpenConfig(id);
    fileText = null;
    notifyListeners();
  }

  void removeConfig(String id) {
    configs = [...configs.where((c) => c.id != id)];
    if (open == OpenConfig(id)) open = null;
    notifyListeners();
  }

  // --- run / build ------------------------------------------------------------

  Future<void> loadDevices({bool refresh = false}) async {
    loadingDevices = true;
    notifyListeners();
    try {
      devices = await api.devices(refresh: refresh);
      if (device == null || !devices.any((d) => d.id == device)) {
        device = devices.where((d) => d.supported).firstOrNull?.id;
      }
    } catch (e) {
      report(e);
    } finally {
      loadingDevices = false;
      notifyListeners();
    }
  }

  void pickDevice(String? id) {
    device = id;
    notifyListeners();
  }

  /// Starts [config] (default: the toolbar's) with the selected profile.
  /// Saves first: what's on screen is what runs.
  Future<void> start([RunConfig? config]) async {
    config ??= runConfig;
    if (config == null) return report('Add a run configuration first.');
    if (config.isRun && config.device.isEmpty && device == null) return report('Pick a device first.');
    if (!await save()) return;
    try {
      _add(await api.launch(profile: selected, config: config, device: device));
      if (selected case final name?) loaded = await api.profile(name);
      await reloadProfiles();
    } catch (e) {
      report(e);
    }
  }

  /// Stops [session] and starts its configuration again with the current
  /// profile (files and defines are applied at launch).
  Future<void> rerun(Session session) async {
    await stop(session);
    await start(session.config);
  }

  void _add(Session s) {
    sessions = [...sessions, s];
    shownSession = s.id;
    notifyListeners();
  }

  Future<void> reload(Session session, {bool full = false}) async {
    try {
      await api.reload(session.id, full: full);
    } catch (e) {
      // The console shows compile errors; keep the banner short.
      report(e);
    }
    await _tick();
  }

  Future<void> stop(Session session) async {
    try {
      await api.stop(session.id);
    } catch (e) {
      report(e);
    }
    await _tick();
  }

  void show(String id) {
    shownSession = id;
    notifyListeners();
  }

  Future<void> clearFinished() async {
    try {
      await api.clearFinished();
      await refreshSessions();
      for (final id in logs.keys.toList()) {
        if (!sessions.any((s) => s.id == id)) logs.remove(id);
      }
      if (current == null) shownSession = sessions.lastOrNull?.id;
      notifyListeners();
    } catch (e) {
      report(e);
    }
  }

  Future<void> refreshSessions() async {
    sessions = await api.sessions();
  }

  var _idleTicks = 0;

  /// Live sessions are polled often; when nothing runs, the list is only
  /// refreshed every few seconds (to see sessions started elsewhere).
  Future<void> _tick() async {
    if (_polling) return;
    final anyAlive = sessions.any((s) => s.alive);
    if (!anyAlive && ++_idleTicks % 5 != 0 && !_needsLog()) return;
    _polling = true;
    try {
      await refreshSessions();
      for (final s in sessions) {
        final lines = logs[s.id] ??= [];
        final since = lines.isEmpty ? 0 : lines.last.seq;
        if (s.lastSeq <= since || (s.id != shownSession && !s.alive)) continue;
        final (_, fresh) = await api.session(s.id, since: since);
        lines.addAll(fresh);
        if (lines.length > 6000) lines.removeRange(0, lines.length - 5000);
      }
      if (shownSession == null || current == null) shownSession = sessions.lastOrNull?.id;
      notifyListeners();
    } catch (_) {
      // Server restarting; the next tick retries.
    } finally {
      _polling = false;
    }
  }

  /// The shown session has output we haven't fetched (e.g. just selected).
  bool _needsLog() {
    final s = current;
    if (s == null) return false;
    final lines = logs[s.id];
    return lines == null || (lines.isEmpty ? 0 : lines.last.seq) < s.lastSeq;
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }
}
