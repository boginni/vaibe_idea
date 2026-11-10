import 'dart:async';

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../widgets.dart';

class PackageIdPage extends StatefulWidget {
  const PackageIdPage({super.key, required this.state});

  final AppState state;

  @override
  State<PackageIdPage> createState() => _PackageIdPageState();
}

class _PackageIdPageState extends State<PackageIdPage> {
  final _all = TextEditingController();
  late final Map<String, TextEditingController> _fields = {
    for (final p in platforms) p: TextEditingController(text: _current(p)),
  };
  final Map<String, String?> _errors = {};
  final Set<String> _selected = {};
  Timer? _debounce;

  AppState get state => widget.state;

  String _current(String p) => (state.idsFor(p)['id'] as String?) ?? '';

  @override
  void initState() {
    super.initState();
    _selected.addAll(platforms.where(state.hasPlatform));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _all.dispose();
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _applyToAll(String value) {
    for (final p in _selected) {
      _fields[p]!.text = value;
    }
    _validate();
  }

  /// Validation lives on the server (single source of truth); debounce it.
  void _validate() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      final errors = <String, String?>{};
      for (final p in _selected) {
        final id = _fields[p]!.text.trim();
        if (id.isEmpty || id == _current(p)) continue;
        try {
          errors[p] = (await state.api.validateId(id))[p] as String?;
        } catch (_) {/* surfaced on apply */}
      }
      if (mounted) setState(() => _errors..clear()..addAll(errors));
    });
    setState(() {});
  }

  Map<String, String> get _pending => {
        for (final p in _selected)
          if (_fields[p]!.text.trim().isNotEmpty && _fields[p]!.text.trim() != _current(p))
            p: _fields[p]!.text.trim(),
      };

  Future<void> _apply() async {
    final pending = _pending;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Change package ID?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final MapEntry(key: p, value: id) in pending.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text('${platformLabel(p)}: ${_current(p)}  →  $id',
                  style: const TextStyle(fontFamily: 'monospace')),
            ),
          const SizedBox(height: 12),
          const Text('Files are edited in place (Android sources are moved to the new package folder).'),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Apply')),
        ],
      ),
    );
    if (ok != true) return;
    final reports = await state.setIds(pending);
    if (reports == null || !mounted) return;
    for (final p in platforms) {
      _fields[p]!.text = _current(p);
    }
    setState(_errors.clear);
    await showReport(context, state, 'Package ID updated', reports);
  }

  @override
  Widget build(BuildContext context) {
    final pending = _pending;
    final hasErrors = _errors.values.any((e) => e != null);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionCard(
          title: 'Same ID everywhere',
          leading: Icons.select_all,
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _all,
                decoration: const InputDecoration(labelText: 'e.g. com.company.app', hintText: 'com.company.app'),
                onChanged: _applyToAll,
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        for (final p in platforms) ...[
          _PlatformField(
            platform: p,
            enabled: state.hasPlatform(p),
            selected: _selected.contains(p),
            current: _current(p),
            controller: _fields[p]!,
            error: _errors[p],
            extra: p == 'ios'
                ? (state.idsFor(p)['all'] as List?)?.where((e) => e != _current(p)).join(', ')
                : null,
            onSelected: (v) => setState(() => v ? _selected.add(p) : _selected.remove(p)),
            onChanged: (_) => _validate(),
          ),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: pending.isEmpty || hasErrors || state.busy ? null : _apply,
            icon: const Icon(Icons.save),
            label: Text(pending.isEmpty ? 'No changes' : 'Apply to ${pending.length} platform(s)'),
          ),
        ),
      ],
    );
  }
}

class _PlatformField extends StatelessWidget {
  const _PlatformField({
    required this.platform,
    required this.enabled,
    required this.selected,
    required this.current,
    required this.controller,
    required this.error,
    required this.extra,
    required this.onSelected,
    required this.onChanged,
  });

  final String platform;
  final bool enabled;
  final bool selected;
  final String current;
  final TextEditingController controller;
  final String? error;
  final String? extra;
  final ValueChanged<bool> onSelected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final changed = controller.text.trim() != current && controller.text.trim().isNotEmpty;
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 16, 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Checkbox(value: enabled && selected, onChanged: enabled ? (v) => onSelected(v!) : null),
          Icon(platformIcons[platform]),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: controller,
              enabled: enabled && selected,
              onChanged: onChanged,
              style: const TextStyle(fontFamily: 'monospace'),
              decoration: InputDecoration(
                labelText: platformLabel(platform) + (enabled ? '' : ' (not in project)'),
                errorText: error,
                errorMaxLines: 3,
                helperText: [
                  if (changed) 'was: $current',
                  if (extra != null && extra!.isNotEmpty) 'also updates: $extra',
                ].join('   ·   '),
                suffixIcon: changed ? const Icon(Icons.edit, size: 18) : null,
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
