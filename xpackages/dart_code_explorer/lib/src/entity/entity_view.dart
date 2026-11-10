import 'package:flutter/material.dart';

import '../code_view.dart';
import '../ide.dart';
import '../plan_dialog.dart';
import '../state.dart';
import 'dependencies_dialog.dart';
import 'operation_dialogs.dart';

typedef Json = Map<String, Object?>;

List<Json> _list(Object? v) => (v as List? ?? const []).cast<Json>();

/// One repository as a "heart": who uses it (left), its methods (center) and
/// its implementations (right).
class EntityView extends StatefulWidget {
  const EntityView({super.key, required this.state, required this.name, required this.onRenamed, this.member});

  final ExplorerState state;
  final String name;

  /// Method selected at start (deep link `?member=`).
  final String? member;
  final ValueChanged<String> onRenamed;

  @override
  State<EntityView> createState() => _EntityViewState();
}

class _EntityViewState extends State<EntityView> {
  Json? _entity;
  String? _error;
  late String? _member = widget.member;

  /// Index into datasourceImpls shown on the right.
  int _dsImpl = 0;

  /// Index into impls shown on the right.
  int _impl = 0;

  ExplorerState get state => widget.state;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final e = await state.api.get('/entity', {'name': widget.name});
      if (!mounted) return;
      setState(() {
        _entity = e;
        final names = _list(e['members']).map((m) => m['key']);
        if (!names.contains(_member)) _member = null;
        if (_dsImpl >= _list(e['datasourceImpls']).length) _dsImpl = 0;
        if (_impl >= _list(e['impls']).length) _impl = 0;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Json? get _selected => _list(_entity?['members']).where((m) => m['key'] == _member).firstOrNull;

  /// Previews [body] as a plan; applies on confirmation and reloads.
  Future<void> _operation(String title, Json body, {String? renamedTo}) async {
    final request = {'repository': widget.name, ...body};
    final plan = await state.run(() => state.api.post('/operation', request));
    if (plan == null || !mounted) return;
    final applied = await showPlan(context, state,
        title: title, plan: plan, apply: () => state.api.post('/operation', {...request, 'apply': true}));
    if (!applied || !mounted) return;
    if (renamedTo != null) {
      widget.onRenamed(renamedTo);
    } else {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = _entity;
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SelectableText(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _load, child: const Text('Retry')),
          ]),
        ),
      );
    }
    if (e == null) {
      return const Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Analyzing the project…'),
          Text('The first time takes about 20 seconds; after that only changed files are re-analyzed.'),
        ]),
      );
    }
    final wide = MediaQuery.sizeOf(context).width >= 1300;
    final consumers = _ConsumersColumn(state: state, entity: e, member: _member);
    final members = _MembersColumn(
      state: state,
      entity: e,
      selected: _member,
      onSelect: (k) => setState(() => _member = _member == k ? null : k),
      onOperation: _operation,
    );
    final impls = _ImplementationsColumn(
      state: state,
      entity: e,
      member: _selected,
      impl: _impl,
      dsImpl: _dsImpl,
      onImpl: (i) => setState(() => _impl = i),
      onDsImpl: (i) => setState(() => _dsImpl = i),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _header(context, e),
      const Divider(height: 1),
      Expanded(
        child: wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(width: 300, child: consumers),
                const VerticalDivider(width: 1),
                Expanded(child: members),
                const VerticalDivider(width: 1),
                SizedBox(width: 480, child: impls),
              ])
            : DefaultTabController(
                length: 3,
                initialIndex: 1,
                child: Column(children: [
                  const TabBar(tabs: [Tab(text: 'Used by'), Tab(text: 'Methods'), Tab(text: 'Implementations')]),
                  Expanded(child: TabBarView(children: [consumers, members, impls])),
                ]),
              ),
      ),
    ]);
  }

  Widget _header(BuildContext context, Json e) {
    final t = Theme.of(context).textTheme;
    final drift = _list(e['drift']);
    final recipe = state.recipe ?? const {};
    final suffix = recipe['repositorySuffix'] as String? ?? 'Repository';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        IdeLink(
          state: state,
          path: e['file'] as String,
          line: e['line'] as int,
          child: Text(widget.name, style: t.titleLarge),
        ),
        Text('${_list(e['members']).length} methods · ${_list(e['consumers']).length} consumers', style: t.bodySmall),
        const SizedBox(width: 8),
        if (drift.isNotEmpty)
          FilledButton.tonalIcon(
            style: FilledButton.styleFrom(backgroundColor: Colors.orange.withValues(alpha: 0.2)),
            onPressed: () => _operation('Sync signatures', {'op': 'sync'}),
            icon: const Icon(Icons.sync_problem, size: 18),
            label: Text('Sync ${drift.length} drifted'),
          ),
        OutlinedButton.icon(
          onPressed: () async {
            final signature = await askAddMethod(context);
            if (signature != null) await _operation('Add method', {'op': 'addMethod', 'signature': signature});
          },
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Add method'),
        ),
        OutlinedButton.icon(
          onPressed: () async {
            final r = await askRenameRepository(context, widget.name, suffix,
                datasource: (e['datasource'] as Json?)?['name'] as String?);
            if (r == null) return;
            final base = r.name.replaceAll(RegExp('$suffix\$'), '');
            await _operation('Rename ${widget.name}', {
              'op': 'renameRepository',
              'newName': base,
              'renameDatasource': r.renameDatasource,
              if (r.folder.isNotEmpty) 'interfaceDir': r.folder,
            }, renamedTo: '$base$suffix');
          },
          icon: const Icon(Icons.drive_file_rename_outline, size: 18),
          label: const Text('Rename'),
        ),
        OutlinedButton.icon(
          onPressed: () => showDependencies(context, state, widget.name),
          icon: const Icon(Icons.hub_outlined, size: 18),
          label: const Text('Dependencies'),
        ),
        IconButton(tooltip: 'Reload', onPressed: _load, icon: const Icon(Icons.refresh)),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Left: consumers
// ---------------------------------------------------------------------------

class _ConsumersColumn extends StatelessWidget {
  const _ConsumersColumn({required this.state, required this.entity, required this.member});

  final ExplorerState state;
  final Json entity;
  final String? member;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final consumers = _list(entity['consumers']).where((c) {
      if (member == null) return true;
      return (c['calls'] as Map).containsKey(member);
    }).toList();
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 11.5);
    return ListView(padding: const EdgeInsets.all(12), children: [
      Text(member == null ? 'USED BY' : 'CALLS $member', style: t.labelMedium),
      const SizedBox(height: 4),
      Text(
        member == null
            ? 'Classes that use ${entity['name']}. Select a method to see who breaks if it changes.'
            : '${consumers.length} class(es)',
        style: t.bodySmall,
      ),
      const SizedBox(height: 8),
      if (consumers.isEmpty) Text('Nobody.', style: t.bodyMedium),
      for (final c in consumers)
        Card.outlined(
          margin: const EdgeInsets.only(bottom: 6),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${c['class']}', style: t.titleSmall)),
                if (c['path'] != null) IdeButton(state: state, path: c['path'] as String),
              ]),
              for (final MapEntry(key: name, value: calls) in (c['calls'] as Map).entries)
                if (member == null || name == member) ...[
                  Text('· $name  (${(calls as List).length} call${calls.length == 1 ? '' : 's'})', style: t.bodySmall),
                  if (member != null)
                    for (final call in calls.cast<Json>())
                      IdeLink(
                        state: state,
                        path: call['path'] as String,
                        line: call['line'] as int,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 12, top: 2, bottom: 2),
                          child: Text('${call['line']}: ${call['text']}', style: mono, maxLines: 2),
                        ),
                      ),
                ],
              if (member == null && (c['calls'] as Map).isEmpty)
                for (final r in _list(c['references']))
                  IdeLink(
                    state: state,
                    path: r['path'] as String,
                    line: r['line'] as int,
                    child: Text('${r['text']}', style: mono, maxLines: 2, overflow: TextOverflow.ellipsis),
                  ),
            ]),
          ),
        ),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Center: the methods
