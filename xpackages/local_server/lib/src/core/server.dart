import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'files.dart';
import 'http.dart';
import 'module.dart';
import 'project.dart';
import 'shell.dart';

/// Builds the API handler: core routes plus every module under `/api/<name>/`.
///
/// Core routes:
/// - `GET  /api/info`  server + module list
/// - `GET  /api/file?project=&path=`  raw project file
/// - `POST /api/exec  {project, command, timeoutSeconds}`  `bash -lc` in the project
/// - file browsing and open-in-IDE, see [registerFileRoutes]
Handler buildApiHandler(ServerContext context, List<ServerModule> modules) {
  final router = Router();

  router.get('/api/info', (Request req) => jsonResponse({
        'version': 2,
        'defaultProject': context.defaultProject,
        'allowExec': context.allowExec,
        'ideCommand': context.ideCommand,
        'modules': [
          for (final m in modules) {'name': m.name, 'description': m.description},
        ],
        'pid': pid,
        'host': Platform.localHostname,
      }));

  router.get('/api/file', (Request req) {
    final project = context.projectOf(req);
    final rel = req.url.queryParameters['path'] ?? '';
    final file = project.file(rel);
    if (!file.existsSync()) throw BadRequest('File not found: $rel');
    return Response.ok(file.readAsBytesSync(), headers: {
      'content-type': mimeFor(rel),
      'cache-control': 'no-store',
    });
  });

  router.post('/api/exec', (Request req) async {
    if (!context.allowExec) {
      return jsonResponse({'error': 'Shell execution disabled (--no-exec).'}, status: 403);
    }
    final body = await readJsonBody(req);
    final project = context.projectOf(req, body);
    final timeout = (body['timeoutSeconds'] as num?)?.toInt() ?? 120;
    return jsonResponse(await runShell(project, body['command'] as String? ?? '',
        timeout: Duration(seconds: timeout)));
  });

  registerFileRoutes(router, context);

  for (final module in modules) {
    final sub = Router();
    module.register(sub, context);
    router.mount('/api/${module.name}/', sub.call);
  }

  router.all('/api/<ignored|.*>', (Request req) => jsonResponse({'error': 'Not found'}, status: 404));

  return const Pipeline()
      .addMiddleware(localOnly())
      .addMiddleware(handleErrors())
      .addHandler(router.call);
}
