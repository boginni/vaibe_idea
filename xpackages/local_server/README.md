# local_server (experimental)

A localhost-only HTTP server for dev tools that need to touch the filesystem
or run commands, things a Flutter web/desktop UI can't (or shouldn't) do on
its own. A small core plus pluggable **modules**, one per purpose.

```bash
cd xpackages/local_server
dart pub get
dart run bin/server.dart                          # default project = closest Flutter app above the cwd
dart run bin/server.dart --project /abs/app --web-root ../app_identity_manager/build/web
dart run bin/server.dart --no-exec                # disable shell commands
dart run bin/server.dart --ide "code -g {file}:{line}"   # open-in-IDE command (default: Android Studio)
```

From Dart/Flutter, use [`local_server_client`](../local_server_client):
`LocalServerClient(url)..project = root`, then `client.exec(...)` or
`client.module('dart-code').get('/index')`.

## Core API

| Method | Path | Notes |
| --- | --- | --- |
| GET | `/api/info` | version, default project, `allowExec`, list of modules |
| GET | `/api/file?project=&path=` | raw file inside the project (previews) |
| POST | `/api/exec` | `{project, command, timeoutSeconds}` → `bash -lc` in the project; returns stdout/stderr/exitCode |
| GET | `/api/tree?path=` | one folder's entries (`hidden` marks dotfiles and build/cache folders) |
| GET | `/api/read?path=` | a text file as JSON, or `binary: true` |
| GET | `/api/find?query=` | files whose path contains the query (max 200) |
| POST | `/api/open-in-ide` | `{path, line}` → runs `--ide` (default `android-studio --line {line} {file}`, which opens it in the window that already has the project) |

`project` is optional everywhere and falls back to `--project`.
Errors are `{"error": "..."}` with 400 (bad input) or 500.

## Modules

| Module | Routes | Used by |
| --- | --- | --- |
| `app-identity` | `GET /project`, `POST /validate-id`, `POST /package-id`, `POST /icon` | [app_identity_manager](../app_identity_manager) |
| `dart-code` | `GET /recipe`, `/index`, `/outline?path=`, `/references?name=`, `/architecture`, `/entity?name=`, `/dependencies?name=`, `/resolved/status`, `POST /resolved/warm`, `/operation`, `/scaffold/preview`, `/scaffold/apply`, `/repository/new`, `GET`/`POST /watch` | [dart_code_explorer](../dart_code_explorer) |
| `app-runner` | `GET /status`, `/profiles`, `/profile?name=`, `/keys`, `/devices`, `/sessions`, `/session?id=&since=`, `/profile/file?name=&path=`, `POST /profile/create`, `/profile/save`, `/profile/delete`, `/profile/activate`, `/profile/file/put`, `/profile/file/remove`, `/files/apply`, `/launch`, `/reload`, `/stop`, `/sessions/clear` | [app_runner](../app_runner) |
| `app-setup` | `GET /project`, `/types?q=`, `POST /feature/preview`, `/feature/create`, `/app/preview`, `/app/create` | [app_setup](../app_setup) |
| `assets` | `GET /packages`, `/package?name=`, `POST /generate`, `/setup`, `/create-package`, `/upload`, `/folder`, `/rename`, `/delete` | [asset_manager](../asset_manager) |
| `dart-editor` | `GET /status`, `POST /warm`, `/open`, `/close`, `/save`, `/tokens`, `/diagnostics`, `/completion`, `/completion/resolve`, `/hover`, `/definition`, `/format`, `/stop` | [dart_code_editor](../dart_code_editor) |

`dart-editor` runs one `dart language-server` per project (the SDK running the
server), started on first use; queries send the editor's text, so unsaved
edits are analysed. Files outside the project (SDK, pub cache) open read-only,
and only after a definition led to them. `LSP_DEBUG=1` prints what the
language server sends.

`app-runner` keeps profiles in `<project>/.envs/` (which gets its own
`.gitignore` with `*`: profiles hold credentials): `.envs/<name>/profile.json`
(category, description, run configurations) and `.envs/<name>/files/` (files
at their project paths: `.env`, `firebase_options.dart`, ...). `POST /launch`
writes the profile's files into the project (originals kept in
`.envs/.originals/`, restored when a profile without them is used) and starts
the given run configuration: `flutter run --machine` (hot reload/restart go
through its stdin) or `flutter build`, with `--dart-define-from-file` for the
files the configuration lists. It uses the project's puro env
(`.puro.json`) when there is one, else `FLUTTER_ROOT` or `flutter` on PATH;
`FLUTTER=/path/to/flutter` overrides. Runs and builds stop when the server
does (Ctrl+C / SIGTERM).

`assets` manages `packages/*/assets/` and each package's generated class of
path constants (`abstract final class SmartpadAssets { static const ... }`).
Every change rewrites that class and the package pubspec's `flutter: assets:`
folder list in the same request; renames and moves also rewrite
`Class.oldName` → `Class.newName` in `lib/`, `test/` and `packages/*/{lib,test}`.
It only overwrites a class file that holds nothing but the generated class.

### Adding one

```dart
// lib/modules/my_thing/my_thing_module.dart
class MyThingModule implements ServerModule {
  @override
  String get name => 'my-thing';               // mounted at /api/my-thing/
  @override
  String get description => 'What it does.';

  @override
  void register(Router router, ServerContext context) {
    router.get('/hello', (Request req) {
      final project = context.projectOf(req);  // validated, path-confined Project
      return jsonResponse({'root': project.root});
    });
  }
}
```

Then add `MyThingModule()` to `modules` in `bin/server.dart`. Throw
`BadRequest('...')` for user errors; `project.file(rel)` / `project.resolve(rel)`
refuse paths that escape the project; `runShell(project, cmd)` runs commands.

## Safety

The server can run arbitrary commands, so:
- it binds to `127.0.0.1` only;
- it rejects requests whose `Origin` isn't `localhost`/`127.0.0.1` (so a random
  website can't POST to it) and whose `Host` isn't local (DNS rebinding);
- file access goes through `Project`, confined to the project root;
- `--no-exec` disables `/api/exec`;
- `/api/open-in-ide` only runs the `--ide` command from the command line
  (no shell), with the file path and line filled in.
