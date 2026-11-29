import 'package:flutter/material.dart';

import 'env_text.dart';
import 'profile_files_view.dart';
import 'profiles_panel.dart';
import 'runner_api.dart';
import 'runner_state.dart';

const mono = TextStyle(fontFamily: 'ConsoleMono', fontFamilyFallback: ['monospace'], fontSize: 13);

/// Asks what to do with unsaved edits of the open file before opening
/// another one. False: stay.
Future<bool> confirmLeaveFile(BuildContext context, RunnerState state) async {
  if (!state.fileDirty) return true;
  return confirmLeave(context, state);
}

/// The selected profile, top to bottom: its configuration (how it runs or
/// builds) and the files it includes, with an editor for the open one. Env
/// files get a table view (switches for the app's bool defines, hints from its
/// `fromEnvironment` calls) besides text.
class ProfileEditor extends StatelessWidget {
  const ProfileEditor({super.key, required this.state});

  final RunnerState state;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final profile = state.loaded;
        final theme = Theme.of(context);
        if (state.selected == null || profile == null) return _NoProfile(state: state);
        final live = state.liveRun;
        final staleRun = live != null && live.profile == state.selected && live.profileChanged;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Header(state: state, profile: profile),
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
                        'The profile\'s files changed since this run started: they are applied (and defines '
                        'compiled in) at launch, so hot reload/restart won\'t pick them up.',
                      ),
                    ),
                    FilledButton.tonal(onPressed: () => state.rerun(live), child: const Text('Run again')),
                  ],
                ),
              ),
            const Divider(height: 1),
            _ConfigSection(key: ValueKey('${profile.name}/${state.draftRevision}'), state: state),
            const Divider(height: 1),
            _FilesHeader(state: state, profile: profile),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 340,
                    child: _FileList(state: state, profile: profile),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: _content(context, profile)),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _content(BuildContext context, Profile profile) {
    final hint = Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.outline);
    final file = state.openFile;
    if (file == null) {
      return Center(
        child: Text(
          profile.files.isEmpty
              ? 'No files yet. Add the ones this profile swaps into the project:\n'
                    '.env, lib/firebase_options.dart, android/app/google-services.json…'
              : 'Pick a file to edit it.',
          textAlign: TextAlign.center,
          style: hint,
        ),
      );
    }
    if (file.binary) {
      return Center(
        child: Text(
          '${file.path} is a binary file (${_size(file.size)}).\nReplace it from its menu.',
          textAlign: TextAlign.center,
          style: hint,
        ),
      );
    }
    return _FileEditor(key: ValueKey('${file.path}/${state.draftRevision}'), state: state, file: file);
  }
}

String _size(int bytes) => bytes < 1024
    ? '$bytes B'
    : bytes < 1024 * 1024
    ? '${(bytes / 1024).toStringAsFixed(1)} KB'
    : '${(bytes / 1048576).toStringAsFixed(1)} MB';

class _NoProfile extends StatelessWidget {
  const _NoProfile({required this.state});

  final RunnerState state;

  @override
  Widget build(BuildContext context) {
    final applied = state.profiles?.applied;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('No profile: Run does a debug run of the project as it is, with no --dart-define-from-file.'),
          if (applied != null) ...[
            const SizedBox(height: 12),
            Text('"$applied" files are in the project now; the next run puts the project\'s own back.'),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: () => state.applyFiles(restore: true),
              icon: const Icon(Icons.restore, size: 18),
              label: const Text('Restore project files now'),
            ),
          ],
        ],
      ),
    );
  }
}

Widget _sectionTitle(BuildContext context, String text) {
  final theme = Theme.of(context);
  return Text(text, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.primary, letterSpacing: 1));
}

/// The profile's configuration: run or build, mode, device/platform, entry
/// point, flavor, extra args, and the command that results.
class _ConfigSection extends StatefulWidget {
  const _ConfigSection({super.key, required this.state});

  final RunnerState state;

  @override
  State<_ConfigSection> createState() => _ConfigSectionState();
}

class _ConfigSectionState extends State<_ConfigSection> {
  late final _target = TextEditingController(text: c.target);
  late final _flavor = TextEditingController(text: c.flavor);
  late final _args = TextEditingController(text: c.extraArgs.join(' '));

  RunnerState get state => widget.state;
  RunConfig get c => state.config;

  @override
  void dispose() {
    for (final t in [_target, _flavor, _args]) {
      t.dispose();
    }
    super.dispose();
  }

