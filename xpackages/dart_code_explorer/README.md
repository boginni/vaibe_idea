# dart_code_explorer (experimental)

Explore a Flutter project's Dart code and scaffold architecture layers.
The goal: **create a repository interface and get its implementation,
datasource and DI registration for free**, using the project's own
conventions. Runs on web and desktop; all file access goes through
[`local_server`](../local_server)'s `dart-code` module.

```bash
cd xpackages/dart_code_explorer && flutter build web
cd ../local_server
dart run bin/server.dart --web-root ../dart_code_explorer/build/web   # http://localhost:8787
# or: cd ../dart_code_explorer && flutter run -d linux
```

Deep links: `?tab=files|repositories|architecture|new|watch`,
`?repository=PdvRepository&member=getPdvById`, `?server=http://localhost:8799`
(when the web build talks to a server on another port).

"Open in IDE" buttons run the server's `--ide` command; by default it opens the
file in the Android Studio window that already has the project.

> Commit first. Apply writes straight to disk (git is the undo button).

## Tabs

- **Files:** read-only folder tree of the whole project, file search, and a
  viewer (Dart highlighted, images shown). Independent of the other tabs: it
  only uses local_server's core file routes.
- **Repositories:** one repository at a time, in three columns:
  - *used by*: classes that use it; select a method to see only its callers,
    with the exact lines;
  - *methods*: a card per method with usage count, ✓/✗ per layer, how the
    impl reaches the datasource (forward, different name, combined), and
    "differs" when a layer's signature no longer matches the interface;
  - *implementations*: impl → datasource → datasource impls (pick one when
    there are several), and the selected method's code in each layer.

  Changes (each previewed as diffs, then applied): rename method, change
  return type, add method, delete method, rename repository (moves files and
  fixes imports, optionally the datasource too), and sync drifted signatures.
  "Dependencies" lists what the layer files use, grouped by this project,
  workspace packages, pub packages and the SDK.
- **Architecture:** each repository interface as a chain:
  `impl → datasource → datasource impl → DI`. ✗ marks what's missing, and
  members present in the interface but absent from an impl are listed.
  **Scaffold** previews the exact files/diffs, then applies them.
- **New repo:** a name plus one signature per line. It creates the interface,
  then everything above.
- **Watch:** a server-side watcher on the repository folder. Create or edit a
  `*_repository.dart` in your IDE and it reports the gaps, or with
  **auto-apply** generates them as soon as the file saves without syntax
  errors. It also reports drift (an impl or datasource signature that no
  longer matches the interface) and offers to sync it; drift is never
  auto-applied.

## What gets generated (smartpad conventions)

For `abstract interface class CustomerRepository` in `lib/src/domain/repositories/`:

| File | Content |
| --- | --- |
| `data/i_datasource/customer_datasource.dart` | `abstract class CustomerDatasource`, same API with `Result` unwrapped (`Future<Result<T>>` becomes `Future<T>`) |
| `data/datasource/customer_datasource_impl.dart` | `CustomerDatasourceImpl`, every member `=> throw UnimplementedError()` |
| `data/repositories/customer_repository_impl.dart` | `CustomerRepositoryImpl(this.datasource)`, forwarding with the usual `try { Result.success(...) } catch (e, s) { Result.failureFromCatch(e, s) }` |
| `presenter/core/core_dependencies.dart` | sorted imports + `i.registerFactory<...>` lines at the end of `_init` |

Existing pieces are reused, not regenerated: an existing impl only gets the
missing members, a concrete datasource without an interface is treated as its
own impl, and constructor arity drives the `i.get()` count in DI. New files are
`dart format`ted and have unused imports removed with `dart fix`.

Paths and names live in a recipe. Override any key per project in
`.local_server/dart_code.json`, e.g.

```json
{ "diFile": "lib/src/presenter/shell/shell_dependencies.dart" }
```

## How operations find code

The server keeps a resolved (type-checked) analysis of the project in memory,
so it knows *which* `getAll` a call refers to. The first build takes about 20
seconds on smartpad (it starts when the server starts) and about 2 GB of
memory; after that only changed files, and the files that referenced them, are
re-analyzed. Edits replace exact source ranges from the analyzer, never
find-and-replace.

- Rename method: interface, every impl, every call site. The datasource
  follows when the impl forwards to `datasource.sameName`; when it calls a
  different name you choose; when it combines calls it stays (manual).
- Change return type / delete method: every layer; call sites are left for
  the IDE and listed.
- Rename repository: classes starting with the old name, files named after
  them, every import (relative or `package:`), DI. Variable names are not
  renamed.

## Limits (it's an experiment)

- Scaffolding uses syntax-only analysis. Types the interface uses must be
  imported in the interface (or via "Extra imports").
- Only files under `lib/` that the analyzer covers are searched; files listed
  in `analyzer: exclude:` (`*.g.dart`, mocks) are not updated by operations.
- Parameter operations (add, remove, rename, reorder, convert to a class) are
  not there yet (see LATER.md).
- Only the repository → datasource pattern is known. Other patterns (use
  cases, controllers) would be new recipes in the server module.
- Repository methods are forwarded 1:1 to the datasource; anything smarter is
  yours to write.
