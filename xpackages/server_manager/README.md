# server_manager (experimental)

Desktop app to start and stop [`local_server`](../local_server) without a
terminal: pick the project folder, the port and which tool's web build to
serve, then **Start**.

```bash
cd xpackages/server_manager && flutter run -d linux
# or build once: flutter build linux → build/linux/x64/release/bundle/server_manager
```

- **Project**: any folder with a `pubspec.yaml` (native folder dialog), plus
  the last 8 used.
- **Port** and **Allow shell commands** (`--no-exec` when off).
- **Tool served at /**: every tool in `xpackages/` with a `web/` folder;
  the ones without a `build/web` say how to build them. **Open** goes to
  `http://localhost:<port>/?server=http://localhost:<port>` so the tool talks
  to this server even on a port other than 8787.
- Settings changed while running show **Restart**.
- The log shows the server's output.

It runs `dart run bin/server.dart --port … --project … [--web-root …]` in
`xpackages/local_server`, found by walking up from where the app runs. Dart
comes from `DART`, else the puro env of the nearest `.puro.json`, else
`FLUTTER_ROOT`, else `dart` on PATH.

**Stop** sends SIGTERM, so the server also stops the apps app-runner started,
and kills the process after 8 s if it is still running. Closing the window
stops the server too. A server already answering on the port, but not
started here, is reported and left alone.

Settings are kept in `~/.config/xpackages_server_manager/settings.json`.

Desktop only (a web page can't start processes). Only tried on Linux.
