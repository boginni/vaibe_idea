# xpackages

Experimental packages. Things worth trying that wouldn't go into the main app
or `packages/` as-is. Nothing here is part of the `smartpad` pub workspace or
the release build; each package resolves its own dependencies.

| Package | What |
| --- | --- |
| [local_server](local_server) | Localhost-only Dart server (file edits, shell exec) with pluggable modules, reusable by any tool here. |
| [local_server_client](local_server_client) | Dart/Flutter client for `local_server` (core routes + `module('name')`). |
| [app_identity_manager](app_identity_manager) | Flutter desktop/web app to change app icons and package IDs for Android, iOS and Linux (uses `local_server`'s `app-identity` module). |
| [dart_code_explorer](dart_code_explorer) | Flutter desktop/web app to explore Dart code and scaffold repository → datasource → impl → DI (uses the `dart-code` module). |
| [dart_code_editor](dart_code_editor) | Experimental Flutter code editor: colors, completion, hover, go to definition and errors from the Dart analysis server (uses the `dart-editor` module). |
| [app_runner](app_runner) | Flutter desktop/web app to run, hot reload and build the app with env profiles (debug, feature tests, release…) kept by the server (uses the `app-runner` module). |
| [asset_manager](asset_manager) | Flutter desktop/web app to add, rename, move and delete the assets of local packages; keeps their generated path classes, pubspec asset lists and code references in sync (uses the `assets` module). |
| [server_manager](server_manager) | Flutter desktop app to start/stop `local_server` for a chosen project folder, port and served tool, with its log. |
| [app_setup](app_setup) | Flutter desktop/web app to generate presenter features (route, controller, store with states/values, pages, responsive layouts, route registration) and set up the architecture in a new app (uses the `app-setup` module). |
