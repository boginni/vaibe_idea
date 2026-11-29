import 'package:flutter/material.dart';

import '../components/editor_settings_failure_component.dart';
import '../components/editor_status_bar.dart';
import '../components/editor_view.dart';
import '../controllers/editor_controller.dart';
import '../controllers/editor_document.dart';
import '../controllers/editor_settings_controller.dart';
import '../controllers/editor_settings_store.dart';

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

  EditorSettingsController get settingsController =>
      controller.settingsController;

  @override
  void initState() {
    super.initState();

    controller.attach();

    WidgetsBinding.instance.addPostFrameCallback(_loadSettings);
  }

  void _loadSettings(Duration _) {
    settingsController.init();
  }

  @override
  void dispose() {
    controller.detach();

    super.dispose();
  }

  Widget _buildStatusBar(
    BuildContext context,
    EditorDocument document,
    Widget? child,
  ) {
    return EditorStatusBar(document: document);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dart Code Editor')),
      body: SafeArea(
        child: ValueListenableBuilder(
          valueListenable: settingsController.store,
          builder: (context, value, child) => switch (value) {
            EditorSettingsStoreSuccessState() => EditorView(
              controller: controller,
            ),
            EditorSettingsStoreFailureState() => EditorSettingsFailureComponent(
              onRetry: settingsController.loadSettings,
            ),
            _ => const Center(child: CircularProgressIndicator()),
          },
        ),
      ),
      bottomNavigationBar: ValueListenableBuilder(
        valueListenable: controller.store,
        builder: _buildStatusBar,
      ),
    );
  }
}
