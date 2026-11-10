import 'package:flutter/material.dart';

import 'files/file_browser.dart';
import 'pages/architecture_page.dart';
import 'pages/new_repository_page.dart';
import 'pages/repositories_page.dart';
import 'pages/watch_page.dart';
import 'state.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.state});

  final ExplorerState state;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  // Deep links: ?tab=files|repositories|architecture|new|watch&repository=PdvRepository
  late int _tab = switch (Uri.base.queryParameters['tab']) {
    'files' => 0,
    'architecture' => 2,
    'new' => 3,
    'watch' => 4,
    _ => 1,
  };
  String? _repository = Uri.base.queryParameters['repository'];
  late final _server = TextEditingController(text: widget.state.client.baseUrl);
  final _project = TextEditingController();

  ExplorerState get state => widget.state;

  static const _destinations = [
    (Icons.folder_outlined, Icons.folder, 'Files'),
    (Icons.hub_outlined, Icons.hub, 'Repositories'),
    (Icons.account_tree_outlined, Icons.account_tree, 'Architecture'),
    (Icons.add_box_outlined, Icons.add_box, 'New repo'),
    (Icons.visibility_outlined, Icons.visibility, 'Watch'),
  ];

  @override
  void initState() {
    super.initState();
    state.addListener(_syncProject);
  }

  @override
  void dispose() {
    state.removeListener(_syncProject);
    _server.dispose();
    _project.dispose();
    super.dispose();
  }

  void _syncProject() {
    final root = state.projectRoot;
    if (root != null && _project.text.isEmpty) _project.text = root;
  }

  void _openRepository(String name) => setState(() {
        _repository = name;
        _tab = 1;
      });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final wide = MediaQuery.sizeOf(context).width >= 760;
        final body = Column(children: [
          _connectionBar(context),
          if (state.busy) const LinearProgressIndicator(minHeight: 2) else const SizedBox(height: 2),
          if (state.error != null)
            Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.errorContainer,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: SelectableText(state.error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
            ),
          Expanded(child: _page()),
        ]);
        return Scaffold(
          appBar: AppBar(
            title: const Text('Dart Code Explorer'),
            actions: [
              IconButton(
                tooltip: 'Re-index',
                onPressed: state.projectRoot == null || state.busy ? null : state.reindex,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          body: wide
              ? Row(children: [
                  NavigationRail(
                    selectedIndex: _tab,
                    labelType: NavigationRailLabelType.all,
                    onDestinationSelected: (i) => setState(() => _tab = i),
                    destinations: [
                      for (final (icon, selected, label) in _destinations)
                        NavigationRailDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: Text(label)),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: body),
                ])
              : body,
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: _tab,
                  onDestinationSelected: (i) => setState(() => _tab = i),
                  destinations: [
                    for (final (icon, selected, label) in _destinations)
                      NavigationDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: label),
                  ],
                ),
        );
      },
    );
  }

  Widget _page() {
    if (!state.connected || state.projectRoot == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: SelectableText(
            'Start xpackages/local_server, then press Connect:\n\n'
            'cd xpackages/local_server\n'
            'dart run bin/server.dart --project /path/to/flutter/app',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return switch (_tab) {
      0 => FileBrowser(key: ValueKey(state.projectRoot), client: state.client),
      1 => RepositoriesPage(
          key: ValueKey(state.projectRoot),
          state: state,
          selected: _repository,
          onSelect: _openRepository,
        ),
      2 => ArchitecturePage(state: state, onOpenRepository: _openRepository),
      3 => NewRepositoryPage(state: state, onCreated: _openRepository),
      _ => WatchPage(state: state, onOpenRepository: _openRepository),
    };
  }

  Widget _connectionBar(BuildContext context) {
    final server = SizedBox(
      width: 220,
      child: TextField(
        controller: _server,
        decoration: InputDecoration(
          labelText: 'Server',
          prefixIcon: Icon(Icons.circle,
              size: 12, color: state.connected ? Colors.green : Theme.of(context).colorScheme.error),
        ),
        onSubmitted: (_) => state.connect(_server.text, project: _project.text),
      ),
    );
    final project = TextField(
      controller: _project,
      decoration: const InputDecoration(labelText: 'Project (absolute path)', prefixIcon: Icon(Icons.folder_outlined)),
      onSubmitted: (v) => state.connected ? state.openProject(v) : state.connect(_server.text, project: v),
    );
    final connect = OutlinedButton(
      onPressed: state.busy ? null : () => state.connect(_server.text, project: _project.text),
      child: const Text('Connect'),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: LayoutBuilder(builder: (context, c) {
        if (c.maxWidth < 640) {
          return Column(children: [
            Row(children: [Expanded(child: server), const SizedBox(width: 8), connect]),
            const SizedBox(height: 8),
            project,
          ]);
        }
        return Row(children: [server, const SizedBox(width: 8), Expanded(child: project), const SizedBox(width: 8), connect]);
      }),
    );
  }
}
