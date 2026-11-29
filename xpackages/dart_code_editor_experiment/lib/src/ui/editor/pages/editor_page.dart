import 'package:flutter/material.dart';

import '../components/editor_session_failure_component.dart';
import '../components/editor_status_bar.dart';
import '../components/editor_view.dart';
import '../controllers/editor_session_controller.dart';
import '../controllers/editor_session_store.dart';

/// Loads the editor session first; the editor only appears once it's ready.
class EditorPage extends StatefulWidget {
  const EditorPage({required this.sessionController, super.key});

  final EditorSessionController sessionController;

  @override
  State<EditorPage> createState() {
    return _EditorPageState();
  }
}

class _EditorPageState extends State<EditorPage> {
  EditorSessionController get sessionController => widget.sessionController;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback(_loadSession);
  }

  /// Loads only the first time; reopening an already loaded editor just shows it.
  void _loadSession(Duration _) {
    sessionController.init();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dart Code Editor')),
      body: SafeArea(
        child: ValueListenableBuilder(
          valueListenable: sessionController.store,
          builder: (context, value, child) => switch (value) {
            EditorSessionStoreSuccessState(:final controller) => EditorView(
              controller: controller,
            ),
            EditorSessionStoreFailureState() => EditorSessionFailureComponent(
              onRetry: sessionController.load,
            ),
            EditorSessionStoreInitialState() ||
            EditorSessionStoreLoadingState() => const Center(
              child: CircularProgressIndicator(),
            ),
          },
        ),
      ),
      bottomNavigationBar: ValueListenableBuilder(
        valueListenable: sessionController.editorStore,
        builder: (context, document, child) => EditorStatusBar(
          document: document,
        ),
      ),
    );
  }
}