// ---------------------------------------------------------------------------

class _MembersColumn extends StatelessWidget {
  const _MembersColumn({
    required this.state,
    required this.entity,
    required this.selected,
    required this.onSelect,
    required this.onOperation,
  });

  final ExplorerState state;
  final Json entity;
  final String? selected;
  final ValueChanged<String> onSelect;
  final Future<void> Function(String title, Json body, {String? renamedTo}) onOperation;

  @override
  Widget build(BuildContext context) {
    final members = _list(entity['members']);
    final drift = {for (final d in _list(entity['drift'])) d['member']: (d['layers'] as List).cast<String>()};
    return ListView(padding: const EdgeInsets.all(12), children: [
      if (members.isEmpty) const Text('No methods yet.'),
      for (final m in members)
        _MemberCard(
          state: state,
          entity: entity,
          member: m,
          drift: drift[m['key']],
          selected: m['key'] == selected,
          onTap: () => onSelect(m['key'] as String),
          onOperation: onOperation,
        ),
    ]);
  }
}

class _MemberCard extends StatelessWidget {
  const _MemberCard({
    required this.state,
    required this.entity,
    required this.member,
    required this.drift,
    required this.selected,
    required this.onTap,
    required this.onOperation,
  });

  final ExplorerState state;
  final Json entity;
  final Json member;
  final List<String>? drift;
  final bool selected;
  final VoidCallback onTap;
  final Future<void> Function(String title, Json body, {String? renamedTo}) onOperation;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final name = member['name'] as String;
    final layers = member['layers'] as Json;
    final fwd = member['forwarding'] as Json;
    final targets = (fwd['targets'] as List).cast<String>();
    final callers = _list(member['callers']);
    final ds = layers['datasource'] as Json;

