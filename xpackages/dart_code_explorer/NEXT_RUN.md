# Next run: dart_code_explorer

What we plan to build next, taken from BRAINSTORM.md. The reasoning and the
ideas left out stay there. Edit freely: reorder, cut, or mark items.

Guiding rule: macro over micro. The tool changes the shape of the code across
layers. The result may not compile yet; fixing that is done in the IDE.


## 1. Open in Android Studio

- New server route: POST /api/open-in-ide with path and line.
- Runs `android-studio --line <n> <file>`, which opens the file in the
  window that already has the project (no new window, no plugin).
- The command is configurable (for example `code -g file:line` for VS Code).
- Fallback if the launcher misbehaves: JetBrains' built-in server at
  http://localhost:63342/api/file/<path>:<line>.
- An "open" button wherever a file or line appears: callers, implementations,
  method cards, plan diffs.


## 2. File view, decoupled

- Kept, but as its own feature that doesn't depend on the architecture
  features (and they don't depend on it).
- Read-only in this run: folder tree, open a file, show it with
  highlighting. No editing or saving.
- Goal later: explore how far it can go, up to a file editor (see LATER.md).


## 3. Repository index

The data every other feature uses. For each repository:

- its methods (name, return type, parameters, position in the file);
- its implementations: repository impl, datasource, every datasource impl;
- who uses it, grouped by class and method (text search for now).


## 4. Entity view (read-only first)

One screen per repository, three columns:

- Left: who uses it. Selecting a method shows only that method's callers.
- Center: the methods as cards, with usage count and whether each layer has
  the method.
- Right: implementation tree, a picker when there are several datasource
  impls, and the selected method's body in each layer.
- Flag impls that do more than forward the call.

Editing in the cards comes with section 6.


## 5. Dependency view

- For one repository, list everything it depends on: models, Result, Dio
  and database setup, other repositories, config, pub packages.
- Read-only. Useful for reviews and refactors, and the base for extracting
  to a package later.


## 6. Cross-layer operations

Each edit in the entity view becomes a plan (one change per file), previewed
as diffs, then applied. Same flow as the current scaffold dialog.

Operations:

- rename method
- change return type (repository keeps Result<T>, datasource gets T)
- add method, delete method
- rename/move repository

Parameter operations (add, remove, rename, reorder, convert to a class) are
left for a later run, see LATER.md.

How each one reaches the datasource depends on the impl body:

- 1:1 forward (calls datasource.sameName): change both.
- calls a different name: show the link and ask.
- combines calls or adds logic: change the repository side only, mark as
  manual.

Requirements before it's safe (see section 8):

- Edits replace exact positions from the parser, never find-and-replace.
  Needed for every operation.
- Changing callers needs resolved analysis, since text search can't tell
  which class's getAll is called. Until it's ready, operations change the
  repository layers only and list the callers to fix by hand.

Optional: queue several operations into one preview and apply.


## 7. Experimental

- Extract repository to package: move a repository with its datasource and
  models into packages/<feature>, using the dependency view to know what
  moves.
- Tests move with the package. smartpad has no tests yet, so this only
  matters once Test Management exists.


## 8. Under the hood

- Resolved analysis (AnalysisContextCollection): knows exactly which
  getAll a caller uses. Replaces the text search for callers in the index
  and lets operations change call sites. Built once at server start, kept
  in memory, refreshed for changed files.
- Edits from parser offsets: replace exact source ranges, then dart format.
  Every operation uses this.
- Drift watcher: the existing watcher also warns when an interface and its
  impl or datasource no longer match, and offers to sync.


## Not in this run

Everything else is in LATER.md.


## Order

Index and resolved analysis come before the entity view, and the entity view
before operations. Sections 1, 2 and 5 are independent and can go anywhere.
The drift watcher can be last.
