# dart_code_editor (experimental)

A Dart code editor in Flutter: real colors, completion with auto-import,
hover docs, Ctrl+click to go to definition, live errors, format and save.
The smarts come from the **Dart analysis server** (`dart language-server`, the
same engine Android Studio and VS Code use), run by
[`local_server`](../local_server)'s `dart-editor` module. Independent of
`dart_code_explorer`: it only uses that module and the server's core file
routes.

```bash
cd xpackages/dart_code_editor && flutter build web
cd ../local_server
dart run bin/server.dart --web-root ../dart_code_editor/build/web   # http://localhost:8787
# or: cd ../dart_code_editor && flutter run -d linux
```

Links: `?file=lib/main.dart&line=20` opens a file, `?server=http://localhost:8799`
points the web build at a server on another port.

> Save writes straight to disk (git is the undo button). Nothing is written
> until you save; unsaved text is only in the editor and the analysis server.

## Keys

| Keys | Does |
| --- | --- |
| typing, `.` or Ctrl+Space | completion; ↑/↓, Enter/Tab to accept, Esc to close |
| Ctrl+click, F12, Ctrl+B | go to definition (SDK and pub files open read-only) |
| Alt+← / Alt+→ | back / forward |
| mouse rest | type, docs and any problem under the mouse |
| Ctrl+S | save |
| Ctrl+Shift+F, Ctrl+Alt+L | format (`dart format`) |
| Ctrl+/ | comment / uncomment lines |
| Ctrl+D | duplicate line |
| Tab / Shift+Tab | indent / outdent (selection too) |
| Enter | keeps indentation, indents after `{ ( [` |
| `( [ {` | auto-closed; typing the closer steps over it |

Right-click also has Go to definition and Format.

## How it works

- **Colors** come in two layers: an instant syntax-only lexer (keywords,
  strings, comments), then the analyzer's semantic tokens (classes, methods,
  parameters, properties, statics in italic) a moment after you stop typing.
- **Every request sends the current text**, so completion, hover, definition
  and errors see unsaved edits. Results for older text are shifted around the
  edited range until fresh ones arrive.
- **Completion** is ranked by how well the typed prefix matches (exact,
  case-insensitive, camel humps like `SB` → `StreamBuilder`), then by Dart's
  relevance, then shorter names. Names from libraries you haven't imported yet
  show their import; accepting one adds it.
- **The editor** is a Flutter `TextField` with a controller that builds the
  colored spans, plus a gutter that paints only the visible line numbers,
  popups in the overlay, and its own key handling.

## Limits (it's an experiment)

- The analysis server starts when the editor connects. On a cold start,
  suggestions from libraries you haven't imported yet appear after about 10
  seconds; it also uses memory (often 1–2 GB on smartpad), on top of
  `dart-code`'s own analysis if you use the explorer too.
- Big files work but get slower: the whole text is re-laid-out on each
  keystroke (fine for a few thousand lines).
- No find/replace, multi-cursor, folding, rename or code actions (quick fixes)
  yet. The language server supports rename and code actions, so they're the
  natural next step.
- Undo is the `TextField`'s own; changes made by completion, format and
  auto-import are undone as separate steps.
- Closing the browser tab doesn't warn about unsaved files (closing an editor
  tab does).
- `fonts/` bundles Noto Sans Mono (SIL Open Font License, `fonts/OFL.txt`),
  since the web build has no system monospace font.
