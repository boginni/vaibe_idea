import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:local_server/local_server.dart';

const platforms = ['android', 'ios', 'linux'];

/// Result of a write operation: which files changed and anything the user
/// should double check by hand.
class ChangeReport {
  final List<String> changed = [];
  final List<String> warnings = [];

  Map<String, Object?> toJson() => {'changed': changed, 'warnings': warnings};
}

// ---------------------------------------------------------------------------
// Validation
// ---------------------------------------------------------------------------

final _androidSegment = RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*$');
final _iosId = RegExp(r'^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$');
final _linuxSegment = RegExp(r'^[A-Za-z_-][A-Za-z0-9_-]*$');

const _javaKeywords = {
  'abstract', 'assert', 'boolean', 'break', 'byte', 'case', 'catch', 'char',
  'class', 'const', 'continue', 'default', 'do', 'double', 'else', 'enum',
  'extends', 'final', 'finally', 'float', 'for', 'goto', 'if', 'implements',
  'import', 'instanceof', 'int', 'interface', 'long', 'native', 'new',
  'package', 'private', 'protected', 'public', 'return', 'short', 'static',
  'strictfp', 'super', 'switch', 'synchronized', 'this', 'throw', 'throws',
  'transient', 'try', 'void', 'volatile', 'while', 'true', 'false', 'null',
  // Kotlin hard keywords that also break package names.
  'as', 'fun', 'in', 'is', 'object', 'typealias', 'val', 'var', 'when',
};

/// Returns an error message, or null when [id] is valid for [platform].
String? validateId(String platform, String id) {
  final parts = id.split('.');
  switch (platform) {
    case 'android':
      if (parts.length < 2) return 'Android needs at least two segments (a.b).';
      for (final s in parts) {
        if (!_androidSegment.hasMatch(s)) {
          return 'Invalid Android segment "$s": letters, digits and _ only, must start with a letter.';
        }
        if (_javaKeywords.contains(s)) return '"$s" is a reserved Java/Kotlin keyword.';
      }
      return null;
    case 'ios':
      if (!_iosId.hasMatch(id)) {
        return 'Invalid bundle identifier: letters, digits, "-" and ".", at least two segments.';
      }
      return null;
    case 'linux':
      if (parts.length < 2) return 'Linux application id needs at least two segments.';
      if (id.length > 255) return 'Linux application id must be at most 255 chars.';
      for (final s in parts) {
        if (!_linuxSegment.hasMatch(s)) {
          return 'Invalid Linux segment "$s": letters, digits, _ and -, must not start with a digit.';
        }
      }
      return null;
  }
  return 'Unknown platform "$platform".';
}

// ---------------------------------------------------------------------------
// Read
// ---------------------------------------------------------------------------

String? _androidGradle(Project project) => project.firstExisting([
      'android/app/build.gradle.kts',
      'android/app/build.gradle',
    ]);

final _applicationIdRe = RegExp(r'''(applicationId\s*=?\s*)["']([^"']+)["']''');
final _namespaceRe = RegExp(r'''(namespace\s*=?\s*)["']([^"']+)["']''');
final _bundleIdRe = RegExp(r'(PRODUCT_BUNDLE_IDENTIFIER\s*=\s*)"?([^";\s]+)"?;');
final _linuxIdRe = RegExp(r'(set\(APPLICATION_ID\s+)"([^"]*)"\)');

const _pbxproj = 'ios/Runner.xcodeproj/project.pbxproj';
const _linuxCmake = 'linux/CMakeLists.txt';

Map<String, Object?> readIds(Project project) {
  final result = <String, Object?>{};

  final gradle = _androidGradle(project);
  if (gradle != null) {
    final text = project.file(gradle).readAsStringSync();
    result['android'] = {
      'id': _applicationIdRe.firstMatch(text)?.group(2),
      'namespace': _namespaceRe.firstMatch(text)?.group(2),
      'file': gradle,
    };
  }

  if (project.exists(_pbxproj)) {
    final text = project.file(_pbxproj).readAsStringSync();
    final ids = _bundleIdRe.allMatches(text).map((m) => m.group(2)!).toSet();
    result['ios'] = {
      'id': _mainBundleId(ids),
      'all': ids.toList()..sort(),
      'file': _pbxproj,
    };
  }

  if (project.exists(_linuxCmake)) {
    final text = project.file(_linuxCmake).readAsStringSync();
    result['linux'] = {
      'id': _linuxIdRe.firstMatch(text)?.group(2),
      'file': _linuxCmake,
    };
  }
  return result;
}

