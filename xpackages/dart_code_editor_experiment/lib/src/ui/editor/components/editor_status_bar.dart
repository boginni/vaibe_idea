import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../controllers/editor_document.dart';

/// "Ln 3, Col 7 • 12 lines" — updates as the document changes.
class EditorStatusBar extends StatelessWidget {
  const EditorStatusBar({required this.document, super.key});

  final ValueListenable<EditorDocument> document;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: document,
      builder: (context, value, child) => EditorStatusBarLabel(document: value),
    );
  }
}

class EditorStatusBarLabel extends StatelessWidget {
  const EditorStatusBarLabel({required this.document, super.key});

  final EditorDocument document;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final CaretPosition(:line, :column) = document.caret;
    final label =
        'Ln ${line + 1}, Col ${column + 1}  •  ${document.lineCount} lines';

    return ColoredBox(
      color: theme.colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Text(label, style: theme.textTheme.labelSmall),
        ),
      ),
    );
  }
}
