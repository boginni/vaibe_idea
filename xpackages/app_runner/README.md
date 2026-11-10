# app_runner (experimental)

Run, hot reload and build the app with **env profiles**: one `.env` per
situation (local debug, a feature you're testing, QA, release…), edited as a
table or as text and passed to Flutter with `--dart-define-from-file`. The
work is done by [`local_server`](../local_server)'s `app-runner` module.

```bash
cd xpackages/app_runner && flutter build web
cd ../local_server
dart run bin/server.dart --web-root ../app_runner/build/web   # http://localhost:8787
# or: cd ../app_runner && flutter run -d linux
```

`?server=http://localhost:8799` points the web build at a server on another
port; `?project=/path/to/app` picks another project.

## Env profiles

- Stored by the server in the project as `.envs/<name>.env`, with
  `.envs/profiles.json` for each one's category, description and which one is
  active. `.envs/` gets its own `.gitignore` (`*`), so profiles (which often
  hold credentials) never get committed.
- They are plain `.env` files, so they also work outside this app:
  `flutter run --dart-define-from-file=.envs/checkin.env`.
- **Table** view: one row per variable; the checkbox comments a line out
  (`# KEY=value`), so the app uses its default. Variables the code reads with
  `bool.fromEnvironment` get a switch. Variables the code reads but the
  profile doesn't set are offered as chips (with their default); variables the
  code never reads get a `?`.
- **Text** view: the raw file. Both views edit the same text, so comments and
  order survive table edits.
- The project's own `.env` (what CI and the Android Studio run configuration
  read) is listed too and can be edited. **Copy to project .env** on a profile
  overwrites it, keeping the old one in `.envs/.env.backup`.
- **No env** runs without `--dart-define-from-file`.

## Run and build

| | |
| --- | --- |
| Run (F5) | `flutter run --machine -d <device> --<mode> -t <entry point>` with the selected profile; unsaved profile edits are saved first |
| Hot reload (Ctrl+\\) | `app.restart` over the machine protocol; compile errors show in the console |
| Hot restart (Ctrl+Shift+\\) | same, full restart |
| Stop (Shift+F5) | `app.stop`, then kills flutter if it doesn't exit |
| Build | `flutter build <apk/appbundle/ios/ipa/linux/macos/windows/web> --<mode>` with the selected profile; the console shows the built file |
| Ctrl+S | save the profile |

Env values are compile-time constants, so **hot reload and hot restart don't
pick up changes**. When the running app's profile has changed since it
started, a banner offers **Run again** (stop and run with the new values).

The console keeps one tab per run or build (the last 5000 lines each), with a
filter, copy, and copy buttons for the DevTools URL and the built file.
Runs keep going when you close the page; reopening it shows them again.
They stop when the server stops.

## Limits (it's an experiment)

- Uses the project's puro env (`.puro.json`), else `FLUTTER_ROOT`, else
  `flutter` on PATH (on this machine that's the snap one, possibly another
  version). Start the server with `FLUTTER=/path/to/flutter` to force one.
- No flavors or extra flutter arguments in the UI yet (the server's `/run` and
  `/build` accept `extraArgs`).
- No emulator launching: start the emulator yourself, then refresh devices.
- Output is polled (every 0.7s while something runs), not streamed.
- `fonts/` bundles Noto Sans Mono (SIL Open Font License, `fonts/OFL.txt`)
  for the console, since the web build has no system monospace font.
