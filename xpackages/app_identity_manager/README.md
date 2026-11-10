# app_identity_manager (experimental)

Manage the **app icon** and **package ID** of a Flutter project for
**Android, iOS and Linux** from a Flutter UI that runs on desktop or web.

A browser can't touch your disk, so the UI talks to
[`local_server`](../local_server) (its `app-identity` module edits the files;
the core runs shell commands for the Console tab).

```
┌──────────────────────┐  HTTP (localhost:8787)  ┌─────────────────────────────┐
│ Flutter UI           │ ──────────────────────▶ │ xpackages/local_server       │──▶ android/ ios/ linux/
│ web / linux / macOS  │                         │  core + app-identity module  │
└──────────────────────┘                         └─────────────────────────────┘
```

## Run

```bash
# 1. build the web UI (skip if you'll use the desktop app)
cd xpackages/app_identity_manager && flutter build web

# 2. start the server (defaults to the closest Flutter app above the cwd, i.e. smartpad)
cd ../local_server && dart pub get
dart run bin/server.dart --web-root ../app_identity_manager/build/web   # open http://localhost:8787
#   add --project /abs/path/to/app to manage another app

# or run the UI on desktop / dev
cd ../app_identity_manager && flutter run -d linux     # or -d chrome
```

> Commit (or stash) first. Every action writes straight to disk; git is the undo
> button (the Console tab has a "Revert android/ios/linux" shortcut).

## What it changes

**Package ID**
- Android: `applicationId` + `namespace` in `android/app/build.gradle(.kts)`,
  moves `src/main/kotlin|java/<old/package>` to the new folder and rewrites the
  `package` line. Warns about `google-services.json` and any leftover reference.
- iOS: every `PRODUCT_BUNDLE_IDENTIFIER` in `project.pbxproj` that equals or is
  prefixed by the old id (so `.RunnerTests` and extensions keep their suffix).
- Linux: `set(APPLICATION_ID ...)` in `linux/CMakeLists.txt`.

**Icons** (from one square PNG, ideally ≥1024px)
- Android: `mipmap-*/ic_launcher.png` (48dp), `ic_launcher_round.png` if present,
  and adaptive layers (foreground with configurable safe-zone scale, solid
  background, monochrome for themed icons) + `mipmap-anydpi-v26/ic_launcher.xml`.
- iOS: every slot in `AppIcon.appiconset/Contents.json`, flattened onto the
  background color (App Store rejects transparency).
- Linux: `linux/runner/resources/app_icon.png` (512px). Flutter's Linux runner
  has no icon support, so the first run also patches `linux/CMakeLists.txt`
  (install the PNG into `bundle/data/`) and `my_application.cc`
  (`gtk_window_set_icon_from_file`). Both patches carry an
  `app_identity_manager:` marker and are only applied once.

## Server

Endpoints, safety model and how to add more modules: see
[`local_server`](../local_server/README.md).
