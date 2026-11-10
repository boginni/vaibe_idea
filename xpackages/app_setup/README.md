# app_setup (experimental)

What `script/generate_presenter_feature` does, with options, plus setting up
that architecture in a new app. The work is done by
[`local_server`](../local_server)'s `app-setup` module; every change shows a
live preview of each file (new / replace / edit) before anything is written,
and `dart format` runs on the result.

```bash
cd xpackages/app_setup && flutter build web
cd ../local_server
dart run bin/server.dart --web-root ../app_setup/build/web   # http://localhost:8787
# or: cd ../app_setup && flutter run -d linux
```

`?server=http://localhost:8799` points the web build at a server on another
port; `?project=/path/to/app` picks another project.

## New feature

Same layout as the script (`<name>_route.dart`, `controller/`, `pages/`), and:

- **Where**: top level (`core_routes.dart`) or inside a route group found in
  the project (`ShellRoutes`, `AuthRoutes`…). The route is **registered** in
  that group's `routes` list (plus the import); child paths are
  `/${ShellRouteConfig.basePath}/${XRouteConfig.basePath}` like the existing ones.
- **Route group**: generates `<name>_routes.dart` with
  `class XRoutes extends CustomGoRoute` and an empty `routes` list, so
  features can go inside it.
- **Parameters**: query parameters (String, int, num, double, bool;
  required or optional), validated in `hasValidParams`, parsed in
  `getRouteFromParams`, passed to the page and to `controller.load(...)`.
- **Store**:
  - *States*: the script's sealed class, with the states you pick
    (initial, loading, success, empty, failure, custom ones) and fields per
    state (`success(items: List<PdvModel>)`). The first state is the
    starting value; the page calls `load()` while in `initial`.
  - *Values*: fields with getters/setters that notify, like `AppStore`.
  - *States + values*: both, like `PdvFotosDropdownsStore`; state pages
    also get the store.
- **Dependencies**: classes from the project (searchable) added to the
  controller's constructor and resolved with `CoreDependencies.get()` in the
  route; imports are worked out (relative, or `package:` for local packages).
  Types in fields are imported the same way.
- **Pages**: one per state (except initial), or the project's
  `GenericLoadingStatePage` / `GenericFailureStatePage`.
  **Responsive** uses `ResponsiveBuilder`: `pages/phone/`, `pages/tablet/`,
  `pages/desktop/`… each with its own page and state widgets (like
  `listagem_pdv`).

## App setup

For a project without `lib/src/presenter/core/core_routes.dart` (e.g. right
after `flutter create`): main.dart, `AppWidget`, `AppController`/`AppStore`,
`CoreRoutes` (GoRouter with custom_go_router routes), `CoreDependencies`
(get_it), a seeded `MaterialTheme`, `ResponsiveBuilder`, generic state pages,
`Environment`, the domain/data folders, and a home feature (same options as
above) as the first route. It also adds go_router/get_it to the pubspec
(custom_go_router too when `packages/custom_go_router` exists; otherwise add
it yourself), `formatter: trailing_commas: preserve` to analysis_options, and
replaces flutter create's counter test with one that opens the home page.

Tested: generated features analyze clean inside smartpad (all store kinds,
params, dependencies, responsive, groups); a set-up app analyzes, passes its
test and runs.

## Limits (it's an experiment)

- Generated pages are placeholders (like the script's).
- Registration finds the list by text (`routes: [` / `get routes => [`); if
  a group file looks different, it says so and you register by hand.
- Types it can't find are listed for you to import.
- Reuses no l10n: generic pages from app setup have English strings.
