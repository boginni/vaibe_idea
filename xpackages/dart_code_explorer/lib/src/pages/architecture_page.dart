import 'package:flutter/material.dart';

import '../ide.dart';
import '../plan_dialog.dart';
import '../state.dart';
import '../widgets.dart';

/// Every repository interface and which layers are missing.
class ArchitecturePage extends StatefulWidget {
  const ArchitecturePage({super.key, required this.state, required this.onOpenRepository});

  final ExplorerState state;
  final ValueChanged<String> onOpenRepository;

  @override
  State<ArchitecturePage> createState() => _ArchitecturePageState();
}

class _ArchitecturePageState extends State<ArchitecturePage> {
  List<Map<String, Object?>>? _repos;
  bool _onlyIncomplete = false;

  ExplorerState get state => widget.state;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final res = await state.run(() => state.api.get('/architecture'));
    if (res != null && mounted) {
      setState(() => _repos = (res['repositories'] as List).cast<Map<String, Object?>>());
    }
  }

  Future<void> _scaffold(String repository) async {
    final plan = await state.run(() => state.api.post('/scaffold/preview', {'repository': repository}));
    if (plan == null || !mounted) return;
    await showPlan(
      context,
      state,
      title: 'Scaffold $repository',
      plan: plan,
      apply: () => state.api.post('/scaffold/apply', {'repository': repository}),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final repos = _repos;
    if (repos == null) return const Center(child: CircularProgressIndicator());
    final visible = _onlyIncomplete ? repos.where((r) => r['complete'] != true).toList() : repos;
    final incomplete = repos.where((r) => r['complete'] != true).length;
    final recipe = state.recipe ?? const {};
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(
          child: Text('${repos.length} repositories · $incomplete incomplete',
              style: Theme.of(context).textTheme.titleMedium),
        ),
        FilterChip(
          label: const Text('Only incomplete'),
          selected: _onlyIncomplete,
          onSelected: (v) => setState(() => _onlyIncomplete = v),
        ),
        const SizedBox(width: 8),
        IconButton(onPressed: _load, icon: const Icon(Icons.refresh), tooltip: 'Re-scan'),
      ]),
      const SizedBox(height: 4),
      Text(
        'Interfaces in ${recipe['repositoryDir']}, then impl in ${recipe['repositoryImplDir']}, then '
        'datasource in ${recipe['datasourceDir']} / ${recipe['datasourceImplDir']}, then '
        'registered in ${recipe['diFile']}'
        '${recipe['overridden'] == true ? '  (from ${recipe['configPath']})' : ''}',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 12),
      for (final r in visible)
        _RepositoryCard(state: state, repo: r, onScaffold: _scaffold, onOpen: widget.onOpenRepository),
    ]);
  }
}

class _RepositoryCard extends StatelessWidget {
  const _RepositoryCard({required this.state, required this.repo, required this.onScaffold, required this.onOpen});

  final ExplorerState state;
  final Map<String, Object?> repo;
  final void Function(String) onScaffold;
  final ValueChanged<String> onOpen;

  List<String> _list(String key) => (repo[key] as List).cast<String>();

  @override
  Widget build(BuildContext context) {
    final complete = repo['complete'] == true;
    final missing = {
      'impl': _list('missingInImpl'),
      'datasource': _list('missingInDatasource'),
      'datasource impl': _list('missingInDatasourceImpl'),
    }..removeWhere((_, v) => v.isEmpty);
    void open(String key) {
      final path = repo[key] as String?;
      if (path != null) state.openInIde(path);
    }

    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(complete ? Icons.verified_outlined : Icons.construction,
                color: complete ? Colors.green : Colors.orange, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: InkWell(
                onTap: () => onOpen(repo['name'] as String),
                child: Text('${repo['name']}', style: Theme.of(context).textTheme.titleSmall),
              ),
            ),
            IdeButton(state: state, path: repo['file'] as String),
            if (repo['syntaxErrors'] == true)
              const Padding(
                padding: EdgeInsets.only(right: 8),
                child: Text('syntax errors', style: TextStyle(color: Colors.red)),
              ),
            if (!complete)
              FilledButton.tonalIcon(
                onPressed: () => onScaffold(repo['name'] as String),
                icon: const Icon(Icons.auto_fix_high, size: 18),
                label: const Text('Scaffold'),
              ),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            StepChip(
              label: '${repo['impl'] ?? 'impl'}',
              ok: repo['impl'] != null,
              detail: repo['implFile'] as String?,
              onTap: () => open('implFile'),
            ),
            const Icon(Icons.arrow_forward, size: 14),
            StepChip(
              label: '${repo['datasource']}${repo['datasourceConcrete'] == true ? ' (concrete)' : ''}',
              ok: repo['datasourceFile'] != null,
              detail: repo['datasourceFile'] as String?,
              onTap: () => open('datasourceFile'),
            ),
            if (repo['datasourceConcrete'] != true) ...[
              const Icon(Icons.arrow_forward, size: 14),
              StepChip(
                label: '${repo['datasourceImpl'] ?? 'datasource impl'}',
                ok: repo['datasourceImpl'] != null,
                detail: repo['datasourceImplFile'] as String?,
                onTap: () => open('datasourceImplFile'),
              ),
            ],
            const SizedBox(width: 8),
            StepChip(
              label: 'DI: repository',
              ok: _list('repositoryRegisteredIn').isNotEmpty,
              detail: _list('repositoryRegisteredIn').join(', '),
            ),
            StepChip(
              label: 'DI: datasource',
              ok: _list('datasourceRegisteredIn').isNotEmpty,
              detail: _list('datasourceRegisteredIn').join(', '),
            ),
          ]),
          for (final MapEntry(key: where, value: names) in missing.entries)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Missing in $where: ${names.join(', ')}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.orange.shade800)),
            ),
        ]),
      ),
    );
  }
}
