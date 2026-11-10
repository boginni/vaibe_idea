import 'dart:async';

import 'package:flutter/material.dart';

import '../plan_dialog.dart';
import '../state.dart';

/// Server-side watcher on the repository folder: create/edit an interface in
/// your IDE and see (or let it auto-apply) the scaffold.
class WatchPage extends StatefulWidget {
  const WatchPage({super.key, required this.state, required this.onOpenRepository});

  final ExplorerState state;
  final ValueChanged<String> onOpenRepository;

  @override
  State<WatchPage> createState() => _WatchPageState();
}

class _WatchPageState extends State<WatchPage> {
  Map<String, Object?>? _status;
  final List<Map<String, Object?>> _events = [];
  int _lastId = 0;
  Timer? _poll;
  bool _autoApply = false;

  ExplorerState get state => widget.state;

  @override
  void initState() {
    super.initState();
    _refresh();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final res = await state.api.get('/watch', {'since': '$_lastId'});
      final events = (res['events'] as List).cast<Map<String, Object?>>();
      if (!mounted) return;
      final scaffolded = events.any((e) => e['type'] == 'scaffolded');
      setState(() {
        _status = res;
        _autoApply = res['running'] == true ? res['autoApply'] == true : _autoApply;
        _events.insertAll(0, events.reversed);
        if (events.isNotEmpty) _lastId = events.last['id'] as int;
      });
      if (scaffolded) await state.reindex();
    } catch (_) {/* shown by the connection bar on the next real call */}
  }

  /// Drift: copy the interface's signatures onto the layers that differ.
  Future<void> _sync(String repository) async {
    final request = {'repository': repository, 'op': 'sync'};
    final plan = await state.run(() => state.api.post('/operation', request));
    if (plan == null || !mounted) return;
    await showPlan(context, state,
        title: 'Sync $repository', plan: plan, apply: () => state.api.post('/operation', {...request, 'apply': true}));
  }

  Future<void> _toggle(bool enabled) async {
    final res = await state.run(() => state.api.post('/watch', {'enabled': enabled, 'autoApply': _autoApply}));
    if (res != null) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final running = _status?['running'] == true;
    final t = Theme.of(context).textTheme;
    final watchingOther = running && _status?['project'] != state.projectRoot;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Card.outlined(
        child: Column(children: [
          SwitchListTile(
            value: running,
            onChanged: state.busy ? null : _toggle,
            title: const Text('Watch repository folder'),
            subtitle: Text(running ? 'Watching ${_status?['dir']}' : 'Off'),
          ),
          SwitchListTile(
            value: _autoApply,
            onChanged: (v) async {
              setState(() => _autoApply = v);
              if (running) await _toggle(true);
            },
            title: const Text('Auto-apply'),
            subtitle: const Text('Off: only report what is missing. On: create impls, add members and register '
                'in DI as soon as an interface is saved without syntax errors.'),
          ),
          if (watchingOther)
            ListTile(
              leading: const Icon(Icons.info_outline, color: Colors.orange),
              title: Text('The watcher is running on ${_status?['project']}'),
            ),
        ]),
      ),
      const SizedBox(height: 16),
      Text('Events', style: t.titleMedium),
      const SizedBox(height: 8),
      if (_events.isEmpty)
        Text('Nothing yet. Turn the watcher on and create a *_repository.dart file in your IDE.', style: t.bodyMedium),
      for (final e in _events)
        _EventTile(state: state, event: e, onOpenRepository: widget.onOpenRepository, onSync: _sync),
    ]);
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile({required this.state, required this.event, required this.onOpenRepository, required this.onSync});

  final ExplorerState state;
  final Map<String, Object?> event;
  final ValueChanged<String> onOpenRepository;
  final ValueChanged<String> onSync;

  @override
  Widget build(BuildContext context) {
    final type = event['type'] as String;
    final (icon, color) = switch (type) {
      'scaffolded' => (Icons.auto_fix_high, Colors.green),
      'detected' => (Icons.visibility_outlined, Colors.blue),
      'drift' => (Icons.sync_problem, Colors.orange),
      'skipped' => (Icons.hourglass_empty, Colors.orange),
      'error' => (Icons.error_outline, Colors.red),
      _ => (Icons.info_outline, Colors.blueGrey),
    };
    final files = (event['files'] as List? ?? const []).cast<String>();
    final time = DateTime.tryParse(event['time'] as String? ?? '');
    final repository = event['repository'] as String?;
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 6),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${event['message']}'),
              for (final f in files)
                InkWell(
                  onTap: type == 'drift'
                      ? null
                      : () => state.openInIde(f.replaceFirst(RegExp(r'^(create|modify) '), '')),
                  child: Text(f, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                ),
              for (final w in (event['warnings'] as List? ?? const []).cast<String>())
                Text(w, style: const TextStyle(color: Colors.orange)),
              if (repository != null)
                Wrap(spacing: 8, children: [
                  TextButton(onPressed: () => onOpenRepository(repository), child: const Text('Open repository')),
                  if (type == 'drift') TextButton(onPressed: () => onSync(repository), child: const Text('Sync…')),
                ]),
            ]),
          ),
          if (time != null)
            Text(
              '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:'
              '${time.second.toString().padLeft(2, '0')}',
              style: Theme.of(context).textTheme.labelSmall,
            ),
        ]),
      ),
    );
  }
}
