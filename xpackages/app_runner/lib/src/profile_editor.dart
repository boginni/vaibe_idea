import 'package:flutter/material.dart';

import 'env_text.dart';
import 'profile_files_view.dart';
import 'profiles_panel.dart';
import 'runner_api.dart';
import 'runner_state.dart';

const mono = TextStyle(fontFamily: 'ConsoleMono', fontFamilyFallback: ['monospace'], fontSize: 13);

/// Asks what to do with unsaved edits of the open file before opening
/// another item. False: stay.
Future<bool> confirmLeaveFile(BuildContext context, RunnerState state) async {
  if (!state.fileDirty) return true;
  return confirmLeave(context, state);
}

/// The selected profile: its files (`.env`, firebase_options.dart,
/// google-services.json, ...) and run configurations in a sidebar, and an
/// editor for the open one. Env files get a table view (switches for the
/// app's bool defines, hints from its `fromEnvironment` calls) besides text.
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
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 300,
                    child: _Sidebar(state: state, profile: profile),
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
    if (state.openConfig case final config?) {
      return _ConfigEditor(key: ValueKey('${config.id}/${state.draftRevision}'), state: state, config: config);
    }
    if (state.openFile case final file?) {
      if (file.binary) {
        return Center(
          child: Text(
            '${file.path} is a binary file (${_size(file.size)}).\nReplace it from the project or from disk with its menu.',
            textAlign: TextAlign.center,
            style: hint,
          ),
        );
      }
      return _FileEditor(key: ValueKey('${file.path}/${state.draftRevision}'), state: state, file: file);
    }
    return Center(
      child: Text(
        profile.files.isEmpty && profile.configs.isEmpty
            ? 'Add the files this profile swaps into the project (.env, firebase_options.dart, '
                  'google-services.json…)\nand run configurations that use them.'
            : 'Pick a file or a run configuration.',
        textAlign: TextAlign.center,
        style: hint,
      ),
    );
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
          const Text('No profile: runs and builds use the project as it is, with no --dart-define-from-file.'),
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

