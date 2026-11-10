import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';

import 'project.dart';

/// JSON response helper used by core routes and modules.
Response jsonResponse(Object? data, {int status = 200}) => Response(status,
    body: jsonEncode(data), headers: {'content-type': 'application/json'});

/// Decodes a JSON object body (empty body → empty map).
Future<Map<String, Object?>> readJsonBody(Request req) async {
  final text = await req.readAsString();
  if (text.isEmpty) return {};
  final decoded = jsonDecode(text);
  if (decoded is! Map<String, Object?>) throw BadRequest('Body must be a JSON object.');
  return decoded;
}

/// Turns exceptions into JSON errors: [BadRequest] → 400, everything else 500.
Middleware handleErrors() => (inner) => (req) async {
      try {
        return await inner(req);
      } on BadRequest catch (e) {
        return jsonResponse({'error': e.message}, status: 400);
      } on FormatException catch (e) {
        return jsonResponse({'error': 'Bad input: ${e.message}'}, status: 400);
      } on FileSystemException catch (e) {
        return jsonResponse({'error': '${e.message}: ${e.path} ${e.osError ?? ''}'}, status: 500);
      } catch (e, st) {
        stderr.writeln('ERROR $e\n$st');
        return jsonResponse({'error': '$e'}, status: 500);
      }
    };

final _localOrigin = RegExp(r'^https?://(localhost|127\.0\.0\.1|\[::1\])(:\d+)?$');
final _localHost = RegExp(r'^(localhost|127\.0\.0\.1|\[::1\])(:\d+)?$');

/// This server edits files and runs shell commands, so it only talks to
/// pages served from localhost. Checking Origin stops random websites from
/// POSTing to it, and checking Host stops DNS-rebinding tricks.
Middleware localOnly() => (inner) => (req) async {
      final origin = req.headers['origin'];
      final host = req.headers['host'] ?? '';
      if (!_localHost.hasMatch(host)) {
        return Response.forbidden('Host not allowed: $host');
      }
      if (origin != null && !_localOrigin.hasMatch(origin)) {
        return Response.forbidden('Origin not allowed: $origin');
      }
      final cors = {
        if (origin != null) ...{
          'access-control-allow-origin': origin,
          'access-control-allow-methods': 'GET, POST, PUT, DELETE, OPTIONS',
          'access-control-allow-headers': 'content-type',
          'vary': 'origin',
        },
      };
      if (req.method == 'OPTIONS') return Response.ok('', headers: cors);
      final res = await inner(req);
      return res.change(headers: cors);
    };
