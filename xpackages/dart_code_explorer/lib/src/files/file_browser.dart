import 'dart:async';

import 'package:flutter/material.dart';
import 'package:local_server_client/local_server_client.dart';

import '../code_view.dart';

/// Read-only project file browser: folder tree, file search and a viewer.
///
/// Deliberately independent of the Dart architecture features: it only uses
/// local_server's core file routes, so it can grow on its own (toward an
/// editor, later) without touching them.
class FileBrowser extends StatefulWidget {
  const FileBrowser({super.key, required this.client});

  final LocalServerClient client;

  @override
  State<FileBrowser> createState() => _FileBrowserState();
}

class _Node {
  _Node(this.name, this.path, {required this.isDir, this.hidden = false, this.size});

  final String name;
  final String path;
  final bool isDir;
  final bool hidden;
  final int? size;
  List<_Node>? children;
  bool expanded = false;
  bool loading = false;
}

class _FileBrowserState extends State<FileBrowser> {
  final _root = _Node('', '', isDir: true);
  final _query = TextEditingController();
  Timer? _debounce;
  List<String>? _found;
  bool _showHidden = false;

  String? _openPath;
  Map<String, Object?>? _file;
  String? _error;

  LocalServerClient get client => widget.client;

  @override
  void initState() {
    super.initState();
    _expand(_root);
  }

  @override
  void didUpdateWidget(FileBrowser old) {
    super.didUpdateWidget(old);
    if (old.client.project != widget.client.project) {
      _root
        ..children = null
        ..expanded = false;
      _file = null;
      _openPath = null;
      _expand(_root);
    }
  }

