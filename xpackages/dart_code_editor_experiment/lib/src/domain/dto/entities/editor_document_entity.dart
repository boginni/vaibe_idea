/// A saved document: its text and where the caret was left.
///
/// Plain values on purpose — the domain layer doesn't know about the UI's
/// `CaretPosition`.
class EditorDocumentEntity {
  const EditorDocumentEntity({
    required this.text,
    required this.caretLine,
    required this.caretColumn,
  });

  final String text;
  final int caretLine;
  final int caretColumn;
}
