import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'editor_action.dart';

/// Which keys trigger which [EditorAction].
///
/// This is plain data, so it can be changed at runtime (e.g. from a settings
/// page) without touching the controller. An action can have several keys,
/// like Enter and the numpad Enter both inserting a newline.
///
/// A key is a [SingleActivator]: one key plus optional modifiers,
/// e.g. `SingleActivator(LogicalKeyboardKey.keyD, control: true)` for Ctrl+D.
class EditorKeyBindingsEntity {
  const EditorKeyBindingsEntity(this.bindings);

  static const defaults = EditorKeyBindingsEntity({
    EditorAction.moveLeft: [SingleActivator(LogicalKeyboardKey.arrowLeft)],
    EditorAction.moveRight: [SingleActivator(LogicalKeyboardKey.arrowRight)],
    EditorAction.moveUp: [SingleActivator(LogicalKeyboardKey.arrowUp)],
    EditorAction.moveDown: [SingleActivator(LogicalKeyboardKey.arrowDown)],
    EditorAction.moveLineStart: [SingleActivator(LogicalKeyboardKey.home)],
    EditorAction.moveLineEnd: [SingleActivator(LogicalKeyboardKey.end)],
    EditorAction.backspace: [SingleActivator(LogicalKeyboardKey.backspace)],
    EditorAction.deleteForward: [SingleActivator(LogicalKeyboardKey.delete)],
    EditorAction.newline: [
      SingleActivator(LogicalKeyboardKey.enter),
      SingleActivator(LogicalKeyboardKey.numpadEnter),
    ],
    EditorAction.insertTab: [SingleActivator(LogicalKeyboardKey.tab)],
  });

  final Map<EditorAction, List<SingleActivator>> bindings;

  /// The action bound to [event], or `null` when the key isn't bound.
  EditorAction? actionFor(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;

    for (final MapEntry(key: action, value: keys) in bindings.entries) {
      for (final key in keys) {
        if (key.accepts(event, keyboard)) {
          return action;
        }
      }
    }

    return null;
  }

  /// A copy where [action] is triggered by [keys] instead.
  EditorKeyBindingsEntity rebind(
    EditorAction action,
    List<SingleActivator> keys,
  ) {
    final updated = {...bindings};
    updated[action] = keys;

    return EditorKeyBindingsEntity(updated);
  }
}
