import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'project.dart';

/// What a module gets from the server.
class ServerContext {
  ServerContext({this.defaultProject, this.allowExec = true, this.ideCommand = defaultIdeCommand});

  /// Opens the file in the Android Studio window that already has the project.
  static const defaultIdeCommand = 'android-studio --line {line} {file}';

  /// Project used when a request doesn't name one.
  final String? defaultProject;
  final bool allowExec;

  /// Command for `/api/open-in-ide`; `{file}` and `{line}` are substituted.
  /// Run without a shell, so it can't be abused for other commands.
  final String ideCommand;

  /// Resolves the project from the JSON body, then `?project=`, then the default.
  Project projectOf(Request req, [Map<String, Object?>? body]) => Project.open(
      (body?['project'] as String?) ??
          req.url.queryParameters['project'] ??
          defaultProject);
}

/// A feature mounted under `/api/<name>/`. Add a new purpose to the server by
/// implementing this and listing it in `bin/server.dart`.
abstract class ServerModule {
  /// URL segment, e.g. `app-identity` → `/api/app-identity/...`.
  String get name;
  String get description;

  /// Register routes relative to the module root, e.g. `router.get('/project', ...)`.
  void register(Router router, ServerContext context);
}
