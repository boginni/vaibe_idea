import 'package:flutter/material.dart';

import '../controllers/editor_controller.dart';
import '../controllers/editor_store.dart';
import 'editor_scroll_area.dart';

/// The editor's entry widget: receives keyboard focus and key events, and
/// rebuilds the scroll area whenever the document changes (its size depends
/// on the text).
///
/// It only exists once the editor is loaded, so it holds the success [state]
/// and hands it to the controller with every key press.
class EditorView extends StatefulWidget {
  const EditorView({
    required this.controller,
    required this.state,
    super.key,
  });

  final EditorController controller;
  final EditorStoreSuccessState state;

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

  @override
  void dispose() {
    controller.detach();

    super.dispose();
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    return controller.onKeyEvent(widget.state, event);
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: controller.store.focusNode,
      autofocus: true,
      onKeyEvent: _onKeyEvent,
      child: LayoutBuilder(
        builder: (context, viewport) => ListenableBuilder(
          listenable: widget.state.document,
          builder: (context, child) => EditorScrollArea(
            controller: controller,
            state: widget.state,
            viewportHeight: viewport.maxHeight,
          ),
        ),
      ),
    );
  }
}