    Widget health(String label, Iterable<Json> found) {
      final all = found.toList();
      if (all.isEmpty) return _Health(label: label, ok: null);
      final missing = all.where((l) => l['present'] != true).length;
      final differs = all.where((l) => l['present'] == true && l['matches'] == false).length;
      return _Health(
        label: label,
        ok: missing == 0 && differs == 0,
        tooltip: [
          for (final l in all)
            '${l['class'] ?? label}: ${l['present'] != true ? 'missing ${l['member'] ?? ''}' : l['matches'] == false ? 'signature differs' : 'ok'}',
        ].join('\n'),
      );
    }

    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? scheme.primary : scheme.outlineVariant, width: selected ? 2 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(name, style: t.titleMedium)),
              IdeButton(state: state, path: entity['file'] as String, line: member['line'] as int),
              PopupMenuButton<String>(
                tooltip: 'Change',
                icon: const Icon(Icons.more_vert, size: 18),
                onSelected: (action) => _act(context, action),
                itemBuilder: (_) => [
                  if (member['kind'] == 'method' || member['kind'] == 'getter')
                    const PopupMenuItem(value: 'rename', child: Text('Rename…')),
                  if (member['kind'] == 'method' || member['kind'] == 'getter')
                    const PopupMenuItem(value: 'returnType', child: Text('Change return type…')),
                  if (drift != null) const PopupMenuItem(value: 'sync', child: Text('Sync layers to this signature')),
                  const PopupMenuItem(value: 'delete', child: Text('Delete from every layer…')),
                ],
              ),
            ]),
            Text.rich(
              highlightDart(member['signature'] as String, context, knownTypes: state.knownTypes),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              _Tag(
                text: 'used ${callers.length}×',
                color: callers.isEmpty ? scheme.outline : scheme.primary,
              ),
              health('impl', _list(layers['impls'])),
              if (ds['concrete'] == true)
                health('datasource', _list(layers['datasourceImpls']))
              else ...[
                health('datasource', [ds]),
                health('ds impl', _list(layers['datasourceImpls'])),
              ],
              switch (fwd['kind']) {
                'renamed' => _Tag(text: 'calls datasource.${targets.single}', color: Colors.blueGrey),
                'composed' => _Tag(text: 'combines ${targets.join(', ')} · manual', color: Colors.deepOrange),
                'none' => _Tag(text: 'no datasource call', color: scheme.outline),
                _ => const SizedBox.shrink(),
              },
              if (drift != null) _Tag(text: 'differs in ${drift!.join(', ')}', color: Colors.orange),
            ]),
          ]),
        ),
      ),
    );
  }

  Future<void> _act(BuildContext context, String action) async {
    final key = member['key'] as String;
    final name = member['name'] as String;
    final fwd = member['forwarding'] as Json;
    switch (action) {
      case 'rename':
        final r = await askRenameMethod(context, name,
            datasourceTarget: fwd['kind'] == 'renamed' ? (fwd['targets'] as List).single as String : null);
        if (r == null) return;
        await onOperation('Rename $name → ${r.name}', {
          'op': 'renameMethod',
          'member': key,
          'newName': r.name,
          'renameDatasource': r.renameDatasource,
        });
      case 'returnType':
        final type = await askText(context,
            title: 'Return type of $name',
            label: 'Return type',
            initial: member['returnType'] as String? ?? '',
            helper: 'The repository keeps Result<T>; the datasource gets T.');
        if (type == null) return;
        await onOperation('$name returns $type', {'op': 'changeReturnType', 'member': key, 'returnType': type});
      case 'sync':
        await onOperation('Sync $name', {'op': 'sync', 'member': key});
      case 'delete':
        await onOperation('Delete $name', {'op': 'deleteMethod', 'member': key});
    }
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(4)),
        child: Text(text, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
      );
}

class _Health extends StatelessWidget {
  const _Health({required this.label, required this.ok, this.tooltip});

  final String label;

