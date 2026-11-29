/// Everything the editor can do from the keyboard.
///
/// This is only *what* can happen. Which keys trigger each action lives in
/// `EditorKeyBindingsEntity`, and *how* each action works lives in
/// `EditorController.perform`.
enum EditorAction {
  moveLeft,
  moveRight,
  moveUp,
  moveDown,
  moveLineStart,
  moveLineEnd,
  backspace,
  deleteForward,
  newline,
  insertTab,
}
