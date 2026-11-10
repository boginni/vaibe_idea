import 'package:flutter/material.dart';

import 'code_view.dart';
import 'state.dart';

/// Shows a plan (files to create / modify / delete, as diffs) and applies it
/// on demand. Resolves to true when it was applied.
Future<bool> showPlan(
  BuildContext context,
  ExplorerState state, {
  required String title,
  required Map<String, Object?> plan,
  required Future<Map<String, Object?>> Function() apply,
}) =>
    showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PlanDialog(state: state, title: title, plan: plan, apply: apply),
    ).then((applied) => applied ?? false);

class _PlanDialog extends StatefulWidget {
  const _PlanDialog({required this.state, required this.title, required this.plan, required this.apply});

  final ExplorerState state;
  final String title;
  final Map<String, Object?> plan;
  final Future<Map<String, Object?>> Function() apply;

  @override
  State<_PlanDialog> createState() => _PlanDialogState();
}

class _PlanDialogState extends State<_PlanDialog> {
  int _selected = 0;
  bool _applying = false;
  Map<String, Object?>? _result;
  String? _error;

  List<Map<String, Object?>> get _changes => (widget.plan['changes'] as List).cast<Map<String, Object?>>();
  List<String> get _warnings => (widget.plan['warnings'] as List).cast<String>();

  Future<void> _apply() async {
    setState(() {
      _applying = true;
      _error = null;
    });
    try {
      final result = await widget.apply();
      await widget.state.reindex();
      setState(() => _result = result);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final scheme = Theme.of(context).colorScheme;
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: SizedBox(
        width: size.width.clamp(0, 1200).toDouble(),
        height: size.height * 0.85,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
            child: Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
          ),
          for (final w in _warnings)
            _Banner(icon: Icons.warning_amber, color: Colors.orange, text: w),
          if (_error != null) _Banner(icon: Icons.error_outline, color: scheme.error, text: _error!),
          if (_applying) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: _result != null
                ? _ResultView(result: _result!)
                : _changes.isEmpty
                    ? const Center(child: Text('Nothing to do.'))
                    : _changesView(context),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Expanded(
                child: Text(
                  _result != null
                      ? 'Done.${(_result!['tidy'] as List? ?? const []).isEmpty ? '' : ' Files were formatted; unused imports removed from new files.'}'
                      : '${_changes.length} file(s) · nothing is written until you press Apply',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              TextButton(
                onPressed: _applying ? null : () => Navigator.pop(context, _result != null),
                child: Text(_result != null ? 'Close' : 'Cancel'),
              ),
              if (_result == null) ...[
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _applying || _changes.isEmpty ? null : _apply,
                  icon: const Icon(Icons.save),
                  label: const Text('Apply'),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _changesView(BuildContext context) {
    final change = _changes[_selected];
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        width: 320,
        child: ListView(children: [
          for (final (i, c) in _changes.indexed)
            ListTile(
              selected: i == _selected,
              dense: true,
              leading: switch (c['action']) {
                'create' => const Icon(Icons.add_circle_outline, color: Colors.green),
                'delete' => const Icon(Icons.remove_circle_outline, color: Colors.red),
                _ => const Icon(Icons.edit_outlined, color: Colors.orange),
              },
              title: Text((c['path'] as String).split('/').last),
              subtitle: Text('${c['reason']}\n${c['path']}', maxLines: 3, overflow: TextOverflow.ellipsis),
              isThreeLine: true,
              onTap: () => setState(() => _selected = i),
            ),
        ]),
      ),
      const VerticalDivider(width: 1),
      Expanded(
        child: change['action'] == 'create'
            ? CodeView(key: ValueKey(change['path']), source: change['content'] as String)
            : change['action'] == 'delete'
                ? DiffView(key: ValueKey(change['path']), before: change['before'] as String? ?? '', after: '')
                : DiffView(
                key: ValueKey(change['path']),
                before: change['before'] as String? ?? '',
                after: change['content'] as String,
              ),
      ),
    ]);
  }
}

class _ResultView extends StatelessWidget {
  const _ResultView({required this.result});

  final Map<String, Object?> result;

  @override
  Widget build(BuildContext context) {
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 12);
    return ListView(padding: const EdgeInsets.symmetric(horizontal: 24), children: [
      for (final path in (result['written'] as List? ?? const []).cast<String>())
        ListTile(dense: true, leading: const Icon(Icons.check, color: Colors.green), title: Text(path, style: mono)),
      for (final log in (result['tidy'] as List? ?? const []).cast<Map>())
        ExpansionTile(
          leading: Icon(log['exitCode'] == 0 ? Icons.check_circle_outline : Icons.error_outline,
              color: log['exitCode'] == 0 ? Colors.green : Theme.of(context).colorScheme.error),
          title: Text('${log['command']}', style: mono, maxLines: 1, overflow: TextOverflow.ellipsis),
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: SelectableText('${log['output']}', style: mono),
            ),
          ],
        ),
    ]);
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(child: SelectableText(text)),
        ]),
      );
}
