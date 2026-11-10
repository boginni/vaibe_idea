import 'package:flutter/material.dart';

import '../entity/entity_view.dart';
import '../state.dart';

/// Repository list + the entity view of the selected one.
class RepositoriesPage extends StatefulWidget {
  const RepositoriesPage({super.key, required this.state, this.selected, required this.onSelect});

  final ExplorerState state;
  final String? selected;
  final ValueChanged<String> onSelect;

  @override
  State<RepositoriesPage> createState() => _RepositoriesPageState();
}

class _RepositoriesPageState extends State<RepositoriesPage> {
  List<Map<String, Object?>>? _repos;
  final _filter = TextEditingController();

  ExplorerState get state => widget.state;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final res = await state.run(() => state.api.get('/architecture'));
    if (res != null && mounted) {
      setState(() => _repos = (res['repositories'] as List).cast<Map<String, Object?>>());
    }
  }

  @override
  Widget build(BuildContext context) {
    final repos = _repos;
    if (repos == null) return const Center(child: CircularProgressIndicator());
    final q = _filter.text.toLowerCase();
    final visible = repos.where((r) => '${r['name']}'.toLowerCase().contains(q)).toList();
    final selected = widget.selected;
    final wide = MediaQuery.sizeOf(context).width >= 1100;

    final list = Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: TextField(
          controller: _filter,
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Repository'),
          onChanged: (_) => setState(() {}),
        ),
      ),
      Expanded(
        child: ListView(children: [
          for (final r in visible)
            ListTile(
              dense: true,
              selected: r['name'] == selected,
              leading: Icon(r['complete'] == true ? Icons.verified_outlined : Icons.construction,
                  size: 18, color: r['complete'] == true ? Colors.green : Colors.orange),
              title: Text('${r['name']}'),
              onTap: () => widget.onSelect(r['name'] as String),
            ),
        ]),
      ),
    ]);

    final entity = selected == null
        ? const Center(child: Text('Pick a repository.'))
        : EntityView(
            key: ValueKey(selected),
            state: state,
            name: selected,
            member: Uri.base.queryParameters['repository'] == selected ? Uri.base.queryParameters['member'] : null,
            onRenamed: (name) async {
              await _load();
              widget.onSelect(name);
            },
          );

    if (!wide) {
      return Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: DropdownMenu<String>(
            key: ValueKey(selected),
            initialSelection: selected,
            expandedInsets: EdgeInsets.zero,
            hintText: 'Repository',
            enableFilter: true,
            requestFocusOnTap: true,
            dropdownMenuEntries: [for (final r in repos) DropdownMenuEntry(value: r['name'] as String, label: '${r['name']}')],
            onSelected: (v) => v == null ? null : widget.onSelect(v),
          ),
        ),
        Expanded(child: entity),
      ]);
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(width: 240, child: list),
      const VerticalDivider(width: 1),
      Expanded(child: entity),
    ]);
  }
}