/// The profile's files and run configurations.
class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.state, required this.profile});

  final RunnerState state;
  final Profile profile;

  Future<void> _open(BuildContext context, OpenItem item) async {
    if (state.open == item) return;
    if (await confirmLeaveFile(context, state)) await state.openItem(item);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final applied = state.profiles?.applied == profile.name;
    Widget section(String title, String tooltip, VoidCallback onAdd) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.primary, letterSpacing: 1),
            ),
          ),
          IconButton(tooltip: tooltip, onPressed: onAdd, icon: const Icon(Icons.add, size: 18)),
        ],
      ),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        section('FILES', 'Add a file', () async {
          if (await confirmLeaveFile(context, state) && context.mounted) await addProfileFile(context, state);
        }),
        if (profile.files.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'None yet: .env, firebase_options.dart, google-services.json…',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
            ),
          ),
        for (final f in profile.files) _fileTile(context, theme, f),
        const SizedBox(height: 8),
        section('RUN CONFIGURATIONS', 'Add a run configuration', () async {
          if (await confirmLeaveFile(context, state)) state.addConfig();
        }),
        for (final c in state.configs)
          ListTile(
            dense: true,
            selected: state.open == OpenConfig(c.id),
            selectedTileColor: theme.colorScheme.secondaryContainer.withValues(alpha: 0.5),
            leading: Icon(c.isRun ? Icons.play_arrow_outlined : Icons.build_outlined, size: 20),
            title: Text(c.name.isEmpty ? '(unnamed)' : c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(
              [
                c.isRun ? c.mode : '${c.platform} · ${c.mode}',
                if (c.flavor.isNotEmpty) c.flavor,
                if (c.defineFiles.isNotEmpty) c.defineFiles.join(', '),
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: state.runConfig?.id == c.id
                ? Tooltip(
                    message: 'Run (F5) starts this one',
                    child: Icon(Icons.star, size: 16, color: theme.colorScheme.primary),
                  )
                : null,
            onTap: () => _open(context, OpenConfig(c.id)),
          ),
        const Divider(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                applied
                    ? 'This profile\'s files are in the project now.'
                    : 'Runs and builds write these files into the project first; the project\'s own versions '
                          'come back when you use a profile without them.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
              ),
              if (profile.files.isNotEmpty)
                TextButton.icon(
                  onPressed: () => state.applyFiles(),
                  icon: const Icon(Icons.download_done_outlined, size: 18),
                  label: const Text('Apply files to project now'),
                ),
              if (state.profiles?.applied != null)
                TextButton.icon(
                  onPressed: () => state.applyFiles(restore: true),
                  icon: const Icon(Icons.restore, size: 18),
                  label: const Text('Restore project files'),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _fileTile(BuildContext context, ThemeData theme, ProfileFile f) {
    final (IconData icon, Color color, String status) = f.sameAsProject
        ? (Icons.check_circle_outline, theme.colorScheme.primary, 'Same as the project\'s file')
        : f.inProject
        ? (Icons.swap_horiz, theme.colorScheme.tertiary, 'Differs from the project\'s file (written at the next run)')
        : (Icons.add_circle_outline, theme.colorScheme.tertiary, 'Not in the project (written at the next run)');
    final open = state.open == OpenFile(f.path);
    return ListTile(
      dense: true,
      selected: open,
      selectedTileColor: theme.colorScheme.secondaryContainer.withValues(alpha: 0.5),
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
        [
          if (f.isEnv) 'env',
          _size(f.size),
          if (state.configs.any((c) => c.defineFiles.contains(f.path))) 'dart-define',
        ].join(' · '),
      ),
      trailing: PopupMenuButton<String>(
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
      onTap: () => _open(context, OpenFile(f.path)),
    );
  }
}

/// A run configuration's form, with the command it runs.
class _ConfigEditor extends StatefulWidget {
  const _ConfigEditor({super.key, required this.state, required this.config});

  final RunnerState state;
  final RunConfig config;

  @override
  State<_ConfigEditor> createState() => _ConfigEditorState();
}

class _ConfigEditorState extends State<_ConfigEditor> {
  late final _name = TextEditingController(text: widget.config.name);
  late final _target = TextEditingController(text: widget.config.target);
  late final _flavor = TextEditingController(text: widget.config.flavor);
  late final _args = TextEditingController(text: widget.config.extraArgs.join(' '));

  RunnerState get state => widget.state;
  RunConfig get c => widget.config;

  @override
  void dispose() {
    for (final t in [_name, _target, _flavor, _args]) {
      t.dispose();
    }
    super.dispose();
  }

  void _set(RunConfig next) => state.updateConfig(next);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = state.status;
    final files = state.loaded?.files ?? const <ProfileFile>[];
    final label = theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.outline);
    Widget field(String title, Widget child) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: label),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
    final devices = state.devices;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _name,
                style: theme.textTheme.titleMedium,
                decoration: const InputDecoration(labelText: 'Name'),
                onChanged: (v) => _set(c.copyWith(name: v)),
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              onPressed: () => state.start(c),
              icon: Icon(c.isRun ? Icons.play_arrow : Icons.build_outlined, size: 18),
              label: Text(c.isRun ? 'Run' : 'Build'),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Use for Run (F5)',
              onPressed: () => state.pickRunConfig(c.id),
              icon: Icon(state.runConfig?.id == c.id ? Icons.star : Icons.star_border),
            ),
            IconButton(
              tooltip: 'Duplicate',
              onPressed: () => state.addConfig(from: c),
              icon: const Icon(Icons.copy_outlined),
            ),
            IconButton(
              tooltip: 'Delete',
              onPressed: () => state.removeConfig(c.id),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 24,
          runSpacing: 16,
          children: [
            field(
              'Command',
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'run',
                    icon: Icon(Icons.play_arrow_outlined, size: 18),
                    label: Text('flutter run'),
                  ),
                  ButtonSegment(
                    value: 'build',
                    icon: Icon(Icons.build_outlined, size: 18),
                    label: Text('flutter build'),
                  ),
                ],
                selected: {c.kind},
                showSelectedIcon: false,
                onSelectionChanged: (s) => _set(c.copyWith(kind: s.first)),
              ),
            ),
            field(
              'Mode',
              SegmentedButton<String>(
                segments: [
                  for (final m in status?.modes ?? const ['debug', 'profile', 'release'])
                    ButtonSegment(value: m, label: Text(m)),
                ],
                selected: {c.mode},
                showSelectedIcon: false,
                onSelectionChanged: (s) => _set(c.copyWith(mode: s.first)),
              ),
            ),
            if (c.isRun)
              field(
                'Device',
                DropdownButton<String>(
                  value: c.device,
                  isDense: true,
                  items: [
                    const DropdownMenuItem(value: '', child: Text('The toolbar\'s device')),
                    for (final d in devices) DropdownMenuItem(value: d.id, child: Text(d.name)),
                    if (c.device.isNotEmpty && !devices.any((d) => d.id == c.device))
                      DropdownMenuItem(value: c.device, child: Text('${c.device} (not connected)')),
                  ],
                  onChanged: (d) => _set(c.copyWith(device: d ?? '')),
                ),
              )
            else
              field(
                'Platform',
                DropdownButton<String>(
                  value: c.platform,
                  isDense: true,
                  items: [
                    for (final p in status?.buildPlatforms ?? const ['apk']) DropdownMenuItem(value: p, child: Text(p)),
                  ],
                  onChanged: (p) => _set(c.copyWith(platform: p)),
                ),
              ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _target,
                style: mono,
                decoration: const InputDecoration(labelText: 'Entry point (-t)', hintText: 'lib/main.dart'),
                onChanged: (v) => _set(c.copyWith(target: v.trim())),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _flavor,
                style: mono,
                decoration: const InputDecoration(labelText: 'Flavor (--flavor)', hintText: 'none'),
                onChanged: (v) => _set(c.copyWith(flavor: v.trim())),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        field(
          'Pass with --dart-define-from-file',
          files.isEmpty
              ? Text('The profile has no files yet.', style: theme.textTheme.bodySmall)
              : Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in files.where((f) => !f.binary))
                      FilterChip(
                        label: Text(f.path, style: mono.copyWith(fontSize: 12)),
                        selected: c.defineFiles.contains(f.path),
                        onSelected: (on) => _set(
                          c.copyWith(
                            defineFiles: on ? [...c.defineFiles, f.path] : [...c.defineFiles.where((p) => p != f.path)],
                          ),
                        ),
                      ),
                  ],
                ),
        ),
        TextField(
          controller: _args,
          style: mono,
          decoration: const InputDecoration(
            labelText: 'Extra arguments',
            hintText: '--no-pub --dart-define=FOO=bar',
            helperText: 'Separated by spaces',
          ),
          onChanged: (v) => _set(c.copyWith(extraArgs: v.split(RegExp(r'\s+')).where((a) => a.isNotEmpty).toList())),
        ),
        const SizedBox(height: 24),
        Text('Runs', style: label),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
          ),
          child: SelectableText(
            'Writes ${files.length} file${files.length == 1 ? '' : 's'} into the project, then:\n'
            '${c.command(device: state.device)}',
            style: mono.copyWith(fontSize: 12),
          ),
        ),
      ],
    );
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
