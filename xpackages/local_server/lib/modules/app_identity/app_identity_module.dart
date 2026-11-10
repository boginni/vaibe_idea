import 'dart:convert';

import 'package:local_server/local_server.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'icons.dart';
import 'package_id.dart';

/// App icon + package ID management for Android, iOS and Linux.
/// Used by xpackages/app_identity_manager.
class AppIdentityModule implements ServerModule {
  @override
  String get name => 'app-identity';

  @override
  String get description => 'App icon and package ID for Android, iOS and Linux.';

  @override
  void register(Router router, ServerContext context) {
    router.get('/project', (Request req) {
      final project = context.projectOf(req);
      return jsonResponse({
        'root': project.root,
        'ids': readIds(project),
        'icons': listIcons(project),
        'platformDirs': {for (final pl in platforms) pl: project.exists(pl)},
      });
    });

    router.post('/validate-id', (Request req) async {
      final body = await readJsonBody(req);
      final id = body['id'] as String? ?? '';
      return jsonResponse({
        for (final pl in (body['platforms'] as List? ?? platforms).cast<String>())
          pl: validateId(pl, id),
      });
    });

    router.post('/package-id', (Request req) async {
      final body = await readJsonBody(req);
      final project = context.projectOf(req, body);
      final ids = (body['ids'] as Map?)?.cast<String, String>() ?? const {};
      if (ids.isEmpty) throw BadRequest('Send {"ids": {"android": "...", ...}}.');
      // Validate everything before touching anything.
      for (final MapEntry(:key, :value) in ids.entries) {
        final error = validateId(key, value);
        if (error != null) throw BadRequest('$key: $error');
      }
      final reports = {
        for (final MapEntry(:key, :value) in ids.entries)
          key: writeId(project, key, value).toJson(),
      };
      return jsonResponse({'reports': reports, 'ids': readIds(project)});
    });

    router.post('/icon', (Request req) async {
      final body = await readJsonBody(req);
      final project = context.projectOf(req, body);
      final data = body['image'] as String?;
      if (data == null) throw BadRequest('Missing "image" (base64).');
      final options = IconOptions.fromJson(body);
      if (options.platforms.isEmpty) throw BadRequest('Select at least one platform.');
      final report = applyIcon(project, base64Decode(data), options);
      return jsonResponse({'report': report.toJson(), 'icons': listIcons(project)});
    });
  }
}