  void _set(RunConfig next) => state.updateConfig(next);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = state.status;
    final devices = state.devices;
    final files = state.loaded?.files.length ?? 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle(context, state.configDirty ? 'CONFIGURATION •' : 'CONFIGURATION'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'run', icon: Icon(Icons.play_arrow_outlined, size: 18), label: Text('Run')),
                  ButtonSegment(value: 'build', icon: Icon(Icons.build_outlined, size: 18), label: Text('Build')),
                ],
                selected: {c.kind},
                showSelectedIcon: false,
                onSelectionChanged: (s) => _set(c.copyWith(kind: s.first)),
              ),
              SegmentedButton<String>(
                segments: [
                  for (final m in status?.modes ?? const ['debug', 'profile', 'release'])
                    ButtonSegment(value: m, label: Text(m)),
                ],
                selected: {c.mode},
                showSelectedIcon: false,
                onSelectionChanged: (s) => _set(c.copyWith(mode: s.first)),
              ),
              if (c.isRun)
                DropdownButton<String>(
                  value: c.device,
                  isDense: true,
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Device: the toolbar\'s')),
                    for (final d in devices) DropdownMenuItem(value: d.id, child: Text('Device: ${d.name}')),
                    if (c.device.isNotEmpty && !devices.any((d) => d.id == c.device))
                      DropdownMenuItem(value: c.device, child: Text('Device: ${c.device} (not connected)')),
                  ],
                  onChanged: (d) => _set(c.copyWith(device: d ?? '')),
                )
              else
                DropdownButton<String>(
                  value: c.platform,
                  isDense: true,
                  items: [
                    for (final p in status?.buildPlatforms ?? const ['apk'])
                      DropdownMenuItem(value: p, child: Text('Platform: $p')),
                  ],
                  onChanged: (p) => _set(c.copyWith(platform: p)),
                ),
              SizedBox(
                width: 200,
                child: TextField(
                  controller: _target,
                  style: mono,
                  decoration: const InputDecoration(labelText: 'Entry point', hintText: 'lib/main.dart'),
                  onChanged: (v) => _set(c.copyWith(target: v.trim())),
                ),
              ),
              SizedBox(
                width: 140,
                child: TextField(
                  controller: _flavor,
                  style: mono,
                  decoration: const InputDecoration(labelText: 'Flavor', hintText: 'none'),
                  onChanged: (v) => _set(c.copyWith(flavor: v.trim())),
                ),
              ),
              SizedBox(
                width: 300,
                child: TextField(
                  controller: _args,
                  style: mono,
                  decoration: const InputDecoration(labelText: 'Extra arguments', hintText: '--no-pub'),
                  onChanged: (v) =>
                      _set(c.copyWith(extraArgs: v.split(RegExp(r'\s+')).where((a) => a.isNotEmpty).toList())),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SelectableText(
                    '${files == 0 ? '' : '# writes the $files file${files == 1 ? '' : 's'} below into the project, then\n'}'
                    '${c.command(device: state.device)}',
                    style: mono.copyWith(fontSize: 12),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: state.connected ? state.start : null,
                icon: Icon(c.isRun ? Icons.play_arrow : Icons.build_outlined, size: 18),
                label: Text(c.isRun ? 'Run' : 'Build'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FilesHeader extends StatelessWidget {
  const _FilesHeader({required this.state, required this.profile});

  final RunnerState state;
  final Profile profile;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
      child: Row(
        children: [
          _sectionTitle(context, 'FILES INCLUDED'),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: () async {
              if (await confirmLeaveFile(context, state) && context.mounted) await addProfileFile(context, state);
            },
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add file'),
          ),
          const Spacer(),
          if (profile.files.isNotEmpty)
            TextButton.icon(
              onPressed: () => state.applyFiles(),
              icon: const Icon(Icons.download_done_outlined, size: 18),
              label: const Text('Apply to project now'),
            ),
          if (state.profiles?.applied != null)
            TextButton.icon(
              onPressed: () => state.applyFiles(restore: true),
              icon: const Icon(Icons.restore, size: 18),
              label: const Text('Restore project files'),
            ),
        ],
      ),
    );
  }
}

/// The files the profile writes into the project before each run or build.
class _FileList extends StatelessWidget {
  const _FileList({required this.state, required this.profile});

  final RunnerState state;
  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        for (final f in profile.files) _tile(context, theme, f),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            profile.files.isEmpty
                ? 'Each run or build writes the profile\'s files into the project first.'
                : 'Each run or build writes these into the project first; the project\'s own versions come back '
                      'when you use a profile without them. Ticked files are also passed with '
                      '--dart-define-from-file.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
          ),
        ),
      ],
    );
  }

  Widget _tile(BuildContext context, ThemeData theme, ProfileFile f) {
    final (IconData icon, Color color, String status) = f.sameAsProject
        ? (Icons.check_circle_outline, theme.colorScheme.primary, 'Same as the project\'s file')
        : f.inProject
        ? (Icons.swap_horiz, theme.colorScheme.tertiary, 'Differs from the project\'s file (written at the next run)')
        : (Icons.add_circle_outline, theme.colorScheme.tertiary, 'Not in the project yet (written at the next run)');
    final open = state.openPath == f.path;
    return ListTile(
      dense: true,
      selected: open,
      selectedTileColor: theme.colorScheme.secondaryContainer.withValues(alpha: 0.5),
      contentPadding: const EdgeInsets.only(left: 12, right: 4),
      leading: Tooltip(
        message: status,
        child: Icon(icon, color: color, size: 20),
      ),
      title: Text(
        open && state.fileDirty ? '${f.path} •' : f.path,
        style: mono.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [_size(f.size), if (state.isDefine(f.path)) '--dart-define-from-file'].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!f.binary)
            Tooltip(
              message: 'Pass with --dart-define-from-file',
              child: Checkbox(value: state.isDefine(f.path), onChanged: (on) => state.setDefine(f.path, on ?? false)),
            ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, size: 18),
            tooltip: 'More',
            onSelected: (action) async {
              switch (action) {
                case 'project':
                  await state.putFile(f.path, fromProject: true);
                case 'disk':
                  await replaceFromDisk(context, state, f.path);
                case 'remove':
                  await state.removeFile(f.path);
              }
            },
            itemBuilder: (context) => [
              if (f.inProject && !f.sameAsProject)
                const PopupMenuItem(value: 'project', child: Text('Replace with the project\'s file')),
              const PopupMenuItem(value: 'disk', child: Text('Replace from a file on disk…')),
              const PopupMenuItem(value: 'remove', child: Text('Remove from profile')),
            ],
          ),
        ],
      ),
      onTap: () async {
        if (open) return;
        if (await confirmLeaveFile(context, state)) await state.openFileAt(f.path);
      },
    );
  }
}

