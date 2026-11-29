import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../controllers/editor_controller.dart';
import '../controllers/editor_store.dart';
import 'editor_gutter.dart';
import 'editor_text_area.dart';

/// Lays out the gutter and the text area inside the scroll views:
///
/// ```text
/// ┌────────┬──────────────────────────┐  ↕ scrolls vertically
/// │ gutter │ text area  ⟷ (horizontal) │
/// └────────┴──────────────────────────┘
/// ```
class EditorScrollArea extends StatelessWidget {
  const EditorScrollArea({
    required this.controller,
    required this.state,
    required this.viewportHeight,
    super.key,
  });

  final EditorController controller;
  final EditorStoreSuccessState state;

  /// Height of the visible area. The content is never shorter than this, so
  /// taps below the last line still land on the text area.
  final double viewportHeight;

  void _onTapDown(Offset localPosition) {
    controller.onTapDown(state, localPosition);
  }

  @override
  Widget build(BuildContext context) {
    final store = controller.store;
    final document = state.document;
    final contentHeight = store.metrics.contentSize(document.value).height;
    final height = math.max(contentHeight, viewportHeight);

    return Scrollbar(
      controller: store.verticalScroll,
      child: SingleChildScrollView(
        controller: store.verticalScroll,
        child: SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EditorGutter(store: store, document: document),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, area) => SingleChildScrollView(
                    controller: store.horizontalScroll,
                    scrollDirection: Axis.horizontal,
                    child: EditorTextArea(
                      store: store,
                      document: document,
                      minSize: Size(area.maxWidth, height),
                      onTapDown: _onTapDown,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
