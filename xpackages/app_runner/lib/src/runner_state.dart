import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:local_server_client/local_server_client.dart';

import 'runner_api.dart';

/// The project's root `.env`, editable and runnable like a profile.
const rootEnv = '.env';

/// Everything the page shows: profiles and the one being edited, devices,
/// run/build settings and sessions with their output.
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
  /// remembers it as the active one). Null: run without an env file.
  String? selected;
  Profile? loaded;

  /// The editor's text; differs from [loaded] while unsaved.
  String draft = '';
  bool get dirty => loaded != null && draft != loaded!.text;

  /// Bumped when [draft] is replaced from outside the editor (load, revert),
  /// so the editor rebuilds its rows and text field.
  int draftRevision = 0;

  // --- run / build ------------------------------------------------------------

  List<Device> devices = const [];
  bool loadingDevices = false;
  String? device;
  String runMode = 'debug';
  String buildPlatform = 'apk';
  String buildMode = 'release';

  /// Entry point; empty means lib/main.dart.
  String target = '';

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

  /// Shows [name] in the editor and makes it the profile runs use.
  /// Unsaved edits of the previous one must be saved or dropped first.
  Future<void> select(String? name, {bool activate = true}) async {
    try {
      loaded = name == null ? null : await api.profile(name);
      selected = name;
      draft = loaded?.text ?? '';
      draftRevision++;
      if (activate) await api.activate(name);
      notifyListeners();
    } catch (e) {
      report(e);
    }
  }

  void edit(String text) {
    final wasDirty = dirty;
    draft = text;
    if (wasDirty != dirty) notifyListeners();
  }

  void revert() {
    draft = loaded?.text ?? '';
    draftRevision++;
    notifyListeners();
  }

  Future<bool> save() async {
    final name = selected;
    if (name == null || !dirty) return true;
    try {
      loaded = await api.save(name, text: draft);
      await reloadProfiles();
      return true;
    } catch (e) {
      report(e);
      return false;
    }
  }

  Future<void> saveInfo({String? category, String? description, String? newName}) async {
    final name = selected;
    if (name == null || name == rootEnv) return;
    try {
      // Metadata only: the file's text (and any unsaved draft) stays as is.
      loaded = await api.save(name, category: category, description: description, newName: newName);
      selected = loaded!.name;
      if (newName != null) await api.activate(selected);
      await reloadProfiles();
    } catch (e) {
      report(e);
    }
  }

  Future<void> create(String name, {String? from, String category = 'debug', String description = ''}) async {
    try {
      await api.create(name, from: from, category: category, description: description);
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

  Future<void> applyToRoot(String name) async {
    try {
      final backup = await api.applyToRoot(name);
      say('Copied "$name" to .env${backup.isEmpty ? '' : ' (previous one saved as $backup)'}.');
      if (selected == rootEnv) await select(rootEnv, activate: false);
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

  void setRunOptions({String? device, String? runMode, String? buildPlatform, String? buildMode, String? target}) {
    this.device = device ?? this.device;
    this.runMode = runMode ?? this.runMode;
    this.buildPlatform = buildPlatform ?? this.buildPlatform;
    this.buildMode = buildMode ?? this.buildMode;
    this.target = target ?? this.target;
    notifyListeners();
  }

  String? get _target => target.trim().isEmpty ? null : target.trim();

  /// Saves the profile first: what's on screen is what runs.
  Future<void> run() async {
    final d = device;
    if (d == null) return report('Pick a device first.');
    if (!await save()) return;
    try {
      _add(await api.run(device: d, mode: runMode, profile: selected, target: _target));
    } catch (e) {
      report(e);
    }
  }

  Future<void> build() async {
    if (!await save()) return;
    try {
      _add(await api.build(platform: buildPlatform, mode: buildMode, profile: selected, target: _target));
    } catch (e) {
      report(e);
    }
  }

  /// Stops [session] and runs again with its device and mode and the
  /// current profile (for env changes, which need a new build).
  Future<void> rerun(Session session) async {
    await stop(session);
    final d = session.device;
    if (d == null) return;
    if (!await save()) return;
    try {
      _add(await api.run(device: d, mode: session.mode, profile: selected, target: _target));
    } catch (e) {
      report(e);
    }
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
