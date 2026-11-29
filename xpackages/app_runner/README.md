# app_runner (experimental)

Run, hot reload and build the app with **profiles**: one per situation
(local debug, a feature you're testing, QA, release…). Each profile has
**one configuration** (run or build, mode, device/platform, entry point,
flavor, extra args) and the **files it includes** (`.env`,
`firebase_options.dart`, `google-services.json`, `GoogleService-Info.plist`,
`key.properties`, anything), which it writes into the project before each
run or build. The work is done by [`local_server`](../local_server)'s
`app-runner` module.

```bash
cd xpackages/app_runner && flutter build web
cd ../local_server
dart run bin/server.dart --web-root ../app_runner/build/web   # http://localhost:8787
# or: cd ../app_runner && flutter run -d linux
```

`?server=http://localhost:8799` points the web build at a server on another
port; `?project=/path/to/app` picks another project.

## Profiles

```
.envs/                      git-ignored (`*`): profiles hold credentials
  qa/
    profile.json            category, description, configuration
    files/                  the files, at their project paths
      .env
      lib/firebase_options.dart
      android/app/google-services.json
  state.json                the active profile
  applied.json              whose files are in the project now
  .originals/               the project's own versions of swapped files
```

The editor shows the selected profile top to bottom: its **configuration**
(with the exact command it runs and a Run/Build button), then the **files
included**, with an editor for the open one.

- **Configuration**: run or build, mode, device (or the toolbar's) or build
  platform, entry point, flavor, extra arguments. Run/Build in the toolbar
  (F5) starts it.
- **Files**: add a new file (empty or pasted), a copy of the project's file
  (empty if the project has none), or a file on disk
  (`~/Downloads/google-services.json`). The checkbox on a file passes it with
  `--dart-define-from-file`; env files (`.env`, `.env.qa`, `prod.env`) are
  ticked when added. Text files are edited in place; env files also get a
  **Table** view: one row per variable, the checkbox comments a line out,
  `bool.fromEnvironment` variables get a switch, variables the code reads but
  the file doesn't set are offered as chips, unknown ones get a `?`. Binary
  files (keystores…) can be replaced but not edited.
- **Applying files**: every run or build first writes the profile's files
  into the project (the console lists what changed). The first time a file
  is replaced, the project's own version goes to `.envs/.originals/`; it
  comes back when you use a profile without that file, **No profile**, or
  **Restore project files**. **Apply files to project now** swaps without
  running (e.g. before building from the IDE). If you edit an applied file in
  the project by hand, the next swap keeps a copy in `.envs/.backup/`.
  Swapped files show as modified in `git status` until restored.
- **No profile** does a debug run of the project as it is, with no
  `--dart-define-from-file`.
- Profiles from the first version (`.envs/<name>.env`) are converted on
  first use: the env becomes the profile's `.env` file, passed by its
  configuration; the old files move to `.envs/.migrated/`.

## Run and build

| | |
| --- | --- |
| Run / Build (F5) | applies the profile's files, then starts its configuration; unsaved edits are saved first |
| Hot reload (Ctrl+\\) | `app.restart` over the machine protocol; compile errors show in the console |
| Hot restart (Ctrl+Shift+\\) | same, full restart |
| Stop (Shift+F5) | `app.stop`, then kills flutter if it doesn't exit |
| Ctrl+S | save the open file and the configuration |

Files and env values are applied at launch (defines are compile-time
constants), so **hot reload and hot restart don't pick up profile changes**. When the running app's profile files have changed
since it started, a banner offers **Run again** (stop and run with the new values).

The console keeps one tab per run or build (the last 5000 lines each), with a
filter, copy, and copy buttons for the DevTools URL and the built file.
Runs keep going when you close the page; reopening it shows them again.
They stop when the server stops.

## Limits (it's an experiment)

- Uses the project's puro env (`.puro.json`), else `FLUTTER_ROOT`, else
  `flutter` on PATH (on this machine that's the snap one, possibly another
  version). Start the server with `FLUTTER=/path/to/flutter` to force one.
- No emulator launching: start the emulator yourself, then refresh devices.
- Output is polled (every 0.7s while something runs), not streamed.
- `fonts/` bundles Noto Sans Mono (SIL Open Font License, `fonts/OFL.txt`)
  for the console, since the web build has no system monospace font.
