import 'dart:async';

import 'package:flutter/material.dart';

import 'workspace.dart';

/// Find-by-name plus a lazy folder tree (local_server's core file routes).
class FilePanel extends StatefulWidget {
  const FilePanel({super.key, required this.workspace});

  final Workspace workspace;

  @override
  State<FilePanel> createState() => _FilePanelState();
}

class _FilePanelState extends State<FilePanel> {
  final _query = TextEditingController();
  Timer? _debounce;
  List<String>? _found;

  final _children = <String, List<Map<String, Object?>>>{};
  final _expanded = <String>{'', 'lib'};

  Workspace get ws => widget.workspace;

  @override
  void initState() {
    super.initState();
    _load('');
    _load('lib');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<void> _load(String path) async {
    try {
      final res = await ws.api.tree(path);
      final entries = [
        for (final e in res['entries'] as List)
          if ((e as Map)['hidden'] != true) e.cast<String, Object?>(),
      ];
      if (mounted) setState(() => _children[path] = entries);
    } catch (e) {
      ws.report(e);
    }
  }

  void _search(String q) {
    _debounce?.cancel();
    if (q.trim().isEmpty) {
      setState(() => _found = null);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 200), () async {
      try {
        final files = await ws.api.find(q.trim());
        // Dart files first: that's what the editor is for.
        files.sort((a, b) => (a.endsWith('.dart') ? 0 : 1) - (b.endsWith('.dart') ? 0 : 1));
        if (mounted) setState(() => _found = files);
      } catch (e) {
        ws.report(e);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 13);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: TextField(
            controller: _query,
            onChanged: _search,
            onSubmitted: (_) {
              if (_found case [final first, ...]) ws.open(first);
            },
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search, size: 18),
              hintText: 'Find file',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        Expanded(
          child: _found != null
              ? ListView(
                  children: [
                    for (final f in _found!)
                      ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        title: Text(f.split('/').last, style: t),
                        subtitle: Text(
                          f,
                          style: Theme.of(context).textTheme.bodySmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                        selected: ws.active?.path == f,
                        onTap: () => ws.open(f),
                      ),
                  ],
                )
              : ListView(children: _tree('', 0, t)),
        ),
      ],
    );
  }

  List<Widget> _tree(String path, int depth, TextStyle? t) {
    final entries = _children[path];
    if (entries == null) {
      return [const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator())];
    }
    return [
      for (final e in entries) ...[
        InkWell(
          onTap: () {
            final p = e['path'] as String;
            if (e['type'] == 'dir') {
              setState(() => _expanded.contains(p) ? _expanded.remove(p) : _expanded.add(p));
              if (!_children.containsKey(p)) _load(p);
            } else {
              ws.open(p);
            }
          },
          child: Container(
            color: ws.active?.path == e['path'] ? Theme.of(context).colorScheme.secondaryContainer : null,
            padding: EdgeInsets.only(left: 8.0 + depth * 14, top: 3, bottom: 3, right: 8),
            child: Row(
              children: [
                Icon(
                  e['type'] == 'dir'
                      ? (_expanded.contains(e['path']) ? Icons.folder_open : Icons.folder)
                      : ('${e['name']}'.endsWith('.dart') ? Icons.code : Icons.description_outlined),
                  size: 16,
                  color: e['type'] == 'dir' ? Colors.amber.shade700 : null,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('${e['name']}', style: t, overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          ),
        ),
        if (e['type'] == 'dir' && _expanded.contains(e['path'])) ..._tree(e['path'] as String, depth + 1, t),
      ],
    ];
  }
}