  @override
  void dispose() {
    _query.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _guard(Future<void> Function() task) async {
    try {
      setState(() => _error = null);
      await task();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _expand(_Node node) => _guard(() async {
        if (node.children == null) {
          setState(() => node.loading = true);
          try {
            final res = await client.get('/api/tree', {'path': node.path});
            node.children = [
              for (final e in (res['entries'] as List).cast<Map>())
                _Node(e['name'] as String, e['path'] as String,
                    isDir: e['type'] == 'dir', hidden: e['hidden'] == true, size: e['size'] as int?),
            ];
          } finally {
            node.loading = false;
          }
        }
        setState(() => node.expanded = true);
      });

  Future<void> _open(String path) => _guard(() async {
        setState(() => _openPath = path);
        final res = await client.get('/api/read', {'path': path});
        if (mounted && _openPath == path) setState(() => _file = res);
      });

  void _search(String q) {
    _debounce?.cancel();
    if (q.trim().isEmpty) {
      setState(() => _found = null);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 250), () => _guard(() async {
          final res = await client.get('/api/find', {'query': q});
          if (mounted && _query.text == q) setState(() => _found = (res['files'] as List).cast<String>());
        }));
  }

  Future<void> _openInIde() => _guard(() async {
        await client.openInIde(_openPath!);
      });

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final side = _side(context);
    final viewer = _viewer(context);
    if (!wide) {
      if (_openPath == null) return side;
      return Column(children: [
        ListTile(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => setState(() {
              _openPath = null;
              _file = null;
            }),
          ),
          title: Text(_openPath!, overflow: TextOverflow.ellipsis),
        ),
        Expanded(child: viewer),
      ]);
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(width: 340, child: side),
      const VerticalDivider(width: 1),
      Expanded(child: viewer),
    ]);
  }

  Widget _side(BuildContext context) {
    final rows = <Widget>[];
    if (_found case final found?) {
      for (final path in found) {
        rows.add(ListTile(
          dense: true,
          selected: path == _openPath,
          leading: Icon(_fileIcon(path), size: 18),
          title: Text(path.split('/').last),
          subtitle: Text(path, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => _open(path),
        ));
      }
      if (found.isEmpty) rows.add(const ListTile(title: Text('No file matches.')));
    } else {
      void add(_Node node, int depth) {
        for (final child in node.children ?? const <_Node>[]) {
          if (child.hidden && !_showHidden) continue;
          rows.add(_row(child, depth));
          if (child.isDir && child.expanded) add(child, depth + 1);
        }
      }

      add(_root, 0);
    }
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: TextField(
          controller: _query,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: 'Find file by path',
            suffixIcon: _query.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      _query.clear();
                      _search('');
                    },
                  ),
          ),
          onChanged: _search,
        ),
      ),
      Row(children: [
        const SizedBox(width: 12),
        FilterChip(
          label: const Text('show hidden'),
          selected: _showHidden,
          onSelected: (v) => setState(() => _showHidden = v),
        ),
        const Spacer(),
        IconButton(
          tooltip: 'Collapse all',
          icon: const Icon(Icons.unfold_less),
          onPressed: () => setState(() {
            void collapse(_Node n) {
              for (final c in n.children ?? const <_Node>[]) {
                c.expanded = false;
                collapse(c);
              }
            }

            collapse(_root);
          }),
        ),
        IconButton(
          tooltip: 'Reload',
          icon: const Icon(Icons.refresh),
          onPressed: () {
            _root.children = null;
            _expand(_root);
          },
        ),
      ]),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ),
      Expanded(child: ListView(children: rows)),
    ]);
  }

  Widget _row(_Node node, int depth) {
    return InkWell(
      onTap: () {
        if (!node.isDir) {
          _open(node.path);
        } else if (node.expanded) {
          setState(() => node.expanded = false);
        } else {
          _expand(node);
        }
      },
      child: Container(
        color: node.path == _openPath ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.5) : null,
        padding: EdgeInsets.only(left: 8 + depth * 16.0, right: 8, top: 4, bottom: 4),
        child: Row(children: [
          SizedBox(
            width: 18,
            child: node.isDir
                ? node.loading
                    ? const SizedBox.square(dimension: 12, child: CircularProgressIndicator(strokeWidth: 1.5))
                    : Icon(node.expanded ? Icons.expand_more : Icons.chevron_right, size: 18)
                : null,
          ),
          const SizedBox(width: 4),
          Icon(node.isDir ? (node.expanded ? Icons.folder_open : Icons.folder) : _fileIcon(node.name), size: 18),
          const SizedBox(width: 6),
          Expanded(
            child: Text(node.name,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: node.hidden ? Theme.of(context).disabledColor : null)),
          ),
        ]),
      ),
    );
  }

  Widget _viewer(BuildContext context) {
    final path = _openPath;
    if (path == null) return const Center(child: Text('Pick a file on the left.'));
    final file = _file;
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(children: [
        Expanded(child: SelectableText(path, style: Theme.of(context).textTheme.titleSmall)),
        if (file != null) Text(_size(file['size'] as int), style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          onPressed: _openInIde,
          icon: const Icon(Icons.open_in_new, size: 16),
          label: const Text('Open in IDE'),
        ),
      ]),
    );
    Widget body;
    if (file == null || file['path'] != path) {
      body = const Center(child: CircularProgressIndicator());
    } else if (file['binary'] == true) {
      body = _isImage(path)
          ? Center(child: Image.network(client.fileUrl(path).toString()))
          : Center(child: Text(file['tooLarge'] == true ? 'Too large to show.' : 'Binary file.'));
    } else {
      body = CodeView(key: ValueKey(path), source: file['text'] as String, highlight: path.endsWith('.dart'));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      header,
      const Divider(height: 1),
      Expanded(child: body),
    ]);
  }
}

bool _isImage(String path) => RegExp(r'\.(png|jpe?g|gif|webp)$', caseSensitive: false).hasMatch(path);

IconData _fileIcon(String name) {
  if (name.endsWith('.dart')) return Icons.code;
  if (_isImage(name)) return Icons.image_outlined;
  if (RegExp(r'\.(ya?ml|json|xml|gradle|kts|plist)$').hasMatch(name)) return Icons.settings_outlined;
  if (name.endsWith('.md')) return Icons.article_outlined;
  return Icons.insert_drive_file_outlined;
}

String _size(int bytes) => bytes < 1024
    ? '$bytes B'
    : bytes < 1024 * 1024
        ? '${(bytes / 1024).toStringAsFixed(1)} KB'
        : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
