import 'dart:io';

import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;

/// Every `bool/int/String.fromEnvironment('KEY')` in the app and its local
/// packages: what a profile can set.
List<Map<String, Object?>> scanEnvKeys(Project project) {
  final pattern = RegExp(
    r'''\b(bool|int|String)\.(?:fromEnvironment|hasEnvironment)\(\s*['"]([A-Za-z_][A-Za-z0-9_]*)['"]\s*,?\s*(?:defaultValue:\s*([^)]*?)\s*,?\s*)?\)''',
  );
  final found = <String, Map<String, Object?>>{};
  void scan(Directory dir) {
    if (!dir.existsSync()) return;
    for (final f in dir.listSync(recursive: true, followLinks: false)) {
      if (f is! File || !f.path.endsWith('.dart') || f.path.endsWith('.g.dart')) continue;
      final text = f.readAsStringSync();
      if (!text.contains('Environment(')) continue;
      // Ignore commented-out lines (keeps offsets, so line numbers stay right).
      final code = text.replaceAllMapped(RegExp(r'^[ \t]*//[^\n]*', multiLine: true), (m) => ' ' * m[0]!.length);
      for (final m in pattern.allMatches(code)) {
        final key = m[2]!;
        found.putIfAbsent(key, () {
          var def = m[3]?.trim();
          if (def != null && def.length >= 2 && (def.startsWith("'") || def.startsWith('"'))) {
            def = def.substring(1, def.length - 1);
          }
          return {
            'key': key,
            'type': m[1],
            'default':
                def ??
                (m[1] == 'bool'
                    ? 'false'
                    : m[1] == 'int'
                    ? '0'
                    : ''),
            'file': project.relative(f.path),
            'line': '\n'.allMatches(code.substring(0, m.start)).length + 1,
          };
        });
      }
    }
  }

  scan(project.dir('lib'));
  if (project.exists('packages')) {
    for (final pkg in project.dir('packages').listSync().whereType<Directory>()) {
      scan(Directory(p.join(pkg.path, 'lib')));
    }
  }
  return found.values.toList()..sort((a, b) => '${a['key']}'.compareTo('${b['key']}'));
}
