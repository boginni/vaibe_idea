import 'package:flutter/material.dart';
import 'package:local_server_client/local_server_client.dart';

import 'feature_draft.dart';
import 'feature_form.dart';
import 'generator_view.dart';
import 'setup_api.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.serverUrl, this.project});

  final String serverUrl;
  final String? project;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final api = SetupApi(LocalServerClient(widget.serverUrl));
  ProjectInfo? _info;
  String? _error;

  final _feature = FeatureDraft();
  final _app = _AppDraft();
  late final _appChanges = Listenable.merge([_app, _app.home]);

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    try {
      final info = await api.client.info();
      info.requireModule(moduleName);
      api.client.project = widget.project ?? info.defaultProject;
      await _reload();
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  Future<void> _reload() async {
    final info = await api.project();
    if (!mounted) return;
    setState(() {
      _info = info;
      _error = null;
      if (!info.groups.any((g) => g.id == _feature.group)) _feature.group = info.groups.firstOrNull?.id ?? 'core';
      _feature.useGeneric = info.hasGenericPages;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = _info;
    final project = api.client.project?.split('/').where((s) => s.isNotEmpty).lastOrNull;
    return DefaultTabController(
      length: 2,
      initialIndex: info != null && !info.hasCore ? 1 : 0,
      key: ValueKey(info?.hasCore),
      child: Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: Row(
                children: [
                  Icon(Icons.architecture, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Text('App Setup', style: theme.textTheme.titleMedium),
                  const SizedBox(width: 12),
                  if (project != null)
                    Tooltip(
                      message: api.client.project!,
                      child: Chip(label: Text(project), visualDensity: VisualDensity.compact),
                    ),
                  const SizedBox(width: 8),
                  if (info != null)
                    for (final MapEntry(:key, :value) in info.packages.entries)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Tooltip(
                          message: value ? '$key is in pubspec.yaml' : '$key is not in pubspec.yaml yet',
                          child: Chip(
                            visualDensity: VisualDensity.compact,
                            avatar: Icon(
                              value ? Icons.check_circle_outline : Icons.error_outline,
                              size: 16,
                              color: value ? Colors.green : Colors.amber,
                            ),
                            label: Text(key, style: const TextStyle(fontSize: 12)),
                          ),
                        ),
                      ),
                  const Spacer(),
                  const SizedBox(
                    width: 300,
                    child: TabBar(
                      tabs: [
                        Tab(text: 'New feature'),
                        Tab(text: 'App setup'),
                      ],
                    ),
                  ),
                  IconButton(tooltip: 'Rescan project', onPressed: _reload, icon: const Icon(Icons.refresh)),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: info == null
                  ? Center(
                      child: _error == null
                          ? const CircularProgressIndicator()
                          : Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text('$_error\n\nStart local_server, then reload this page.'),
                            ),
                    )
                  : TabBarView(
                      physics: const NeverScrollableScrollPhysics(),
                      children: [
                        info.hasCore
                            ? GeneratorView(
                                api: api,
                                app: false,
                                listenable: _feature,
                                spec: _feature.toJson,
                                createLabel: 'Create feature',
                                waitingFor: () => _feature.name.trim().isEmpty ? 'Type a name to see the files.' : null,
                                onCreated: (_) => _reload(),
                                form: FeatureForm(draft: _feature, api: api, project: info),
                              )
                            : const Center(
                                child: Text(
                                  'This project has no lib/src/presenter/core/core_routes.dart yet. Use App setup first.',
                                ),
                              ),
                        GeneratorView(
                          api: api,
                          app: true,
                          listenable: _appChanges,
                          spec: _app.toJson,
                          createLabel: 'Set up app',
                          waitingFor: () => _app.home.name.trim().isEmpty ? 'Name the home feature.' : null,
                          onCreated: (created) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                duration: const Duration(seconds: 8),
                                content: Text(
                                  ['Set up: wrote ${created.written.length} files.', ...created.notes].join(' '),
                                ),
                              ),
                            );
                            _reload();
                          },
                          blocked: info.hasCore,
                          warning: info.hasCore
                              ? 'This project is already set up (it has core_routes.dart); preview only.'
                              : null,
                          form: _AppForm(draft: _app, api: api, project: info),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppDraft extends ChangeNotifier {
  String title = 'My App';
  String seedColor = '#3F51B5';
  bool addDependencies = true;
  final home = FeatureDraft(name: 'Home')..useGeneric = true;

  void changed() => notifyListeners();

  Map<String, Object?> toJson() => {
    'title': title,
    'seedColor': seedColor,
    'addDependencies': addDependencies,
    'home': home.toJson(forApp: true),
  };
}

const _swatches = ['#3F51B5', '#00897B', '#6750A4', '#E65100', '#2E7D32', '#C62828', '#0277BD', '#37474F'];

class _AppForm extends StatelessWidget {
  const _AppForm({required this.draft, required this.api, required this.project});

  final _AppDraft draft;
  final SetupApi api;
  final ProjectInfo project;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card.outlined(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('App', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
                  const SizedBox(height: 4),
                  Text(
                    'Creates main.dart, the core (app widget, store and controller, CoreRoutes with '
                    'custom_go_router, CoreDependencies with get_it, theme, responsive builder, generic '
                    'state pages), Environment, the domain/data folders, and the home feature as the first route.',
                    style: TextStyle(color: theme.colorScheme.outline, fontSize: 12.5),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    initialValue: draft.title,
                    decoration: const InputDecoration(labelText: 'Title'),
                    onChanged: (v) => draft
                      ..title = v
                      ..changed(),
                  ),
                  const SizedBox(height: 12),
                  Text('Theme seed color', style: theme.textTheme.labelLarge),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final c in _swatches)
                        InkWell(
                          onTap: () => draft
                            ..seedColor = c
                            ..changed(),
                          customBorder: const CircleBorder(),
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: Color(int.parse('FF${c.substring(1)}', radix: 16)),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: draft.seedColor == c ? theme.colorScheme.onSurface : Colors.transparent,
                                width: 2.5,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: draft.addDependencies,
                    title: const Text('Add dependencies to pubspec.yaml'),
                    subtitle: const Text(
                      'go_router and get_it; custom_go_router too when packages/custom_go_router exists '
                      '(otherwise add it yourself)',
                    ),
                    onChanged: (v) => draft
                      ..addDependencies = v
                      ..changed(),
                  ),
                ],
              ),
            ),
          ),
          FeatureForm(draft: draft.home, api: api, project: project, forApp: true),
        ],
      ),
    );
  }
}
