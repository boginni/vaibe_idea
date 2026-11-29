import 'package:flutter/material.dart';

import '../controllers/editor_document.dart';

/// "Ln 3, Col 7 • 12 lines"
class EditorStatusBar extends StatelessWidget {
  const EditorStatusBar({required this.document, super.key});

  final EditorDocument document;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final CaretPosition(:line, :column) = document.caret;
    return ColoredBox(
      color: theme.colorScheme.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Text(
            'Ln ${line + 1}, Col ${column + 1}  •  ${document.lineCount} lines',
            style: theme.textTheme.labelSmall,
          ),
        ),
      ),
    );
  }
}