/// The Runner target's id is the one every other id (RunnerTests, extensions)
/// is prefixed with, i.e. the shortest.
String? _mainBundleId(Set<String> ids) {
  if (ids.isEmpty) return null;
  final sorted = ids.toList()..sort((a, b) => a.length.compareTo(b.length));
  return sorted.first;
}

// ---------------------------------------------------------------------------
// Write
// ---------------------------------------------------------------------------

ChangeReport writeId(Project project, String platform, String newId) {
  final error = validateId(platform, newId);
  if (error != null) throw BadRequest(error);
  final report = ChangeReport();
  switch (platform) {
    case 'android':
      _writeAndroid(project, newId, report);
    case 'ios':
      _writeIos(project, newId, report);
    case 'linux':
      _writeLinux(project, newId, report);
  }
  return report;
}

void _writeAndroid(Project project, String newId, ChangeReport report) {
  final gradle = _androidGradle(project);
  if (gradle == null) throw BadRequest('No android/app/build.gradle(.kts) found.');
  final file = project.file(gradle);
  final text = file.readAsStringSync();
  final oldId = _applicationIdRe.firstMatch(text)?.group(2);
  final oldNamespace = _namespaceRe.firstMatch(text)?.group(2) ?? oldId;
  if (oldId == null) throw BadRequest('applicationId not found in $gradle.');

  final updated = text
      .replaceAllMapped(_applicationIdRe, (m) => '${m.group(1)}"$newId"')
      .replaceAllMapped(_namespaceRe, (m) => '${m.group(1)}"$newId"');
  if (updated != text) {
    file.writeAsStringSync(updated);
    report.changed.add(gradle);
  }

  // Move MainActivity & friends to the new package directory.
  if (oldNamespace != null && oldNamespace != newId) {
    for (final lang in ['kotlin', 'java']) {
      final srcRoot = 'android/app/src/main/$lang';
      final oldDir = p.joinAll([srcRoot, ...oldNamespace.split('.')]);
      if (!project.exists(oldDir)) continue;
      final newDir = p.joinAll([srcRoot, ...newId.split('.')]);
      if (project.exists(newDir)) {
        report.warnings.add('$newDir already exists; sources in $oldDir were not moved.');
        continue;
      }
      // Only move the files directly in the package dir; nested sub-packages
      // move along with it because we rename the whole directory.
      project.dir(newDir).parent.createSync(recursive: true);
      project.dir(oldDir).renameSync(project.resolve(newDir));
      report.changed.add('$oldDir -> $newDir');
      _rewritePackageDecl(project, newDir, oldNamespace, newId, report);
      _pruneEmptyDirs(project, p.dirname(oldDir), stopAt: srcRoot);
    }
  }

  final googleServices = 'android/app/google-services.json';
  if (project.exists(googleServices)) {
    final json = project.file(googleServices).readAsStringSync();
    if (!json.contains('"package_name": "$newId"')) {
      report.warnings.add(
          '$googleServices has no client for "$newId". Register the new package in Firebase and download a new file, or the build will fail.');
    }
  }
  final manifest = 'android/app/src/main/AndroidManifest.xml';
  if (project.exists(manifest) &&
      project.file(manifest).readAsStringSync().contains('package="')) {
    report.warnings.add('$manifest declares a package="" attribute; AGP 8 ignores it, consider removing it.');
  }
  _warnLeftovers(project, 'android', oldId, report);
}

