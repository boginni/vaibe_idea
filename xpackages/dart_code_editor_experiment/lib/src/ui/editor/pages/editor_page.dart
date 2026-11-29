import 'package:flutter/material.dart';

import '../components/editor_status_bar.dart';
import '../components/editor_view.dart';
import '../controllers/editor_controller.dart';

class EditorPage extends StatefulWidget {
  const EditorPage({required this.controller, super.key});

  final EditorController controller;

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dart Code Editor')),
      body: SafeArea(child: EditorView(controller: controller)),
      bottomNavigationBar: ValueListenableBuilder(
        valueListenable: controller.store,
        builder: (context, document, _) => EditorStatusBar(document: document),
      ),
    );
  }
}
