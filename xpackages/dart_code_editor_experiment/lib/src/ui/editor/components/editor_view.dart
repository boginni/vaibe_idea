import 'package:flutter/material.dart';

import '../controllers/editor_controller.dart';
import 'editor_scroll_area.dart';

/// The editor's entry widget: receives keyboard focus and key events, and
/// rebuilds the scroll area whenever the document changes (its size depends
/// on the text).
///
/// The view stays mounted when the controller is replaced (e.g. after a reload):
/// its scroll views are tied to the store's scroll controllers, which can only
/// be attached to one scroll view at a time. So instead of rebuilding the
/// view, it just swaps which controller is attached.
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

  /// A reload brings a new controller: move the attachment over.
  @override
  void didUpdateWidget(EditorView oldWidget) {
    super.didUpdateWidget(oldWidget);

    final oldController = oldWidget.controller;

    if (oldController == controller) {
      return;
    }

    oldController.detach();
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
