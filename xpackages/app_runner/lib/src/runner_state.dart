import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:local_server_client/local_server_client.dart';

import 'runner_api.dart';

/// Everything the page shows: profiles and the one being edited (its
/// configuration and files), devices, and sessions with their output.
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

  /// The configuration being edited; differs from [loaded]'s while unsaved.
  RunConfig config = const RunConfig();
  bool get configDirty => loaded != null && config != loaded!.config;

  /// The file open in the editor (project path).
  String? openPath;

  /// The open file's text: as saved ([fileText]) and as edited ([draft]).
  /// Null for binary files.
  String? fileText;
  String draft = '';
  bool get fileDirty => fileText != null && draft != fileText;

  bool get dirty => fileDirty || configDirty;

  /// Bumped when [draft] or [config] are replaced from outside the editor
  /// (open, revert, save), so editors rebuild their fields.
  int draftRevision = 0;

  ProfileFile? get openFile => loaded?.files.where((f) => f.path == openPath).firstOrNull;

  /// What Run/Build starts: the profile's configuration (a debug run with no
  /// profile).
  RunConfig get runConfig => selected == null ? const RunConfig() : config;

  // --- run / build ------------------------------------------------------------

  List<Device> devices = const [];
  bool loadingDevices = false;
  String? device;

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
      config = loaded?.config ?? const RunConfig();
      if (activate) await api.activate(name);
      await _openFile(loaded?.files.firstOrNull?.path);
    } catch (e) {
      report(e);
    }
  }

  /// Opens a file of the profile; unsaved file edits must be handled first.
  Future<void> openFileAt(String? path) async {
    try {
      await _openFile(path);
    } catch (e) {
      report(e);
    }
  }

  Future<void> _openFile(String? path) async {
    openPath = path;
    fileText = null;
    final file = openFile;
    if (file != null && !file.binary) fileText = await api.fileText(selected!, file.path);
    draft = fileText ?? '';
    draftRevision++;
    notifyListeners();
  }

  void edit(String text) {
    final wasDirty = dirty;
    draft = text;
    if (wasDirty != dirty) notifyListeners();
  }

  void updateConfig(RunConfig next) {
    config = next;
    notifyListeners();
  }

  /// Drops unsaved edits of the open file and the configuration.
  void revert() {
    draft = fileText ?? '';
    config = loaded?.config ?? const RunConfig();
    draftRevision++;
    notifyListeners();
  }

  /// Saves the open file and the configuration.
  Future<bool> save() async {
    final name = selected;
    if (name == null || !dirty) return true;
    try {
      if (fileDirty && openPath != null) {
        loaded = await api.putFile(name, openPath!, text: draft);
        fileText = draft;
      }
      if (configDirty) {
        loaded = await api.save(name, config: config);
        config = loaded!.config;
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
      if (newName != null) await api.activate(selected);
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

  /// The server may change which files the configuration passes with the
  /// files (a new `.env` is passed to --dart-define-from-file, a removed file
  /// isn't); take that over, keeping unsaved edits of the other fields.
  void _takeServerDefines() {
    config = config.copyWith(defineFiles: loaded!.config.defineFiles);
    draftRevision++;
  }

  /// Adds or replaces a file of the selected profile and opens it.
  Future<bool> putFile(String path, {String? text, bool fromProject = false, String? fromPath}) async {
    final name = selected;
    if (name == null) return false;
    try {
      loaded = await api.putFile(name, path, text: text, fromProject: fromProject, fromPath: fromPath);
      _takeServerDefines();
      final clean = path.trim().replaceAll('\\', '/').replaceFirst(RegExp(r'^\./'), '');
      await reloadProfiles();
      await _openFile(loaded!.files.any((f) => f.path == clean) ? clean : openPath);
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
      _takeServerDefines();
      await reloadProfiles();
      if (openPath == path) await _openFile(loaded!.files.firstOrNull?.path);
      notifyListeners();
    } catch (e) {
      report(e);
    }
  }

  /// Whether the configuration passes [path] with --dart-define-from-file.
  bool isDefine(String path) => config.defineFiles.contains(path);

  void setDefine(String path, bool on) => updateConfig(
    config.copyWith(defineFiles: on ? [...config.defineFiles, path] : [...config.defineFiles.where((f) => f != path)]),
  );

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

  /// Runs or builds the selected profile (saved first: what's on screen is
  /// what runs).
  Future<void> start() => _launch(selected);

  Future<void> _launch(String? profile) async {
    final c = profile == selected ? runConfig : null;
    if ((c?.isRun ?? true) && (c?.device.isEmpty ?? true) && device == null) return report('Pick a device first.');
    if (profile == selected && !await save()) return;
    try {
      _add(await api.launch(profile: profile, device: device));
      if (selected case final name?) loaded = await api.profile(name);
      await reloadProfiles();
    } catch (e) {
      report(e);
    }
  }

  /// Stops [session] and starts its profile again (files and defines are
  /// applied at launch).
  Future<void> rerun(Session session) async {
    await stop(session);
    await _launch(session.profile);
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