class _Header extends StatefulWidget {
  const _Header({required this.state, required this.profile});

  final RunnerState state;
  final Profile profile;

  @override
  State<_Header> createState() => _HeaderState();
}

class _HeaderState extends State<_Header> {
  final _description = TextEditingController();
  String? _for;

  RunnerState get state => widget.state;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profile = widget.profile;
    if (_for != profile.name) {
      _for = profile.name;
      _description.text = profile.description;
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      child: Row(
        children: [
          Icon(categoryIcons[profile.category] ?? Icons.tune, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Text(profile.name, style: theme.textTheme.titleLarge),
          IconButton(tooltip: 'Rename', onPressed: _rename, icon: const Icon(Icons.edit_outlined, size: 18)),
          const SizedBox(width: 8),
          Text('${profile.dir}/', style: mono.copyWith(color: theme.colorScheme.outline, fontSize: 12)),
          const SizedBox(width: 16),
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
        content: TextField(controller: controller, autofocus: true, onSubmitted: (v) => Navigator.pop(context, v)),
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
}

/// A text file of the profile; env files also get a table of variables.
class _FileEditor extends StatefulWidget {
  const _FileEditor({super.key, required this.state, required this.file});

  final RunnerState state;
  final ProfileFile file;

  @override
  State<_FileEditor> createState() => _FileEditorState();
}

class _FileEditorState extends State<_FileEditor> {
  static bool _raw = false;
  late final _text = TextEditingController(text: widget.state.draft);

  /// Rows and the draft text they correspond to; rebuilt when the draft
  /// changed some other way (raw edit).
  List<EnvRow> _rows = [];
  String? _rowsText;

  RunnerState get state => widget.state;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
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
    final theme = Theme.of(context);
    final isEnv = widget.file.isEnv;
    if (_rowsText != state.draft) {
      _rows = [for (final v in parseEnv(state.draft)) EnvRow.inText(v)];
      _rowsText = state.draft;
    }
    final raw = !isEnv || _raw;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(widget.file.path, style: mono.copyWith(fontWeight: FontWeight.w600)),
              ),
              if (isEnv)
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, icon: Icon(Icons.table_rows_outlined, size: 18), label: Text('Table')),
                    ButtonSegment(value: true, icon: Icon(Icons.notes, size: 18), label: Text('Text')),
                  ],
                  selected: {_raw},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() => _raw = s.first),
                ),
            ],
          ),
        ),
        Expanded(child: raw ? _rawEditor(isEnv) : _table(theme)),
      ],
    );
  }

  Widget _rawEditor(bool isEnv) => Padding(
    padding: const EdgeInsets.all(12),
    child: TextField(
      controller: _text,
      maxLines: null,
      expands: true,
      textAlignVertical: TextAlignVertical.top,
      style: mono,
      decoration: InputDecoration(hintText: isEnv ? 'KEY=value\n# DISABLED_KEY=value' : null),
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
                    message:
                        '${k.type} · default ${k.defaultValue.isEmpty ? '""' : k.defaultValue}\n${k.file}:${k.line}',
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
            child: Checkbox(
              value: v.enabled,
              onChanged: (e) => _set(v.copyWith(enabled: e ?? true)),
            ),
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
                    decoration: InputDecoration(
                      hintText: 'value',
                      hintStyle: mono.copyWith(color: theme.colorScheme.outline),
                    ),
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
