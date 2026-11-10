import 'package:flutter/material.dart';

import 'env_text.dart';
import 'profiles_panel.dart';
import 'runner_api.dart';
import 'runner_state.dart';

const mono = TextStyle(fontFamily: 'ConsoleMono', fontFamilyFallback: ['monospace'], fontSize: 13);

/// The selected profile's variables, as a table (switches for the app's bool
/// defines, hints from its `fromEnvironment` calls) or as raw text. Both edit
/// the same draft text, so comments in the file survive table edits.
class ProfileEditor extends StatefulWidget {
  const ProfileEditor({super.key, required this.state});

  final RunnerState state;

  @override
  State<ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<ProfileEditor> {
  bool _raw = false;
  final _text = TextEditingController();
  final _description = TextEditingController();
  int _revision = -1;
  String? _profile;

  /// Rows and the draft text they correspond to; rebuilt when the draft
  /// changed some other way (load, revert, raw edit).
  List<EnvRow> _rows = [];
  String? _rowsText;

  RunnerState get state => widget.state;

  @override
  void dispose() {
    _text.dispose();
    _description.dispose();
    super.dispose();
  }

  void _sync() {
    if (_revision != state.draftRevision) {
      _revision = state.draftRevision;
      _text.text = state.draft;
    }
    if (_profile != state.selected) {
      _profile = state.selected;
      _description.text = state.loaded?.description ?? '';
    }
    if (_rowsText != state.draft) {
      _rows = [for (final v in parseEnv(state.draft)) EnvRow.inText(v)];
      _rowsText = state.draft;
    }
  }

  void _rowsChanged() {
    final text = applyRows(state.draft, _rows);
    _rowsText = text;
    _text.text = text;
    state.edit(text);
    setState(() {});
  }

  void _addRow(EnvVar v) {
    _rows.add(EnvRow.added(v));
    _rowsChanged();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        _sync();
        final profile = state.loaded;
        if (state.selected == null || profile == null) {
          return const Center(child: Text('No env: runs and builds get no --dart-define-from-file.'));
        }
        final theme = Theme.of(context);
        final live = state.liveRun;
        final staleRun = live != null && live.profile == state.selected && live.envChanged;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(theme, profile),
            if (staleRun)
              Container(
                color: theme.colorScheme.tertiaryContainer,
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                child: Row(
                  children: [
                    const Icon(Icons.sync_problem, size: 18),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'The running app still has the old values: defines are compiled in, '
                        'so hot reload/restart won\'t pick them up.',
                      ),
                    ),
                    FilledButton.tonal(onPressed: () => state.rerun(live), child: const Text('Run again')),
                  ],
                ),
              ),
            const Divider(height: 1),
            Expanded(child: _raw ? _rawEditor() : _table(theme)),
          ],
        );
      },
    );
  }

  Widget _header(ThemeData theme, Profile profile) {
    final isRoot = state.selected == rootEnv;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      child: Row(
        children: [
          Icon(categoryIcons[profile.category] ?? Icons.tune, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Text(profile.name, style: theme.textTheme.titleLarge),
          if (!isRoot)
            IconButton(tooltip: 'Rename', onPressed: _rename, icon: const Icon(Icons.edit_outlined, size: 18)),
          const SizedBox(width: 8),
          Text(profile.file, style: mono.copyWith(color: theme.colorScheme.outline, fontSize: 12)),
          const SizedBox(width: 16),
          if (!isRoot) ...[
            DropdownButton<String>(
              value: categoryLabels.containsKey(profile.category) ? profile.category : 'other',
              isDense: true,
              underline: const SizedBox(),
              items: [
                for (final MapEntry(:key, :value) in categoryLabels.entries)
                  DropdownMenuItem(value: key, child: Text(value)),
              ],
              onChanged: (c) => state.saveInfo(category: c),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Focus(
                onFocusChange: (focused) {
                  if (!focused && _description.text != profile.description) {
                    state.saveInfo(description: _description.text);
                  }
                },
                child: TextField(
                  controller: _description,
                  decoration: const InputDecoration(hintText: 'Description', border: InputBorder.none),
                  onSubmitted: (d) => state.saveInfo(description: d),
                ),
              ),
            ),
          ] else
            const Spacer(),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, icon: Icon(Icons.table_rows_outlined, size: 18), label: Text('Table')),
              ButtonSegment(value: true, icon: Icon(Icons.notes, size: 18), label: Text('Text')),
            ],
            selected: {_raw},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _raw = s.first),
          ),
          const SizedBox(width: 12),
          TextButton(onPressed: state.dirty ? state.revert : null, child: const Text('Revert')),
          const SizedBox(width: 4),
          FilledButton.icon(
            onPressed: state.dirty ? state.save : null,
            icon: const Icon(Icons.save_outlined, size: 18),
            label: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _rename() async {
    final controller = TextEditingController(text: state.selected);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename profile'),
        content: TextField(
          controller: controller,
          autofocus: true,
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Rename')),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty || name == state.selected) return;
    if (!await state.save()) return;
    await state.saveInfo(newName: name.trim());
  }

  Widget _rawEditor() => Padding(
    padding: const EdgeInsets.all(12),
    child: TextField(
      controller: _text,
      maxLines: null,
      expands: true,
      textAlignVertical: TextAlignVertical.top,
      style: mono,
      decoration: const InputDecoration(hintText: 'KEY=value\n# DISABLED_KEY=value'),
      onChanged: state.edit,
    ),
  );

  Widget _table(ThemeData theme) {
    final known = {for (final k in state.keys) k.key: k};
    final present = {for (final r in _rows) r.v.key};
    final missing = state.keys.where((k) => !present.contains(k.key)).toList();
    final counts = <String, int>{};
    for (final r in _rows) {
      counts[r.v.key] = (counts[r.v.key] ?? 0) + 1;
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
      children: [
        for (final row in _rows)
          _VarRow(
            key: ObjectKey(row),
            row: row,
            known: known[row.v.key],
            duplicate: (counts[row.v.key] ?? 0) > 1,
            onChanged: _rowsChanged,
            onDelete: () {
              _rows.remove(row);
              _rowsChanged();
            },
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _addRow(EnvVar('', '')),
              icon: const Icon(Icons.add),
              label: const Text('Add variable'),
            ),
          ),
        ),
        if (missing.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
            child: Text(
              'Read by the app (fromEnvironment) but not set here, so they use the default:',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final k in missing)
                  Tooltip(
                    message: '${k.type} · default ${k.defaultValue.isEmpty ? '""' : k.defaultValue}\n${k.file}:${k.line}',
                    child: ActionChip(
                      avatar: const Icon(Icons.add, size: 16),
                      label: Text(k.key, style: mono.copyWith(fontSize: 12)),
                      onPressed: () => _addRow(EnvVar(k.key, k.defaultValue)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _VarRow extends StatefulWidget {
  const _VarRow({
    super.key,
    required this.row,
    required this.known,
    required this.duplicate,
    required this.onChanged,
    required this.onDelete,
  });

  final EnvRow row;
  final EnvKey? known;
  final bool duplicate;
  final VoidCallback onChanged;
  final VoidCallback onDelete;

  @override
  State<_VarRow> createState() => _VarRowState();
}

class _VarRowState extends State<_VarRow> {
  late final _key = TextEditingController(text: widget.row.v.key);
  late final _value = TextEditingController(text: widget.row.v.value);
  final _keyFocus = FocusNode();

  EnvRow get row => widget.row;

  @override
  void initState() {
    super.initState();
    // A row from "Add variable": type its name right away.
    if (row.originalKey == null && row.v.key.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _keyFocus.requestFocus());
    }
  }

  @override
  void dispose() {
    _keyFocus.dispose();
    _key.dispose();
    _value.dispose();
    super.dispose();
  }

  void _set(EnvVar v) {
    row.v = v;
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final known = widget.known;
    final v = row.v;
    final isBool = known?.type == 'bool' && (v.value == 'true' || v.value == 'false');
    final keyError = v.key.isEmpty
        ? null
        : !validKey.hasMatch(v.key)
        ? 'Invalid name'
        : widget.duplicate
        ? 'Duplicate'
        : null;
    final faded = v.enabled ? null : theme.colorScheme.outline;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Tooltip(
            message: v.enabled ? 'Enabled (uncheck to comment it out)' : 'Commented out: the app uses its default',
            child: Checkbox(value: v.enabled, onChanged: (e) => _set(v.copyWith(enabled: e ?? true))),
          ),
          SizedBox(
            width: 300,
            child: TextField(
              controller: _key,
              focusNode: _keyFocus,
              style: mono.copyWith(color: faded, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                hintText: 'NAME',
                hintStyle: mono.copyWith(color: theme.colorScheme.outline),
                errorText: keyError,
              ),
              onChanged: (k) => _set(v.copyWith(key: k.trim())),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: isBool
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: Row(
                      children: [
                        Switch(
                          value: v.value == 'true',
                          onChanged: (b) {
                            _value.text = '$b';
                            _set(v.copyWith(value: '$b'));
                          },
                        ),
                        const SizedBox(width: 8),
                        Text(v.value, style: mono.copyWith(color: faded)),
                      ],
                    ),
                  )
                : TextField(
                    controller: _value,
                    style: mono.copyWith(color: faded),
                    decoration: InputDecoration(hintText: 'value', hintStyle: mono.copyWith(color: theme.colorScheme.outline)),
                    onChanged: (value) => _set(v.copyWith(value: value)),
                  ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 32,
            height: 40,
            child: known == null
                ? (v.key.isEmpty
                      ? null
                      : Tooltip(
                          message: 'Not read by the app\'s code (no fromEnvironment(\'${v.key}\'))',
                          child: Icon(Icons.help_outline, size: 18, color: theme.colorScheme.outline),
                        ))
                : Tooltip(
                    message:
                        '${known.type} · default ${known.defaultValue.isEmpty ? '""' : known.defaultValue}\n'
                        '${known.file}:${known.line}',
                    child: Icon(Icons.check_circle_outline, size: 18, color: theme.colorScheme.primary),
                  ),
          ),
          IconButton(tooltip: 'Remove', onPressed: widget.onDelete, icon: const Icon(Icons.delete_outline, size: 20)),
        ],
      ),
    );
  }
}
