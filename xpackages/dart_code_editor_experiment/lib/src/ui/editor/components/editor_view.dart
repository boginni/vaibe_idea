import 'package:flutter/material.dart';

import '../controllers/editor_controller.dart';
import 'editor_scroll_area.dart';

/// The editor's entry widget: receives keyboard focus and key events, and
/// rebuilds the scroll area whenever the document changes (its size depends
/// on the text).
class EditorView extends StatelessWidget {
  const EditorView({required this.controller, super.key});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: controller.store.focusNode,
      autofocus: true,
      onKeyEvent: controller.onKeyEvent,
      child: LayoutBuilder(
        builder: (context, viewport) => ListenableBuilder(
          listenable: controller.store,
          builder: (context, child) => EditorScrollArea(
            controller: controller,
            viewportHeight: viewport.maxHeight,
          ),
        ),
      ),
    );
  }
}
