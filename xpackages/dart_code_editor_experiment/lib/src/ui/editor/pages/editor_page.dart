import 'package:flutter/material.dart';

import '../components/editor_settings_failure_component.dart';
import '../components/editor_status_bar.dart';
import '../components/editor_view.dart';
import '../controllers/editor_controller.dart';
import '../controllers/editor_settings_controller.dart';
import '../controllers/editor_settings_store.dart';
import '../controllers/editor_store.dart';

/// Loads the settings first; the editor (and its controller) only exists
/// once they're ready.
class EditorPage extends StatefulWidget {
  const EditorPage({
    required this.store,
    required this.settingsController,
    super.key,
  });

  final EditorStore store;
  final EditorSettingsController settingsController;

  @override
  State<EditorPage> createState() {
    return _EditorPageState();
  }
}

class _EditorPageState extends State<EditorPage> {
  EditorStore get store => widget.store;

  EditorSettingsController get settingsController => widget.settingsController;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback(_loadSettings);
  }

  void _loadSettings(Duration _) {
    settingsController.init();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dart Code Editor')),
      body: SafeArea(
        child: ValueListenableBuilder(
          valueListenable: settingsController.store,
          builder: (context, value, child) => switch (value) {
            EditorSettingsStoreSuccessState(:final settings) => EditorView(
              controller: EditorController(
                store: store,
                settings: settings,
              ),
            ),
            EditorSettingsStoreFailureState() => EditorSettingsFailureComponent(
              onRetry: settingsController.loadSettings,
            ),
            _ => const Center(child: CircularProgressIndicator()),
          },
        ),
      ),
      bottomNavigationBar: ValueListenableBuilder(
        valueListenable: store,
        builder: (context, document, child) => EditorStatusBar(
          document: document,
        ),
      ),
    );
  }
}
