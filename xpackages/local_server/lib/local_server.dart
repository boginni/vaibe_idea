/// Local-only HTTP server for experimental dev tools: safe-ish defaults
/// (loopback, Origin/Host checks), project-scoped file access, shell exec,
/// and pluggable [ServerModule]s.
library;

export 'src/core/http.dart' show jsonResponse, readJsonBody;
export 'src/core/module.dart';
export 'src/core/project.dart';
export 'src/core/server.dart';
export 'src/core/shell.dart';
