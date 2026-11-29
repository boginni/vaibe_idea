import 'package:flutter/material.dart';

import '../editor/controllers/editor_controller.dart';
import '../editor/pages/editor_page.dart';
import 'components/shell_no_tabs_component.dart';
import 'components/shell_tabs_column.dart';
import 'controller/shell_controller.dart';
import 'controller/shell_store.dart';

class ShellPage extends StatefulWidget {
  const ShellPage({
    required this.controller,
    super.key,
  });

  final ShellController controller;

  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends State<ShellPage> {
  ShellController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (timeStamp) {
        init();
      },
    );
  }

  Future<void> init() async {
    await Future.delayed(
      const .new(milliseconds: 250),
    );

    widget.controller.store.state = const ShellSuccessState();
  }

  @override
  Widget build(BuildContext context) {
    final store = controller.store;

    return Scaffold(
      body: ListenableBuilder(
        listenable: store,
        builder: (context, child) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ShellTabsColumn(
              tabCount: store.tabs.length,
              selectedIndex: store.selectedIndex,
              onAdd: controller.addTab,
              onSelect: controller.selectTab,
              onRemove: controller.removeTab,
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: switch (store.selectedTab) {
                final EditorController tab => EditorPage(
                  key: ObjectKey(tab),
                  controller: tab,
                ),
                null => ShellNoTabsComponent(onAdd: controller.addTab),
              },
            ),
          ],
        ),
      ),
    );
  }
}
