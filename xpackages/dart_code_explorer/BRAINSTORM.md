# Brainstorm: dart_code_explorer

Ideas, not commitments. Nothing here is built yet.

## The pain

In a layered architecture one idea lives in many files:

```
CustomerRepository        (domain interface)
CustomerRepositoryImpl    (data, wraps in Result)
CustomerDatasource        (data interface, unwrapped)
CustomerDatasourceImpl    (+ Debug / Mock variants)
core_dependencies.dart    (DI)
controllers / use cases   (callers)
```

Renaming one method, adding a parameter or changing a return type means
opening every layer and repeating the same edit by hand. The tool should let
you **change the idea once** and have every layer follow.

Guiding rule: **macro over micro**. The tool changes the shape of the code
across layers. It's fine if the result doesn't compile yet (a caller now passes
the wrong argument, an impl body needs new logic). Fixing those spots is the
micro work, done in the IDE. The tool's job is the big picture and the
repetitive edits.

---

## 1. Folder tree in the Files tab

Show files inside their real folder structure instead of a flat list:

```
lib/
└─ src/
   ├─ domain/
   │  └─ repositories/        [repository] 22
   │     ├─ auth_repository.dart
   │     └─ ...
   ├─ data/
   │  ├─ datasource/          [datasource impl] 23
   │  ├─ i_datasource/        [datasource] 20
   │  └─ repositories/        [repository impl] 21
   └─ presenter/
      └─ core/core_dependencies.dart   [DI]
```

- Folders collapse and expand, show file counts, and the role badge sits on the folder.
- Search filters the tree but keeps the parent folders visible.
- Also scan `packages/*/lib` (models, database) as extra roots.
- Optional "flat by layer" view: group by role instead of by folder.


Question:
Is the file tab really necessary? as maybe its usefull to locate where an implementation happens but ultimally seams quite redundant... unless there maybe an option like: "open in android studio" would that be possible??

the open in android studio is not to open a new window but taking the current one... this might be challenging... pehaps a plugin will help

> **Answer (Claude):** Agreed, the Files tab mostly repeats what the IDE
> already does better. I'd drop the folder tree and spend that effort on
> **"Open in Android Studio"**, which every view gets (callers, impls, method
> cards, plan diffs).
>
> It's easier than it looks, and no plugin is needed. JetBrains IDEs are
> single-instance: running the launcher again hands the request to the IDE
> that's already open, which opens the file **in the window that already has
> that project**, at the line you asked for:
>
> ```
> android-studio --line 42 /abs/path/lib/src/data/repositories/x_repository_impl.dart
> ```
>
> (`/snap/bin/android-studio` is installed on this machine.) The server
> already runs commands, so this is a small `POST /api/open-in-ide
> {path, line}` route in local_server. The command is configurable, so VS
> Code works too (`code -g file:line`, which also reuses the window).
>
> Other options, in case the launcher doesn't behave:
> - JetBrains' built-in server: `http://localhost:63342/api/file/<path>:<line>`.
    >   It opens in the running IDE, but newer versions ask you to confirm the
    >   first time.