  /// null: the layer doesn't exist.
  final bool? ok;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final color = switch (ok) {
      true => Colors.green,
      false => Theme.of(context).colorScheme.error,
      null => Theme.of(context).colorScheme.outline,
    };
    return Tooltip(
      message: tooltip ?? '$label: no such layer',
      child: _Tag(text: '$label ${switch (ok) { true => '✓', false => '✗', null => '–' }}', color: color),
    );
  }
}

// ---------------------------------------------------------------------------
// Right: implementations
// ---------------------------------------------------------------------------

class _ImplementationsColumn extends StatelessWidget {
  const _ImplementationsColumn({
    required this.state,
    required this.entity,
    required this.member,
    required this.impl,
    required this.dsImpl,
    required this.onImpl,
    required this.onDsImpl,
  });

  final ExplorerState state;
  final Json entity;
  final Json? member;
  final int impl;
  final int dsImpl;
  final ValueChanged<int> onImpl;
  final ValueChanged<int> onDsImpl;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final impls = _list(entity['impls']);
    final ds = entity['datasource'] as Json?;
    final dsImpls = _list(entity['datasourceImpls']);
    final concrete = ds?['concrete'] == true;

    Widget pick(Json d, {required bool selected, VoidCallback? onTap, required double indent, bool radio = false}) =>
        Padding(
          padding: EdgeInsets.only(left: indent),
          child: Row(children: [
            if (radio)
              Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off, size: 16)
            else
              const Icon(Icons.subdirectory_arrow_right, size: 16),
            const SizedBox(width: 6),
            Expanded(
              child: InkWell(
                onTap: onTap,
                child: Text('${d['name']}', style: t.bodyMedium?.copyWith(fontWeight: selected ? FontWeight.w600 : null)),
              ),
            ),
            IdeButton(state: state, path: d['file'] as String, line: d['line'] as int?),
          ]),
        );

    final layers = member?['layers'] as Json?;
    final fwd = member?['forwarding'] as Json?;
    return ListView(padding: const EdgeInsets.all(12), children: [
      Text('IMPLEMENTATIONS', style: t.labelMedium),
      const SizedBox(height: 6),
      if (impls.isEmpty) Text('No implementation. Use Scaffold in the Architecture tab.', style: t.bodySmall),
      for (final (i, d) in impls.indexed)
        pick(d, selected: i == impl, onTap: () => onImpl(i), indent: 0, radio: impls.length > 1),
      if (ds != null && !concrete) pick(ds, selected: false, indent: 16),
      for (final (i, d) in dsImpls.indexed)
        pick(d,
            selected: i == dsImpl,
            onTap: () => onDsImpl(i),
            indent: concrete ? 16 : 32,
            radio: dsImpls.length > 1),
      const Divider(height: 24),
      if (member == null)
        Text('Select a method to follow it down the layers.', style: t.bodySmall)
      else ...[
        Text('SELECTED: ${member!['name']}', style: t.labelMedium),
        if (fwd?['kind'] == 'composed')
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('This impl does more than forward the call (${(fwd!['targets'] as List).join(', ')}); '
                'renames and type changes stop at the repository side.',
                style: t.bodySmall?.copyWith(color: Colors.deepOrange)),
          ),
        const SizedBox(height: 8),
        if (_list(layers!['impls']) case final l when l.isNotEmpty) _Snippet(state: state, layer: l[impl.clamp(0, l.length - 1)]),
        if (!concrete && ds != null) _Snippet(state: state, layer: layers['datasource'] as Json),
        if (_list(layers['datasourceImpls']) case final l when l.isNotEmpty)
          _Snippet(state: state, layer: l[dsImpl.clamp(0, l.length - 1)]),
      ],
    ]);
  }
}

class _Snippet extends StatelessWidget {
  const _Snippet({required this.state, required this.layer});

  final ExplorerState state;
  final Json layer;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final present = layer['present'] == true;
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: scheme.surfaceContainerHighest,
          padding: const EdgeInsets.only(left: 10),
          child: Row(children: [
            Expanded(child: Text('${layer['class']}', style: t.labelLarge)),
            if (present && layer['matches'] == false)
              const Padding(
                padding: EdgeInsets.only(right: 4),
                child: Text('signature differs', style: TextStyle(color: Colors.orange, fontSize: 11)),
              ),
            if (layer['file'] != null)
              IdeButton(state: state, path: layer['file'] as String, line: layer['line'] as int?),
          ]),
        ),
        if (present)
          CodeView(
            source: layer['source'] as String,
            firstLine: layer['line'] as int,
            knownTypes: state.knownTypes,
            shrinkWrap: true,
          )
        else
          Padding(
            padding: const EdgeInsets.all(10),
            child: Text('Missing ${layer['member'] ?? ''}', style: TextStyle(color: scheme.error)),
          ),
      ]),
    );
  }
}
