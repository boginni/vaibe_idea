import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../controllers/editor_controller.dart';
import '../controllers/editor_store.dart';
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

  EditorStore get store {
    return controller.store;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: store.focusNode,
      autofocus: true,
      onKeyEvent: controller.onKeyEvent,
      child: LayoutBuilder(builder: _buildViewport),
    );
  }

  /// Rebuilds whenever the document changes, because its size depends on it.
  Widget _buildViewport(BuildContext context, BoxConstraints viewport) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final contentHeight = store.metrics.contentSize(store.document).height;
        final height = math.max(contentHeight, viewport.maxHeight);

        return _buildScrollArea(height);
      },
    );
  }

  Widget _buildScrollArea(double height) {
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
                  builder: (context, area) {
                    return _buildTextArea(Size(area.maxWidth, height));
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTextArea(Size minSize) {
    return SingleChildScrollView(
      controller: store.horizontalScroll,
      scrollDirection: Axis.horizontal,
      child: EditorTextArea(
        store: store,
        minSize: minSize,
        onTapDown: controller.onTapDown,
      ),
    );
  }
}
