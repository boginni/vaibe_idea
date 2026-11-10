import 'dart:convert';

import 'runner_api.dart';

// The editor's draft is the env file's text; the table edits it through these
// (same rules as the server's env_profiles.dart).

final _varLine = RegExp(r'^\s*(#\s*)?(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=(.*)$');
final validKey = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

EnvVar? _parseLine(String line) {
  final m = _varLine.firstMatch(line);
  if (m == null) return null;
  return EnvVar(m[2]!, m[3]!.trim(), enabled: m[1] == null);
}

String lineOf(EnvVar v) => '${v.enabled ? '' : '# '}${v.key}=${v.value}';

/// One variable per key: an enabled line wins over commented-out ones.
List<EnvVar> parseEnv(String text) {
  final byKey = <String, EnvVar>{};
  for (final line in const LineSplitter().convert(text)) {
    final v = _parseLine(line);
    if (v == null) continue;
    final existing = byKey[v.key];
    if (existing == null || (!existing.enabled && v.enabled)) byKey[v.key] = v;
  }
  return byKey.values.toList();
}

/// A table row: [originalKey] is the key it had in the text, so renaming
/// keeps the line where it was.
class EnvRow {
  EnvRow.inText(this.v) : originalKey = v.key;
  EnvRow.added(this.v) : originalKey = null;

  EnvVar v;
  String? originalKey;
}

/// Rewrites [text] with [rows], keeping comments, blank lines and order.
/// A row whose key is invalid or a duplicate (mid-edit) keeps its old line.
String applyRows(String text, List<EnvRow> rows) {
  final valid = <String, EnvRow>{};
  for (final r in rows) {
    if (validKey.hasMatch(r.v.key)) valid.putIfAbsent(r.v.key, () => r);
  }
  final byOriginal = <String, EnvRow>{
    for (final r in rows)
      if (r.originalKey != null) r.originalKey!: r,
  };
  final written = <EnvRow>{};
  final out = <String>[];
  for (final line in const LineSplitter().convert(text)) {
    final v = _parseLine(line);
    if (v == null) {
      out.add(line);
    } else if (byOriginal[v.key] case final row? when written.add(row)) {
      out.add(valid[row.v.key] == row ? lineOf(row.v) : line);
    }
  }
  final added = valid.values.where((r) => !written.contains(r)).toList();
  if (added.isNotEmpty && out.isNotEmpty && out.last.trim().isNotEmpty) out.add('');
  out.addAll(added.map((r) => lineOf(r.v)));
  for (final r in valid.values) {
    r.originalKey = r.v.key;
  }
  return out.isEmpty ? '' : '${out.join('\n')}\n';
}
