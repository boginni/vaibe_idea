import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  ApiException(this.message, {this.status});
  final String message;
  final int? status;
  @override
  String toString() => message;
}

/// Talks to local_server. Core routes are methods; module routes go through
/// [module], e.g. `client.module('dart-code').get('/index')`.
class LocalServerClient {
  LocalServerClient(String baseUrl) : baseUrl = baseUrl.replaceAll(RegExp(r'/+$'), '');

  final String baseUrl;
  final http.Client _http = http.Client();

  /// Project sent with every request when the caller doesn't pass one.
  String? project;

  Uri uri(String path, [Map<String, String>? query]) => Uri.parse('$baseUrl$path').replace(
        queryParameters: {
          'project': ?project,
          ...?query,
        },
      );

  Future<Map<String, Object?>> get(String path, [Map<String, String>? query]) =>
      _send(() => _http.get(uri(path, query)));

  Future<Map<String, Object?>> post(String path, Map<String, Object?> body) => _send(() => _http.post(
        uri(path),
        headers: {'content-type': 'application/json'},
        body: jsonEncode({'project': ?project, ...body}),
      ));

  Future<Map<String, Object?>> _send(Future<http.Response> Function() request) async {
    final http.Response res;
    try {
      res = await request();
    } on http.ClientException catch (e) {
      throw ApiException('Cannot reach server at $baseUrl (${e.message}). Is it running?');
    }
    Object? body;
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      throw ApiException('HTTP ${res.statusCode}: ${res.body}', status: res.statusCode);
    }
    if (res.statusCode >= 400) {
      final error = body is Map ? body['error'] : null;
      throw ApiException('${error ?? 'HTTP ${res.statusCode}'}', status: res.statusCode);
    }
    return (body as Map).cast<String, Object?>();
  }

  // --- core routes ---------------------------------------------------------

  Future<ServerInfo> info() async => ServerInfo(await get('/api/info'));

  /// URL of a raw project file (`/api/file`), e.g. for `Image.network`.
  Uri fileUrl(String path, {int revision = 0}) =>
      uri('/api/file', {'path': path, 'r': '$revision'});

  Future<ShellResult> exec(String command, {int timeoutSeconds = 120}) async =>
      ShellResult.fromJson(await post('/api/exec', {'command': command, 'timeoutSeconds': timeoutSeconds}));

  /// Opens [path] (project-relative) in the IDE the server was started with.
  Future<Map<String, Object?>> openInIde(String path, {int? line}) =>
      post('/api/open-in-ide', {'path': path, 'line': ?line});

  ModuleClient module(String name) => ModuleClient(this, name);
}

/// Routes of one local_server module, relative to `/api/<name>`.
class ModuleClient {
  ModuleClient(this.client, this.name);

  final LocalServerClient client;
  final String name;

  Future<Map<String, Object?>> get(String path, [Map<String, String>? query]) =>
      client.get('/api/$name$path', query);

  Future<Map<String, Object?>> post(String path, Map<String, Object?> body) =>
      client.post('/api/$name$path', body);
}

class ServerInfo {
  ServerInfo(this.json);

  final Map<String, Object?> json;

  String? get defaultProject => json['defaultProject'] as String?;
  bool get allowExec => json['allowExec'] == true;
  List<String> get modules =>
      [for (final m in json['modules'] as List? ?? const []) (m as Map)['name'] as String];

  void requireModule(String name) {
    if (!modules.contains(name)) {
      throw ApiException('This local_server has no "$name" module (has: ${modules.join(', ')}).');
    }
  }
}

class ShellResult {
  ShellResult(this.command, this.exitCode, this.stdout, this.stderr, this.duration, this.timedOut);

  factory ShellResult.fromJson(Map<String, Object?> j) => ShellResult(
        j['command'] as String,
        j['exitCode'] as int,
        j['stdout'] as String,
        j['stderr'] as String,
        Duration(milliseconds: j['durationMs'] as int),
        j['timedOut'] as bool? ?? false,
      );

  final String command;
  final int exitCode;
  final String stdout;
  final String stderr;
  final Duration duration;
  final bool timedOut;
}
