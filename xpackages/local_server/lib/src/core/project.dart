import 'dart:io';

import 'package:path/path.dart' as p;

/// Thrown for anything the client did wrong (bad path, bad id, ...).
/// Turned into a 400 by the router.
class BadRequest implements Exception {
  BadRequest(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A Flutter project on disk. All paths handed out are relative to [root].
class Project {
  Project._(this.root);

  final String root;

  static Project open(String? path) {
    if (path == null || path.trim().isEmpty) {
      throw BadRequest('Missing "project" (absolute path to a Flutter project).');
    }
    final root = p.normalize(p.absolute(path.trim()));
    if (!Directory(root).existsSync()) {
      throw BadRequest('Directory not found: $root');
    }
    if (!File(p.join(root, 'pubspec.yaml')).existsSync()) {
      throw BadRequest('Not a Flutter/Dart project (no pubspec.yaml): $root');
    }
    return Project._(root);
  }

  /// Walks up from [start] looking for a Flutter app (pubspec + android/ios).
  static String? discover(String start) {
    var dir = p.normalize(p.absolute(start));
    while (true) {
      final hasPubspec = File(p.join(dir, 'pubspec.yaml')).existsSync();
      final hasPlatform = Directory(p.join(dir, 'android')).existsSync() ||
          Directory(p.join(dir, 'ios')).existsSync();
      if (hasPubspec && hasPlatform) return dir;
      final parent = p.dirname(dir);
      if (parent == dir) return null;
      dir = parent;
    }
  }

  /// Resolves [rel] inside the project, refusing anything that escapes it.
  String resolve(String rel) {
    final full = p.normalize(p.join(root, rel));
    if (!p.isWithin(root, full) && full != root) {
      throw BadRequest('Path escapes project: $rel');
    }
    return full;
  }

  String relative(String full) => p.relative(full, from: root);

  File file(String rel) => File(resolve(rel));
  Directory dir(String rel) => Directory(resolve(rel));

  bool exists(String rel) =>
      FileSystemEntity.typeSync(resolve(rel)) != FileSystemEntityType.notFound;

  /// First existing path among [candidates], or null.
  String? firstExisting(List<String> candidates) {
    for (final c in candidates) {
      if (exists(c)) return c;
    }
    return null;
  }
}

/// Reads width/height from a PNG header without decoding the whole image.
({int width, int height})? pngSize(File file) {
  try {
    final raf = file.openSync();
    try {
      final b = raf.readSync(24);
      if (b.length < 24 || b[1] != 0x50 || b[2] != 0x4E || b[3] != 0x47) {
        return null;
      }
      int u32(int o) => (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
      return (width: u32(16), height: u32(20));
    } finally {
      raf.closeSync();
    }
  } catch (_) {
    return null;
  }
}

String mimeFor(String path) => switch (p.extension(path).toLowerCase()) {
      '.png' => 'image/png',
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.webp' => 'image/webp',
      '.svg' => 'image/svg+xml',
      '.json' => 'application/json',
      '.txt' || '.md' || '.yaml' || '.yml' || '.xml' || '.kts' || '.gradle' => 'text/plain; charset=utf-8',
      _ => 'application/octet-stream',
    };
