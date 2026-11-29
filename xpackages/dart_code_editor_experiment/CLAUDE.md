# Dart Code Editor Experiment

A code editor built from scratch in Flutter, without `TextField`.

## Code style

Readability first. Follow these in every Dart file:

1. **Early returns.** Handle the exit cases first with guard clauses, then
   write the main path without nesting.
2. **No arrow functions.** Use block bodies `{ ... return ...; }` for methods,
   getters except simple reference (int get x => obj.x), and callbacks/closures.
3. **No `!` negation.** Write conditions the assertive way:
   - name things positively (`isEmpty`, `isCollapsed`, `isAtStart`) and use them
     directly;
   - when a check really is "not X", compare explicitly: `if (x == false)`;
   - avoid the null-assertion `value!` too; use `?? fallback` or a null check.
4. **Breathing room.** Separate the steps inside a function with blank lines
   (gather values → guard → do the work → return).
5. **No functions that return widgets** (`Widget _buildX()`). When a piece of
   UI deserves a name, make it a real widget class — it can be tested and
   reused. Builder callbacks (`builder: (context, value, child) => ...`) may
   use `=>` to return a widget directly; for multiple states use a switch
   expression:

   ```dart
   builder: (context, value, child) => switch (value) {
     final EditorStoreSuccessState state => EditorView(
       controller: controller,
       state: state,
     ),
     EditorStoreFailureState() => EditorFailureComponent(
       onRetry: controller.load,
     ),
     EditorStoreInitialState() ||
     EditorStoreLoadingState() => const Center(
       child: CircularProgressIndicator(),
     ),
   },
   ```
6. **No default parameter values** (`{String text = ''}`, `this.x = y`). Make
   the parameter `required` and pass the value explicitly at the call site.
   Don't invent fallback values for data that isn't loaded yet either: build
   the thing that needs it only once it exists.
7. **State names.** Store states are `Initial`, `Loading`, `Failure` and
   `Success` (plus feature-specific ones like `Empty`) — never `Ready`.
   Put the loaded data directly on the `Success` state rather than wrapping
   it in an extra class.

## Structure

Features follow page / store / controller / components:

- `pages/` — the screen; only wires lifecycle (`attach` / `detach`).
- `controllers/*_store.dart` — state only (`ChangeNotifier` + `ValueListenable`).
- `controllers/*_controller.dart` — all logic. A controller's only fields are
  its store and its repositories — nothing else (no settings, no loaded data,
  no timers). Methods that need loaded data take the `Success` state as a
  parameter, passed in by the widgets that only exist in that state — so it
  can't be called before loading, by construction. Never look the state up
  and throw/return when it isn't `Success`.
- `components/` — small, mostly stateless widgets.
