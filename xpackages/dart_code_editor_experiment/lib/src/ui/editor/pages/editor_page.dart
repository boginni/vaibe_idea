import 'package:flutter/material.dart';

import '../components/editor_failure_component.dart';
import '../components/editor_status_bar.dart';
import '../components/editor_view.dart';
import '../controllers/editor_controller.dart';
import '../controllers/editor_store.dart';

/// Loads the editor first; it only appears once everything it needs exists.
class EditorPage extends StatefulWidget {
  const EditorPage({required this.controller, super.key});

  final EditorController controller;

  @override
  State<EditorPage> createState() {
    return _EditorPageState();
  }
}

class _EditorPageState extends State<EditorPage> {
  EditorController get controller => widget.controller;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback(_load);
  }

  /// Loads only the first time; reopening an already loaded editor just shows it.
  void _load(Duration _) {
    controller.init();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dart Code Editor')),
      body: SafeArea(
        child: ValueListenableBuilder(
          valueListenable: controller.store,
          builder: (context, value, child) => switch (value) {
            final EditorStoreSuccessState state => EditorView(
              controller: controller,
              state: state,
            ),
            EditorStoreFailureState() => EditorFailureComponent(
              onRetry: controller.load,
            ),
            EditorStoreInitialState() || EditorStoreLoadingState() =>
              const Center(child: CircularProgressIndicator()),
          },
        ),
      ),
      bottomNavigationBar: ValueListenableBuilder(
        valueListenable: controller.store,
        builder: (context, value, child) => switch (value) {
          EditorStoreSuccessState(:final document) => EditorStatusBar(
            document: document,
          ),
          EditorStoreFailureState() ||
          EditorStoreInitialState() ||
          EditorStoreLoadingState() => const SizedBox.shrink(),
        },
      ),
    );
  }
}
