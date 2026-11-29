import 'package:flutter/material.dart';

import '../controllers/editor_controller.dart';
import 'editor_scroll_area.dart';

/// The editor's entry widget: receives keyboard focus and key events, and
/// rebuilds the scroll area whenever the document changes (its size depends
/// on the text).
///
/// It lives exactly as long as its [controller], so it is the one that
/// attaches and detaches it.
class EditorView extends StatefulWidget {
  const EditorView({required this.controller, super.key});

  final EditorController controller;

  @override
  State<EditorView> createState() {
    return _EditorViewState();
  }
}

class _EditorViewState extends State<EditorView> {
  EditorController get controller => widget.controller;

  @override
  void initState() {
    super.initState();

    controller.attach();
  }

  /// New settings → new controller: swap which one listens to the focus.
  @override
  void didUpdateWidget(EditorView oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.controller == controller) {
      return;
    }

    oldWidget.controller.detach();
    controller.attach();
  }

  @override
  void dispose() {
    controller.detach();

    super.dispose();
  }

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
