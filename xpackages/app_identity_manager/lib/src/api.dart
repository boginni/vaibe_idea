import 'dart:convert';
import 'dart:typed_data';

import 'package:local_server_client/local_server_client.dart';

export 'package:local_server_client/local_server_client.dart' show ApiException, ShellResult;

/// local_server core routes + the `app-identity` module.
class ApiClient {
  ApiClient(String baseUrl) : _client = LocalServerClient(baseUrl);

  final LocalServerClient _client;
  late final _module = _client.module('app-identity');

  String get baseUrl => _client.baseUrl;

  Future<Map<String, Object?>> info() async => (await _client.info()).json;

  Future<Map<String, Object?>> project(String root) => _module.get('/project', {'project': root});

  Uri fileUrl(String root, String path, int revision) =>
      _client.uri('/api/file', {'project': root, 'path': path, 'r': '$revision'});

  Future<Map<String, Object?>> validateId(String id) => _module.post('/validate-id', {'id': id});

  Future<Map<String, Object?>> setIds(String root, Map<String, String> ids) =>
      _module.post('/package-id', {'project': root, 'ids': ids});

  Future<Map<String, Object?>> setIcon(
    String root, {
    required Uint8List image,
    required List<String> platforms,
    required String background,
    required bool androidAdaptive,
    required double androidForegroundScale,
  }) =>
      _module.post('/icon', {
        'project': root,
        'image': base64Encode(image),
        'platforms': platforms,
        'background': background,
        'androidAdaptive': androidAdaptive,
        'androidForegroundScale': androidForegroundScale,
      });

  Future<ShellResult> exec(String root, String command) =>
      _client.post('/api/exec', {'project': root, 'command': command}).then(ShellResult.fromJson);
}

class ChangeReport {
  ChangeReport(this.changed, this.warnings);

  factory ChangeReport.fromJson(Object? j) {
    final m = (j as Map).cast<String, Object?>();
    return ChangeReport(
      (m['changed'] as List).cast<String>(),
      (m['warnings'] as List).cast<String>(),
    );
  }

  final List<String> changed;
  final List<String> warnings;
}
