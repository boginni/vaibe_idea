import 'package:flutter/material.dart';

import 'app_state.dart';
import 'pages/console_page.dart';
import 'pages/icons_page.dart';
import 'pages/overview_page.dart';
import 'pages/package_id_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.state});

  final AppState state;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;
  late final _server = TextEditingController(text: widget.state.api.baseUrl);
  final _project = TextEditingController();

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    state.addListener(_syncProjectField);
  }

  @override
  void dispose() {
    state.removeListener(_syncProjectField);
    _server.dispose();
    _project.dispose();
    super.dispose();
  }

  void _syncProjectField() {
    final root = state.projectRoot;
    if (root != null && _project.text.isEmpty) _project.text = root;
  }

  static const _destinations = [
    (Icons.dashboard_outlined, Icons.dashboard, 'Overview'),
    (Icons.badge_outlined, Icons.badge, 'Package ID'),
    (Icons.image_outlined, Icons.image, 'Icons'),
    (Icons.terminal_outlined, Icons.terminal, 'Console'),
  ];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final wide = MediaQuery.sizeOf(context).width >= 760;
        final body = Column(
          children: [
            _ConnectionBar(state: state, server: _server, project: _project),
            if (state.busy) const LinearProgressIndicator(minHeight: 2) else const SizedBox(height: 2),
            if (state.error != null) _ErrorBanner(message: state.error!),
            Expanded(child: _page()),
          ],
        );
        return Scaffold(
          appBar: AppBar(
            title: const Text('App Identity Manager'),
            actions: [
              IconButton(
                tooltip: 'Reload project',
                onPressed: state.projectRoot == null || state.busy ? null : state.refresh,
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
                        NavigationRailDestination(
                            icon: Icon(icon), selectedIcon: Icon(selected), label: Text(label)),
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
                      NavigationDestination(
                          icon: Icon(icon), selectedIcon: Icon(selected), label: label),
                  ],
                ),
        );
      },
    );
  }

  Widget _page() {
    if (!state.connected) {
      return const _Placeholder(
        icon: Icons.cloud_off,
        title: 'Not connected',
        body: 'Start xpackages/local_server, then press Connect:\n\n'
            'cd xpackages/local_server\n'
            'dart run bin/server.dart --project /path/to/flutter/app',
      );
    }
    if (state.project == null) {
      return const _Placeholder(
        icon: Icons.folder_open,
        title: 'No project loaded',
        body: 'Type the absolute path of a Flutter app and press Open.',
      );
    }
    return switch (_tab) {
      0 => OverviewPage(state: state),
      1 => PackageIdPage(state: state),
      2 => IconsPage(state: state),
      _ => ConsolePage(state: state),
    };
  }
}

class _ConnectionBar extends StatelessWidget {
  const _ConnectionBar({required this.state, required this.server, required this.project});

  final AppState state;
  final TextEditingController server;
  final TextEditingController project;

  @override
  Widget build(BuildContext context) {
    final serverField = SizedBox(
      width: 240,
      child: TextField(
        controller: server,
        decoration: InputDecoration(
          labelText: 'Server',
          prefixIcon: Icon(Icons.circle,
              size: 12, color: state.connected ? Colors.green : Theme.of(context).colorScheme.error),
        ),
        onSubmitted: (_) => state.connect(server.text, root: project.text),
      ),
    );
    final projectField = TextField(
      controller: project,
      decoration: const InputDecoration(
        labelText: 'Flutter project (absolute path on the server machine)',
        prefixIcon: Icon(Icons.folder_outlined),
      ),
      onSubmitted: (v) => state.connected ? state.openProject(v) : state.connect(server.text, root: v),
    );
    final buttons = [
      OutlinedButton(
        onPressed: state.busy ? null : () => state.connect(server.text, root: project.text),
        child: const Text('Connect'),
      ),
      FilledButton.tonal(
        onPressed: state.busy || !state.connected ? null : () => state.openProject(project.text),
        child: const Text('Open'),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: LayoutBuilder(builder: (context, c) {
        if (c.maxWidth < 700) {
          return Column(children: [
            Row(children: [Expanded(child: serverField), const SizedBox(width: 8), ...buttons.take(1)]),
            const SizedBox(height: 8),
            Row(children: [Expanded(child: projectField), const SizedBox(width: 8), buttons.last]),
          ]);
        }
        return Row(children: [
          serverField,
          const SizedBox(width: 8),
          Expanded(child: projectField),
          const SizedBox(width: 8),
          ...buttons.expand((b) => [b, const SizedBox(width: 8)]),
        ]);
      }),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.errorContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: SelectableText(message, style: TextStyle(color: scheme.onErrorContainer)),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 48),
          const SizedBox(height: 12),
          Text(title, style: t.titleLarge),
          const SizedBox(height: 8),
          SelectableText(body, textAlign: TextAlign.center, style: t.bodyMedium),
        ]),
      ),
    );
  }
}
