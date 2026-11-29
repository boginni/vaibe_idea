import 'package:flutter/material.dart';

/// The column on the left: a "+" button and one entry per tab, labelled by
/// its position (1, 2, 3...).
class ShellTabsColumn extends StatelessWidget {
  const ShellTabsColumn({
    required this.tabCount,
    required this.selectedIndex,
    required this.onAdd,
    required this.onSelect,
    required this.onRemove,
    super.key,
  });

  final int tabCount;
  final int selectedIndex;
  final VoidCallback onAdd;
  final ValueChanged<int> onSelect;
  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return ColoredBox(
      color: colors.surfaceContainer,
      child: SizedBox(
        width: 88,
        child: Column(
          children: [
            IconButton(
              tooltip: 'New tab',
              onPressed: onAdd,
              icon: const Icon(Icons.add),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                itemCount: tabCount,
                itemBuilder: (context, index) => ShellTabItem(
                  index: index,
                  isSelected: index == selectedIndex,
                  onSelect: onSelect,
                  onRemove: onRemove,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One tab: its number, and a button to close it.
class ShellTabItem extends StatelessWidget {
  const ShellTabItem({
    required this.index,
    required this.isSelected,
    required this.onSelect,
    required this.onRemove,
    super.key,
  });

  final int index;
  final bool isSelected;
  final ValueChanged<int> onSelect;
  final ValueChanged<int> onRemove;

  void _select() {
    onSelect(index);
  }

  void _remove() {
    onRemove(index);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final background = isSelected
        ? colors.primaryContainer
        : Colors.transparent;

    return Material(
      color: background,
      child: InkWell(
        onTap: _select,
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(
            children: [
              Expanded(child: Text('${index + 1}')),
              IconButton(
                tooltip: 'Close tab',
                iconSize: 16,
                onPressed: _remove,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
