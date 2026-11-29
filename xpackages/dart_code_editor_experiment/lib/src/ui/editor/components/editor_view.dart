import 'package:flutter/material.dart';

import '../controllers/editor_controller.dart';
import 'editor_gutter.dart';
import 'editor_text_area.dart';

/// Lays out the editor:
///
/// ```text
/// ┌────────┬──────────────────────────┐  ↕ scrolls vertically
/// │ gutter │ text area  ⟷ (horizontal) │
/// └────────┴──────────────────────────┘
/// ```
class EditorView extends StatelessWidget {
  const EditorView({required this.controller, super.key});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final store = controller.store;

    return Focus(
      focusNode: store.focusNode,
      autofocus: true,
      onKeyEvent: controller.onKeyEvent,
      child: LayoutBuilder(
        builder: (context, viewport) => ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final contentHeight = store.metrics
                .contentSize(store.document)
                .height;
            final height = contentHeight > viewport.maxHeight
                ? contentHeight
                : viewport.maxHeight;

            return Scrollbar(
              controller: store.verticalScroll,
              child: SingleChildScrollView(
                controller: store.verticalScroll,
                child: SizedBox(
                  height: height,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      EditorGutter(store: store),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, area) => SingleChildScrollView(
                            controller: store.horizontalScroll,
                            scrollDirection: Axis.horizontal,
                            child: EditorTextArea(
                              store: store,
                              minSize: Size(area.maxWidth, height),
                              onTapDown: controller.onTapDown,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
