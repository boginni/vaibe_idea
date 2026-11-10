# Later: dart_code_explorer

Ideas not included in NEXT_RUN.md. The longer reasoning is in BRAINSTORM.md.
Move an item to NEXT_RUN.md when it's ready.


## Reusing repositories across projects

Save a repository and import it into other projects, with fixes reaching
every project that uses it. Still being discussed (BRAINSTORM.md section 2).

Starting points already in NEXT_RUN.md: the index, the dependency view, and
the experimental "extract repository to package".

Open questions:

- Which repositories would actually be reused in a second project? Probably
  infrastructure ones (auth, crashlytics, preferences, device runtime,
  uploads, sync) more than domain ones. Answer this first; it drives the
  rest.
- Host contract: a repository needs things it can't bring along (a
  configured Dio, a database). How does it declare them, and how does the
  importing project provide them? Can smartpad's datasources depend on
  abstractions without a big rewrite?
- Copy or depend, which decides where it's saved:
  - depend (Dart package in git or pub): fixes arrive on upgrade, hard to
    customize per project;
  - copy: each project owns and changes it, fixes don't travel;
  - copy with origin and version recorded: updates are 3-way merges, can
    conflict.
- Automatic fixes and versions: realistically a diff you review and accept.
  How much review is acceptable, and who decides version bumps?
- Identity: a stable id so the same repository is recognized in two
  projects (manifest file or marker comment). Format depends on copy vs
  depend.
- Other conventions: riverpod instead of get_it, other folders, no Result.
  Is supporting them a goal?
- Existing tools to study first: Dart packages and workspaces, mason
  (Dart templates called bricks, with a registry), bit.dev (closest to the
  whole idea).


## File editor

The file view is read-only in the next run. Later: edit and save through the
server, detect when the file changed on disk, dart format on save. Explore
how far it can go.


## Parameter operations

- Add, remove, rename, reorder parameters across layers. Callers: placeholder
  argument or left for the IDE.
- Convert parameters to a class, and the reverse:
  - generated class: const constructor, final fields, keeps defaults and
    required;
  - where it lives: in the repository file, or
    domain/params/<name>_params.dart (a Recipe setting);
  - the datasource takes the same class (simplest);
  - callers: getUsers(page: 1) becomes
    getUsers(const GetUsersParams(page: 1)), const only when all arguments
    are constant;
  - side effect: adding a parameter later doesn't break callers;
  - the New Repository page could offer "use params classes".


## Hybrid mode

Show the fast syntax-only data right away and fill in exact callers when
the resolved analysis is ready. Speed only, not needed yet.


## Test management

smartpad has no app tests yet (no test/ folder, no mocking library).

- Generate repository impl tests: mock the datasource, two tests per method
  (value returns success, throw returns failure). Needs mocktail as a dev
  dependency. Model parameters get a fake or a TODO.
- Track tests per method: find tests that reference each method and show a
  count on the method card. Open the test in the IDE.
- Run one method's tests from the UI (flutter test --plain-name) and show
  pass/fail.
- Coverage with flutter test --coverage and lcov.
- Keep tests in sync: operations treat tests as one more layer (rename
  renames in tests, add method generates its tests), and the watcher flags
  methods without tests.
- Datasource impl tests (Dio, drift) are too specific to generate; better
  for templates or AI assist.
- Once tests exist, they move with a repository extracted to a package.


## Other ideas

- Graph view: repositories as nodes, controllers on one side, datasources on
  the other. Spot unused repositories (CacheRepository) or controllers using
  too many repositories.
- Dead code: methods with no callers, datasource methods no repository
  calls.
- Templates per method shape: stream, paginated list, cache-then-network.
  Generates a smarter impl than plain forwarding.
- Same layout for other layers: use cases, controllers and pages, models and
  JSON factories.
- AI assist: "implement this datasource method using Dio like the others in
  this folder".
- Android Studio plugin for the reverse direction: right-click a repository
  in the IDE and open it in the explorer.
- One git commit per apply, so undo is git revert.
- Doc comments: edit once, copy to every layer.