void _rewritePackageDecl(
    Project project, String dir, String oldPkg, String newPkg, ChangeReport report) {
  final files = project
      .dir(dir)
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.kt') || f.path.endsWith('.java'));
  for (final f in files) {
    final text = f.readAsStringSync();
    final updated = text.replaceAllMapped(
      RegExp('^(package\\s+)${RegExp.escape(oldPkg)}(\\b[\\w.]*)', multiLine: true),
      (m) => '${m.group(1)}$newPkg${m.group(2)}',
    );
    if (updated != text) {
      f.writeAsStringSync(updated);
      report.changed.add(project.relative(f.path));
    }
  }
}

void _pruneEmptyDirs(Project project, String rel, {required String stopAt}) {
  var current = rel;
  while (p.isWithin(stopAt, current)) {
    final d = project.dir(current);
    if (!d.existsSync() || d.listSync().isNotEmpty) return;
    d.deleteSync();
    current = p.dirname(current);
  }
}

void _writeIos(Project project, String newId, ChangeReport report) {
  if (!project.exists(_pbxproj)) throw BadRequest('No $_pbxproj found.');
  final file = project.file(_pbxproj);
  final text = file.readAsStringSync();
  final ids = _bundleIdRe.allMatches(text).map((m) => m.group(2)!).toSet();
  final oldId = _mainBundleId(ids);
  if (oldId == null) throw BadRequest('PRODUCT_BUNDLE_IDENTIFIER not found.');

  // Keep suffixes like ".RunnerTests" or ".NotificationService".
  final updated = text.replaceAllMapped(_bundleIdRe, (m) {
    final value = m.group(2)!;
    if (value == oldId || value.startsWith('$oldId.')) {
      return '${m.group(1)}$newId${value.substring(oldId.length)};';
    }
    return m.group(0)!;
  });
  if (updated != text) {
    file.writeAsStringSync(updated);
    report.changed.add(_pbxproj);
  }
  for (final plist in ['ios/Runner/GoogleService-Info.plist']) {
    if (project.exists(plist) &&
        !project.file(plist).readAsStringSync().contains('<string>$newId</string>')) {
      report.warnings.add('$plist still points to another BUNDLE_ID; download a new one from Firebase.');
    }
  }
  report.warnings.add('Remember to update provisioning profiles / App Store Connect for "$newId".');
  _warnLeftovers(project, 'ios', oldId, report);
}

void _writeLinux(Project project, String newId, ChangeReport report) {
  if (!project.exists(_linuxCmake)) throw BadRequest('No $_linuxCmake found.');
  final file = project.file(_linuxCmake);
  final text = file.readAsStringSync();
  if (!_linuxIdRe.hasMatch(text)) throw BadRequest('set(APPLICATION_ID ...) not found.');
  final updated = text.replaceFirstMapped(_linuxIdRe, (m) => '${m.group(1)}"$newId")');
  if (updated != text) {
    file.writeAsStringSync(updated);
    report.changed.add(_linuxCmake);
  }
}

/// Greps the platform folder for the old id so the user knows about any
/// reference we did not touch (deep links, entitlements, fastlane, ...).
void _warnLeftovers(Project project, String folder, String oldId, ChangeReport report) {
  final dir = project.dir(folder);
  if (!dir.existsSync()) return;
  const skip = {'build', '.gradle', 'Pods', '.symlinks', 'ephemeral', '.cxx'};
  const exts = {
    '.kt', '.java', '.kts', '.gradle', '.xml', '.json', '.plist', '.pbxproj',
    '.entitlements', '.swift', '.m', '.h', '.properties', '.xcconfig', '.txt',
  };
  final hits = <String>[];
  void walk(Directory d) {
    for (final e in d.listSync(followLinks: false)) {
      final name = p.basename(e.path);
      if (e is Directory) {
        if (!skip.contains(name)) walk(e);
      } else if (e is File && exts.contains(p.extension(name))) {
        try {
          final text = e.readAsStringSync();
          if (RegExp('${RegExp.escape(oldId)}(?![\\w])').hasMatch(text)) {
            hits.add(project.relative(e.path));
          }
        } catch (_) {/* binary or unreadable */}
      }
    }
  }

  walk(dir);
  if (hits.isNotEmpty) {
    report.warnings.add('Old id "$oldId" still referenced in: ${hits.join(', ')}');
  }
}
