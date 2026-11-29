import 'package:flutter/material.dart';

/// Shown when every tab has been closed.
class ShellNoTabsComponent extends StatelessWidget {
  const ShellNoTabsComponent({required this.onAdd, super.key});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: FilledButton.icon(
        onPressed: onAdd,
        icon: const Icon(Icons.add),
        label: const Text('New tab'),
      ),
    );
  }
}