> - A plugin: only worth it later if we want the reverse direction ("show
    >   this repository in the explorer" from a right-click in the IDE).
>
> What I'd keep of the Files tab: a quick search box ("jump to class") that
> opens the result in the IDE. The outline and references views move into the
> entity view, where they actually add something.

---


I decided to want the file view for future porpuses, but i want it far more decoupled from other features, this could be useful to later test if it might be possible to have a file editor feature... i want to explore how far can take this idea

## 2. Entity view: the repository as a "heart"

A screen focused on **one repository**, laid out in three columns:

```
┌─ USED BY ───────────────┬─ CustomerRepository ───────────────┬─ IMPLEMENTATIONS ──────────┐
│                         │                                    │ ● CustomerRepositoryImpl   │
│ ShellController         │  ┌──────────────────────────────┐  │   └ CustomerDatasource     │
│   · getAll  (2 calls)   │  │ getAll                     ✎ │  │      ● CustomerDatasourceImpl
│   · delete  (1 call)    │  │ Future<Result<List<Pdv>>>  ✎ │  │      ○ CustomerDatasourceDebug
│                         │  │ ( {int page = 1} )      + − ↕ │  │                            │
│ PdvVisitaController     │  │ used 3× · impl ✓ · ds ✓       │  │ ── selected: getAll ──      │
│   · getAll  (1 call)    │  └──────────────────────────────┘  │ RepositoryImpl:            │
│                         │  ┌──────────────────────────────┐  │   try {                    │
│ core_dependencies.dart  │  │ delete                     ✎ │  │     Result.success(await   │
│   · registerFactory     │  │ Future<Result<void>>       ✎ │  │       datasource.getAll(   │
│                         │  │ ( String id )           + − ↕ │  │         page: page));      │
│                         │  │ used 1× · impl ✓ · ds ✗       │  │ DatasourceImpl:            │
│                         │  └──────────────────────────────┘  │   final res = await dio... │
│                         │  [ + add method ]                  │                            │
└─────────────────────────┴────────────────────────────────────┴────────────────────────────┘
```

### Left: who uses it (consumers)
- Every class that depends on the repository: controllers, use cases, other
  repositories, DI.
- Grouped by class, then by method: "ShellController calls `getAll` twice".
- Selecting a method in the center highlights only its callers on the left
  ("who breaks if I change this?").
- Click a caller to see the call site in the source view.

### Center: the repository and its methods as objects ("arms")
Each method is a card, not a line of text:
- **Name**: edit inline, and the rename applies to every layer.
- **Return type**: edit it and each layer gets its own version (repository
  keeps `Result<T>`, datasource gets plain `T`).
- **Parameters**: add, remove, rename, reorder, change type, toggle
  named/required.
- **Health**: usage count, plus ✓/✗ for "exists in impl / datasource /
  datasource impl".
- **Add method / delete method**: affects every layer.
- **Doc comment**: edit it once and copy it to every layer.

### Right: implementations
- The implementation tree: `RepositoryImpl` → its datasource → every
  `DatasourceImpl` (real, `*Debug`, mocks).
- If there are several, pick one with a radio button.
- When a method is selected in the center, show **just that method's body** in
  each layer, side by side or stacked, so you can follow one call down the
  layers: repository → datasource → HTTP/DB.
- Flag impls that do more than forward the call (they combine calls or add
  logic), because a rename there needs extra care.


Question:
Important disclaimer is that this visualization might not be ideal in the long run, but it helps scaffonding the application right now, the point is having easy way to visualize who uses it, where its implemented and its members...

Ideally, this would be something like, save repository so i could import and export it to other projects, so... understanding all entities/models it uses as well as implementation dependencies could be crutial... if this works, I might revolutionize software engineering... but this would create some questions? WHERE it would be saved? Repository version control... bug fixes could be automatically implemented between uses?

currently very complex... what do you think about it? can you point all the complexities of this idea?

> **Answer (Claude):** The visualization being temporary is fine. What lasts
> is the index underneath (who uses it, where it's implemented, its members),
> and any future view can reuse it.
>
> On portable repositories: the idea is good, but most of it already exists in
> pieces, and the hard parts are not where they first appear. Split below into
> what's solid enough to build and what still needs discussion.
>
> ### Solid: clear path, could be built
>
> **A. The index (who uses it, where it's implemented, its members).** Needed
> by the entity view anyway, and every other idea here builds on it.
>
> **B. Dependency closure as a read-only view.** A repository is never just
> its four files. `CustomerRepositoryImpl` pulls in:
> - models (`smartpad_models`), and their own models, JSON factories and enums;
> - `Result` (`error_handler_with_result`);
> - the infrastructure the datasource impl uses: the Dio instance with its
    >   auth interceptor, base URL, endpoints, the drift database and tables, and
    >   preferences;
> - other repositories it calls, constants, env/flavor config;
> - pub packages and their versions.
>
> The resolved analyzer can compute this graph. Just *showing* it ("this
> repository depends on these 14 things") is useful today, for reviews and
> refactors, whether or not export ever happens. It's also the hardest problem
> of export, so solving it early lowers the risk of everything else.
>
> Points C and D will be experiemental 
> 
> **C. "Extract repository to package" inside this workspace.** Move a
> repository with its datasource and models into `packages/<feature>`. The
> workspace (`packages/*`) already exists, the closure from B says what has to
> move, and the result is already shareable as a git dependency. Useful right
> away (cleaner boundaries, faster analysis) and the first real step toward
> portability.
>
> **D. Tests travel with it.** If a repository has tests (see Test Management),
> they move into the package with it. Without them, a "fix propagated" is
> unverified. No open questions here, it just depends on tests existing.
>
>
> ### Needs more discussion
>
> Poimnt E is IMO not reasdy as i dont understand bit.dev nor matured this idea enough
> **E. Reuse existing tools instead of inventing.** Dart packages + pub/git
> dependencies for versioning, **mason** (Dart-native templates called
> "bricks", with a registry) if copy-style reuse is wanted. **Bit** (bit.dev)
> is the closest prior art to the whole idea (shared, versioned components that
> can be ejected and edited) and is worth studying before designing more.
> 
> **1. Ports: what the repository needs from the host.** Things like "a
> configured Dio" or "a database" can't be copied, because each project has its
> own. The exported unit has to declare them ("requires: `HttpClient`,
> `AppDatabase`") and the importing project has to wire them up. Open: what
> those contracts look like, and whether smartpad's datasources can depend on
> abstractions instead of the concrete Dio/drift setup without a big rewrite.
>
> **2. Copy or depend (this decides "where is it saved").**
> - **Depend** (a Dart package in git or pub): versioned, and bug fixes reach
    >   every project on `pub upgrade`. But customizing it per project is awkward.
> - **Copy** (like shadcn/ui or mason bricks): each project owns and can change
    >   the code. But fixes don't travel automatically.
> - **Copy with provenance** (the middle ground): stamp the copied files with
    >   their origin and version. "Update" then does a 3-way merge (original
    >   version, upstream fix, local edits), like `cruft`/`copier` do for templates.
>
> Open: which one fits how you actually work. Do projects customize shared
> code, or would they use it as is?
>
> **3. Automatic bug fixes and versioning.** They only apply cleanly while the
> code is still close to the original. Once a project has customized it, the
> fix becomes a merge, possibly with conflicts, and someone has to review it. A
> fix that changes the interface also breaks callers in each project.
> "Automatic" realistically means "proposed as a diff you accept", not silent.
> Open: how much review is acceptable, and who decides the version bumps.
>
> **4. Identity.** How do we know `CustomerRepository` in project A is "the
> same" as in project B? It needs a stable id (manifest file or marker comment)
> written at export time. Simple once 2 is decided; the format depends on it.
>
> **5. Different conventions between projects.** Another project may use
> riverpod instead of get_it, other folders, other suffixes, or no `Result`.
> Folders and names can be translated through the `Recipe`; the error-handling
> style (`Result` vs exceptions) can't, really. Open: is supporting other
> conventions a goal, or would all your projects follow smartpad's?
>
> **6. Which repositories are worth reusing at all.** A repository is mostly a
> client for a specific API, so reuse only pays off when projects share the
> backend or the concern. My guess is the wins are infrastructure-like
> (auth, crashlytics, preferences, device runtime, uploads, sync), not domain
> ones like `PdvVisita`. Open: which concrete repositories you'd want in a
> second project. That list would drive every other decision here.
>
> **What I'd do:** build A, B and C (in that order, after the entity view),
> and treat 1–6 as questions to settle when a second project actually needs a
> repository from this one. Question 6 is the one to answer first.

---

## 3. Cross-layer operations (the "change once" engine)

Every edit in the entity view becomes an **operation**. It is turned into a
plan (one change per file), previewed as diffs like the current scaffold
dialog, then applied.

| Operation | Interface | Repository impl | Datasource (+ impls) | Callers |
| --- | --- | --- | --- | --- |
| Rename method | rename | rename + forwarded call | rename (if 1:1) | rename call sites |
| Change return type | set `T'` | update signature | `unwrap(T')` | leave (micro) |
| Add parameter | add | add + forward | add | add a placeholder arg (`TODO`) or leave |
| Remove parameter | remove | remove + forward | remove | remove the argument |
| Rename parameter | rename | rename + forward | rename | named args only |
| Reorder parameters | reorder | reorder + forward | reorder | reorder positional args |
| Add method | add | generate forward | generate | none |
| Delete method | delete | delete | delete (if unused elsewhere) | leave, show as broken |
| Move/rename repository | rename class/file | rename impl class/file | optional | update types/imports, DI |

Operations could be **queued**: make several edits, see one combined preview,
apply once. Each apply could also become one git commit, so undo is
`git revert`.

### Knowing which datasource method a repository method uses
A rename only reaches the datasource when we know which datasource method the
repository method calls. Three cases:
- **1:1 forward** (the generated pattern): the impl body calls
  `datasource.sameName(...)`. Safe to rename across.
- **Different name**: the body calls `datasource.otherName(...)`. Show the
  link in the UI and ask whether to rename both.
- **Composed**: the body calls several methods or adds logic. Rename the
  repository side only and mark it as "manual".

---


I think its important to mention that, i really like when paramters are classes it self, like class GetUsesParams where it is a const class, i dont do that more often due to verbosity, but having a convert to class params could be helpfull

> **Answer (Claude):** Good fit. It's a classic refactoring ("introduce
> parameter object") and it's almost fully mechanical, so it belongs in the
> operations table:
>
> | Operation | Interface | Repository impl | Datasource (+ impls) | Callers |
> | --- | --- | --- | --- | --- |
> | Convert params to class | `getUsers(GetUsersParams params)` + generate the class | take `params`, forward it | same class, or destructure (choice) | `getUsers(page: 1)` → `getUsers(const GetUsersParams(page: 1))` |
> | Inline params class | reverse | reverse | reverse | reverse |
>
> Generated class: `const` constructor, `final` fields, named params that keep
> their defaults and `required`. Optionally `==`/`hashCode`/`copyWith`.
>
> Decisions to make:
> - **Where the class lives:** in the repository file (least noise), or
    >   `domain/params/get_users_params.dart`. I'd make it a `Recipe` setting.
> - **Does the datasource take the same class?** Simplest is yes (the domain
    >   class reaching data is fine here since the datasource already uses domain
    >   models).
> - **`const` at call sites:** only when every argument is constant, which the
    >   resolved analyzer can tell. Otherwise no `const`, and the lint
    >   (`prefer_const_constructors`) handles the rest.
>
> A nice side effect: with a params class, **adding a parameter later stops
> being a breaking change**. You add a field with a default and no caller
> changes. So this operation also makes the change-once engine's hardest case
> (add parameter → every call site) mostly go away. The New Repository page
> could also offer "use params classes" when generating.

## 4. What it needs under the hood

- **Resolved analysis for usages.** Today it parses syntax only (fast, but
  "who calls `getAll`?" is a text search). Accurate callers and renames need
  the analyzer's resolved mode (`AnalysisContextCollection`), which knows that
  `repo.getAll()` in a controller is *this* `getAll`. It's slower, so build it
  once, keep it warm in the server, and refresh changed files.
- **Edits from analyzer offsets**, not regex: replace exact source ranges,
  then `dart format`.
- **Hybrid mode**: show the syntax-only view instantly, and fill in callers
  once the resolved index is ready.
- **Watch for drift**: the server watcher could warn that "the interface
  changed `getAll` and the impl still has the old signature", and offer to sync.

---

I dont quite understand the needs of this, is it problems that needs to be addresed or opmizations? please explain it further

> **Answer (Claude):** Two are real problems, one is an optimization, and one
> is a feature.
>
> - Resolved analysis is a problem to solve. Today "who calls `getAll`" is a
>   text search, and many repositories have a `getAll`. The read-only view can
>   live with that (it shows a few extra callers). Renaming call sites can't:
>   it would rename `getAll` on the wrong classes. So it's required before any
>   operation touches callers, but not before the read-only entity view.
> - Edits from analyzer offsets are a problem to solve. Signatures span
>   lines and have comments, generics and default values, so find-and-replace
>   edits break things. The parser already gives exact positions for every
>   method and parameter; edits should replace those ranges. Required for
>   every operation in section 3.
> - Hybrid mode is an optimization. Resolved analysis of the whole project
>   takes seconds at server start. Showing the fast syntax-only data first
>   avoids staring at a spinner. Nice, not required.
> - The drift watcher is a feature. It warns when an interface and its impl
>   no longer match, which the IDE would also report as a compile error.
>   Optional.


## 5. Ideas (Important Ideas)
nothing here will be implemented in the next run

- **Test Management**: an way to automatically track the tests a method has or create tests programatically,

> **Answer (Claude):** Worth noting first: smartpad has no app tests today (no
> `test/` folder, no mocktail/mockito). So this starts from zero, which
> makes generation more valuable than tracking at first.
>
> **Tracking:** scan `test/` and find which tests reference each method (text
> search first, resolved analysis later). Show it on each method card as a
> fourth health check: `impl ✓ · ds ✓ · tests 2`. Click to open the test in
> the IDE. Optionally run `flutter test --plain-name ...` for one method and
> show pass/fail (the server can already run commands). Coverage (`flutter
> test --coverage` + lcov) is a later step.
>
> **Generating:** the repository impl is the easy and valuable target,
> because the generated pattern is always the same. For each method, mock the
> datasource and write two tests:
> - datasource returns a value → `Result.success(value)`;
> - datasource throws → a failure `Result`.
>
> That's fully mechanical (needs `mocktail` as a dev dependency). Parameters
> need sample values: primitives are easy, models need a fake or a `TODO`,
> which fits macro over micro. Datasource impl tests (Dio/drift) are much more
> specific and are the place for templates or AI assist, not generation.
>
> **Keeping them in sync:** the change-once engine should treat tests as one
> more layer. Renaming a method renames it in the tests; adding a method
> generates its two tests; the watcher flags "method without tests".

---

## 6. Suggested ideas

nothing here will be implemented in the next run

- **Graph view**: repositories as nodes, controllers on one side, datasources
  on the other. Spot unused repositories (CacheRepository) or god-controllers
  (one controller using 8 repositories).
- **Dead code**: methods with 0 callers, datasource methods no repository
  calls.
- **Templates per method shape**: stream, paginated list, cache-then-network.
  Choosing one generates a smarter impl than plain forwarding.
- **Same idea for other layers**: use cases, controllers → pages, models ↔
  JSON factories. The "entity + arms + implementations" layout should be generic.
- **AI assist** (later): "implement this datasource method using Dio like the
  others in this folder".

---

## Possible order

not relevant right now

Updated after the answers above (the folder tree is dropped).

1. "Open in Android Studio" route in local_server, and buttons everywhere.
   Files tab shrinks to a "jump to class" search.
2. Entity view, read-only: three columns, callers via text search at first,
   plus the tests check on each method card.
3. Rename method across layers, tests included (the most common pain, and it
   proves the operation → plan → diff → apply pipeline).
4. Generate repository impl tests (mocktail, success + failure per method).
5. Convert params to class (and the reverse).
6. Resolved analysis for accurate callers and call-site rewrites.
7. Return type and parameter editing.
8. Operation queue, one commit per apply, drift warnings in the watcher.
9. Later: dependency closure view, then "extract repository to package", the
   first real steps toward portable repositories (Solid A–C in section 2).
