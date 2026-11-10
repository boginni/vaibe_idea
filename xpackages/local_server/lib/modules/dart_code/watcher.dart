import 'dart:async';
import 'dart:io';

import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;

import 'architecture.dart';
import 'entity.dart';
import 'scaffold.dart';

/// Watches the repository folder. When an interface shows up (or gains
/// members) it logs what's missing and, with [autoApply], scaffolds it.
class RepositoryWatcher {
  Project? project;
  bool autoApply = false;
  StreamSubscription<FileSystemEvent>? _sub;
  final _pending = <String, Timer>{};
  final List<Map<String, Object?>> events = [];
  int _nextId = 1;

  bool get running => _sub != null;

  void start(Project project, {required bool autoApply}) {
    stop();
    this.project = project;
    this.autoApply = autoApply;
    final recipe = Recipe.load(project);
    final dir = project.dir(recipe.repositoryDir);
    if (!dir.existsSync()) throw BadRequest('${recipe.repositoryDir} does not exist.');
    _sub = dir.watch(events: FileSystemEvent.create | FileSystemEvent.modify | FileSystemEvent.move)
        .listen((e) {
      final path = e is FileSystemMoveEvent ? (e.destination ?? e.path) : e.path;
      if (!path.endsWith('.dart')) return;
      // Editors write in bursts; wait for the file to settle.
      _pending[path]?.cancel();
      _pending[path] = Timer(const Duration(milliseconds: 800), () => _check(path));
    });
    _log('watch', 'Watching ${recipe.repositoryDir} (auto-apply ${autoApply ? 'on' : 'off'})');
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    for (final t in _pending.values) {
      t.cancel();
    }
    _pending.clear();
    if (project != null) _log('watch', 'Stopped');
  }

  Future<void> _check(String absolutePath) async {
    final project = this.project;
    if (project == null || !File(absolutePath).existsSync()) return;
    final rel = project.relative(absolutePath);
    try {
      final recipe = Recipe.load(project);
      final index = CodeIndex.scan(project, recipe);
      final file = index.fileByPath(rel);
      if (file == null) return;
      if (file.hasErrors) {
        _log('skipped', '$rel has syntax errors (${file.errors.first}); waiting for a clean save.', path: rel);
        return;
      }
      for (final (f, decl) in repositoryInterfaces(index, recipe).where((e) => e.$1.path == rel)) {
        // Signatures that no longer match the interface: reported, never
        // auto-applied (syncing is offered in the UI).
        final drift = driftOf(graphOf(index, recipe, decl.name));
        if (drift.isNotEmpty) {
          _log('drift', '${decl.name}: ${drift.length} member(s) differ from the interface', path: rel,
              repository: decl.name,
              files: [for (final d in drift) '${d['member']}: ${(d['layers'] as List).join(', ')}']);
        }
        final status = repositoryStatus(index, recipe, f, decl);
        if (status.complete) continue;
        final plan = planRepository(project, index, recipe, decl.name);
        if (plan.changes.isEmpty) continue;
        if (!autoApply) {
          _log('detected', '${decl.name}: ${plan.changes.length} change(s) pending', path: rel, repository: decl.name,
              files: plan.changes.map((c) => '${c.action} ${c.path}').toList());
          continue;
        }
        final result = await applyPlan(project, plan);
        _log('scaffolded', '${decl.name}: wrote ${plan.changes.length} file(s)', path: rel, repository: decl.name,
            files: (result['written'] as List).cast<String>(), warnings: plan.warnings);
      }
    } catch (e) {
      _log('error', '$e', path: rel);
    }
  }

  void _log(String type, String message,
      {String? path, String? repository, List<String>? files, List<String>? warnings}) {
    events.add({
      'id': _nextId++,
      'time': DateTime.now().toIso8601String(),
      'type': type,
      'message': message,
      'path': ?path,
      'repository': ?repository,
      'files': ?files,
      'warnings': ?warnings,
    });
    if (events.length > 200) events.removeAt(0);
    stdout.writeln('[dart-code] $type: $message');
  }

  Map<String, Object?> toJson({int since = 0}) => {
        'running': running,
        'autoApply': autoApply,
        'project': project?.root,
        'dir': project == null ? null : p.join(project!.root, Recipe.load(project!).repositoryDir),
        'events': events.where((e) => (e['id'] as int) > since).toList(),
      };
}
