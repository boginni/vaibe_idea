# asset_manager (experimental)

Manage the assets of the local packages (`packages/*/assets/`) without
touching the generated classes or running a generate script: the
[`local_server`](../local_server) `assets` module rewrites them on every
change.

```bash
cd xpackages/asset_manager && flutter build web
cd ../local_server
dart run bin/server.dart --web-root ../asset_manager/build/web   # http://localhost:8787
# or: cd ../asset_manager && flutter run -d linux
```

`?server=http://localhost:8799` points the web build at a server on another
port; `?project=/path/to/app` picks another project.

## What it keeps in sync

For a package like `smartpad_assets`:

- **The class** (`lib/src/smartpad_assets.dart`): one constant per file,
  named from its path under `assets/`, formatted like `dart format` does:

  ```dart
  abstract final class SmartpadAssets {
    static const iconsHomeSvg = 'packages/smartpad_assets/assets/icons/home.svg';
    static const placeholderImageJpg =
        'packages/smartpad_assets/assets/placeholder_image.jpg';
  }
  ```

  `assets/icons/home_filled.svg` → `iconsHomeFilledSvg`. Hidden files and
  `2.0x/`-style variant folders are skipped; clashing names get a number.
- **The pubspec**: `flutter: assets:` lists every folder that holds files
  (Flutter doesn't include subfolders of `assets/` by itself). Entries
  outside `assets/` are left alone.
- **The code**: renaming or moving a file or folder rewrites
  `SmartpadAssets.oldName` → `SmartpadAssets.newName` in `lib/`, `test/` and
  `packages/*/{lib,test}`. Each asset shows how often the code uses it;
  deleting a used one asks first, and constants the code still uses after
  their file is gone are listed in red.

Files added or removed outside the app (Finder, git pull…) show the package
as **out of date**; **Generate** fixes it. The class file is only overwritten
when it holds nothing but the generated class.

## Packages

- **Asset packages**: those with a generated class.
- **Other packages**: **Set up assets** creates `assets/`, an empty class in
  `lib/src/<name>.dart` and exports it from `lib/<name>.dart`.
- **New asset package**: `packages/<name>` with `resolution: workspace`,
  `assets/`, the class, lints copied from a sibling package, and an entry in
  the app's dependencies. Run `flutter pub get` afterwards.

## Limits (it's an experiment)

- No drag and drop: **Add to <folder>** opens a file picker (multi-select).
- Uploads go as base64 JSON; fine for icons and images, not for huge files.
- Constant naming is this tool's rule, inferred from the existing
  `SmartpadAssets` (the original generate script isn't in the repo).
- Reference rewriting is a text replace of `Class.name`, not a refactoring
  through the analyzer.
- `fonts/` bundles Noto Sans Mono (SIL Open Font License, `fonts/OFL.txt`)
  for code, since the web build has no system monospace font.
