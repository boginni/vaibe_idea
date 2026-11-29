import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;

/// The project files a profile swaps in: `.env`, `firebase_options.dart`,
/// `google-services.json`, `GoogleService-Info.plist`, ...
///
/// A profile's files mirror their project paths under `.envs/<name>/files/`
/// (`.envs/qa/files/android/app/google-services.json`). [apply] writes them into
/// the project before a run or build. The project's own version of each file
/// is kept in `.envs/.originals/` the first time a profile replaces it and
/// comes back when the applied profile doesn't have that file (or with
/// [apply] of none). What is applied is tracked in `.envs/applied.json`, so a
/// file edited in the project after it was applied is backed up to
/// `.envs/.backup/` instead of being overwritten silently.
class ProfileFiles {
  ProfileFiles(this.project, this.envDir);

  final Project project;

  /// `<project>/.envs`.
  final Directory envDir;

  Directory dirOf(String profile) => Directory(p.join(envDir.path, profile, 'files'));
  Directory get _originals => Directory(p.join(envDir.path, '.originals'));
  Directory get _backups => Directory(p.join(envDir.path, '.backup'));
  File get _appliedFile => File(p.join(envDir.path, 'applied.json'));

  /// Normalized project-relative path, refusing paths outside the project
  /// and the profile store itself.
  String checkPath(String rel) {
    final clean = rel.trim().replaceAll(r'\', '/');
    if (clean.isEmpty) throw BadRequest('Missing file path.');
    if (p.isAbsolute(clean)) throw BadRequest('Use a path relative to the project: $rel');
    final full = project.resolve(clean);
    final normalized = p.posix.normalize(p.relative(full, from: project.root).replaceAll(r'\', '/'));
    final first = normalized.split('/').first;
    if (normalized == '.' || first == '.envs' || first == '.git') {
      throw BadRequest('Can\'t be a profile file: $normalized');
    }
    return normalized;
  }

  File _stored(String profile, String rel) => File(p.join(dirOf(profile).path, rel));

  /// Paths of [profile]'s files, sorted.
  List<String> paths(String profile) {
    final dir = dirOf(profile);
    if (!dir.existsSync()) return const [];
    return [
      for (final f in dir.listSync(recursive: true, followLinks: false).whereType<File>())
        p.relative(f.path, from: dir.path).replaceAll(r'\', '/'),
    ]..sort();
  }

  List<Map<String, Object?>> list(String profile) {
    final applied = _applied();
    return [
      for (final rel in paths(profile))
        () {
          final stored = _stored(profile, rel);
          final inProject = project.file(rel);
          final bytes = stored.readAsBytesSync();
          final exists = inProject.existsSync();
          return {
            'path': rel,
            'size': bytes.length,
            'binary': _isBinary(bytes),
            'inProject': exists,
            // The project currently has exactly this content.
            'sameAsProject': exists && _hash(inProject.readAsBytesSync()) == _hash(bytes),
            'applied': applied.profile == profile && applied.files.containsKey(rel),
          };
        }(),
    ];
  }

  Map<String, Object?> read(String profile, String rel) {
    rel = checkPath(rel);
    final file = _stored(profile, rel);
    if (!file.existsSync()) throw BadRequest('"$profile" has no file $rel.');
    final bytes = file.readAsBytesSync();
    final binary = _isBinary(bytes);
    return {'path': rel, 'binary': binary, 'size': bytes.length, 'text': binary ? null : utf8.decode(bytes)};
  }

  /// Adds or replaces [rel] in [profile] with [text], a copy of the
  /// project's current file ([fromProject]), or a file anywhere on disk
  /// ([fromPath], e.g. a google-services.json just downloaded).
  void put(String profile, String rel, {String? text, bool fromProject = false, String? fromPath}) {
    rel = checkPath(rel);
    final List<int> bytes;
    if (text != null) {
      bytes = utf8.encode(text);
    } else if (fromPath != null && fromPath.trim().isNotEmpty) {
      final source = File(
        fromPath.trim().startsWith('~/')
            ? p.join(Platform.environment['HOME'] ?? '', fromPath.trim().substring(2))
            : fromPath.trim(),
      );
      if (!source.existsSync()) throw BadRequest('File not found: $fromPath');
      bytes = source.readAsBytesSync();
    } else if (fromProject) {
      final source = project.file(rel);
      if (!source.existsSync()) throw BadRequest('The project has no $rel.');
      bytes = source.readAsBytesSync();
    } else {
      bytes = const [];
    }
    final file = _stored(profile, rel);
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes);
  }

  void remove(String profile, String rel) {
    rel = checkPath(rel);
    final file = _stored(profile, rel);
    if (file.existsSync()) file.deleteSync();
    _pruneEmpty(file.parent, dirOf(profile));
  }

  /// Content fingerprint of [profile]'s files (detects changes after a run).
  String fingerprint(String? profile) {
    if (profile == null) return '';
    return [for (final rel in paths(profile)) '$rel:${_hash(_stored(profile, rel).readAsBytesSync())}'].join(';');
  }

  /// Call after the profile's folder was renamed.
  void renamed(String from, String to) {
    final applied = _applied();
    if (applied.profile == from) _saveApplied(_Applied(to, applied.files));
  }

  void copy(String from, String to) {
    for (final rel in paths(from)) {
      final target = _stored(to, rel);
      target.parent.createSync(recursive: true);
      _stored(from, rel).copySync(target.path);
    }
  }

  /// Call before deleting the profile: puts the project's own files back if
  /// this profile's are in the project.
  void deleting(String profile) {
    if (_applied().profile == profile) apply(null);
  }

  bool has(String profile, String rel) => _stored(profile, checkPath(rel)).existsSync();

  /// The profile whose files are in the project now, and those paths.
  Map<String, Object?> status() {
    final a = _applied();
    return {'profile': a.profile, 'files': a.files.keys.toList()..sort()};
  }

  /// Puts [profile]'s files in the project and restores the originals of
  /// files a previously applied profile replaced but this one doesn't have.
  /// Null applies no files (restores everything). Returns what it did, one
  /// line each, for the run's console.
  List<String> apply(String? profile) {
    final applied = _applied();
    final wanted = profile == null ? const <String>[] : paths(profile);
    final notes = <String>[];
    final next = <String, String>{};

    // Restore files this profile doesn't replace.
    for (final MapEntry(key: rel, value: hash) in applied.files.entries) {
      if (wanted.contains(rel)) continue;
      final target = project.file(rel);
      _backupIfEdited(target, rel, hash, notes);
      final original = File(p.join(_originals.path, rel));
      if (original.existsSync()) {
        target.parent.createSync(recursive: true);
        original.copySync(target.path);
        original.deleteSync();
        _pruneEmpty(original.parent, _originals);
        notes.add('Restored the project\'s $rel');
      } else {
        // The project didn't have it before.
        if (target.existsSync()) target.deleteSync();
        notes.add('Removed $rel (the project had none)');
      }
    }

    for (final rel in wanted) {
      final bytes = _stored(profile!, rel).readAsBytesSync();
      final hash = _hash(bytes);
      final target = project.file(rel);
      final previous = applied.files[rel];
      if (previous == null) {
        // First time a profile replaces it: keep the project's version.
        if (target.existsSync()) {
          final original = File(p.join(_originals.path, rel));
          original.parent.createSync(recursive: true);
          target.copySync(original.path);
        }
      } else {
        _backupIfEdited(target, rel, previous, notes);
      }
      final current = target.existsSync() ? _hash(target.readAsBytesSync()) : null;
      if (current != hash) {
        target.parent.createSync(recursive: true);
        target.writeAsBytesSync(bytes);
        notes.add('Wrote $rel from "$profile"');
      }
      next[rel] = hash;
    }

    _saveApplied(_Applied(next.isEmpty ? null : profile, next));
    return notes;
  }

  /// [target] was applied with [hash]; if it changed since (edited by hand
  /// in the project), keep a copy before replacing it.
  void _backupIfEdited(File target, String rel, String hash, List<String> notes) {
    if (!target.existsSync() || _hash(target.readAsBytesSync()) == hash) return;
    final stamp = DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
    final backup = File(p.join(_backups.path, '$rel.$stamp'));
    backup.parent.createSync(recursive: true);
    target.copySync(backup.path);
    notes.add('$rel was edited in the project; kept a copy in ${project.relative(backup.path)}');
  }

  void _pruneEmpty(Directory dir, Directory stop) {
    var d = dir;
    while (p.isWithin(stop.path, d.path) && d.existsSync() && d.listSync().isEmpty) {
      d.deleteSync();
      d = d.parent;
    }
  }

  _Applied _applied() {
    if (!_appliedFile.existsSync()) return const _Applied(null, {});
    try {
      final j = (jsonDecode(_appliedFile.readAsStringSync()) as Map).cast<String, Object?>();
      return _Applied(j['profile'] as String?, ((j['files'] as Map?) ?? {}).cast<String, String>());
    } on FormatException {
      return const _Applied(null, {});
    }
  }

  void _saveApplied(_Applied a) {
    if (a.files.isEmpty) {
      if (_appliedFile.existsSync()) _appliedFile.deleteSync();
      return;
    }
    _appliedFile.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({'profile': a.profile, 'files': a.files}),
    );
  }

  static bool _isBinary(List<int> bytes) {
    if (bytes.take(8000).contains(0)) return true;
    try {
      utf8.decode(bytes);
      return false;
    } on FormatException {
      return true;
    }
  }

  /// FNV-1a 64 plus length: enough to tell whether a file changed.
  static String _hash(List<int> bytes) {
    var h = 0xcbf29ce484222325;
    for (final b in bytes is Uint8List ? bytes : Uint8List.fromList(bytes)) {
      h ^= b;
      h *= 0x100000001b3;
    }
    return '${bytes.length}-${h.toUnsigned(64).toRadixString(16)}';
  }
}

class _Applied {
  const _Applied(this.profile, this.files);

  final String? profile;

  /// Project path → hash of the content written there.
  final Map<String, String> files;
}
