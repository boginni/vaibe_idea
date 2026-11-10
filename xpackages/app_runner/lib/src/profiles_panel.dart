import 'package:flutter/material.dart';

import 'runner_api.dart';
import 'runner_state.dart';

const categoryLabels = {
  'debug': 'Debug',
  'feature': 'Feature tests',
  'test': 'Test / QA',
  'release': 'Release',
  'other': 'Other',
};

const categoryIcons = {
  'debug': Icons.bug_report_outlined,
  'feature': Icons.science_outlined,
  'test': Icons.fact_check_outlined,
  'release': Icons.rocket_launch_outlined,
  'other': Icons.folder_outlined,
};

/// Asks what to do with unsaved edits. False: stay.
Future<bool> confirmLeave(BuildContext context, RunnerState state) async {
  if (!state.dirty) return true;
  final choice = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Save "${state.selected}"?'),
      content: const Text('The profile has unsaved changes.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(context, 'discard'), child: const Text('Discard')),
        FilledButton(onPressed: () => Navigator.pop(context, 'save'), child: const Text('Save')),
      ],
    ),
  );
  if (choice == 'save') return state.save();
  return choice == 'discard';
}

/// Env profiles grouped by category, plus the project's own `.env` and
/// "no env". Selecting one makes it the profile runs and builds use.
class ProfilesPanel extends StatelessWidget {
  const ProfilesPanel({super.key, required this.state});

  final RunnerState state;

  Future<void> _select(BuildContext context, String? name) async {
    if (name == state.selected) return;
    if (await confirmLeave(context, state)) await state.select(name);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final list = state.profiles;
    final byCategory = <String, List<ProfileSummary>>{};
    for (final p in list?.profiles ?? const <ProfileSummary>[]) {
      byCategory.putIfAbsent(categoryLabels.containsKey(p.category) ? p.category : 'other', () => []).add(p);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
          child: Row(
            children: [
              Expanded(child: Text('Env profiles', style: theme.textTheme.titleSmall)),
              IconButton(
                tooltip: 'New profile',
                onPressed: () => _newProfile(context),
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            children: [
              if (list != null && list.profiles.isEmpty) _EmptyHint(state: state, onNew: () => _newProfile(context)),
              for (final category in categoryLabels.keys)
                if (byCategory[category] case final profiles?) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text(
                      categoryLabels[category]!.toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.primary, letterSpacing: 1),
                    ),
                  ),
                  for (final p in profiles)
                    _ProfileTile(
                      icon: categoryIcons[category]!,
                      title: p.name,
                      subtitle: [
                        if (p.description.isNotEmpty) p.description,
                        '${p.enabled} variable${p.enabled == 1 ? '' : 's'}',
                      ].join(' · '),
                      selected: state.selected == p.name,
                      dirty: state.selected == p.name && state.dirty,
                      onTap: () => _select(context, p.name),
                      menu: _menu(context, p),
                    ),
                ],
              const Divider(height: 24),
              if (list?.rootEnv == true)
                _ProfileTile(
                  icon: Icons.description_outlined,
                  title: '.env',
                  subtitle: 'The project\'s own file (CI, IDE run config)',
                  selected: state.selected == rootEnv,
                  dirty: state.selected == rootEnv && state.dirty,
                  onTap: () => _select(context, rootEnv),
                ),
              _ProfileTile(
                icon: Icons.block,
                title: 'No env',
                subtitle: 'Run without --dart-define-from-file',
                selected: state.selected == null,
                onTap: () => _select(context, null),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Profiles are .env files in .envs/ (git-ignored), so they can also be used as\n'
                  '--dart-define-from-file=.envs/<name>.env',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _menu(BuildContext context, ProfileSummary p) => PopupMenuButton<String>(
    icon: const Icon(Icons.more_vert, size: 18),
    tooltip: 'More',
    onSelected: (action) async {
      switch (action) {
        case 'duplicate':
          await _newProfile(context, from: p);
        case 'root':
          final ok = await _confirm(
            context,
            'Copy "${p.name}" to .env?',
            'Overwrites the project\'s .env (what CI and the IDE run configuration read). '
                'The current one is kept in .envs/.env.backup.',
            'Copy',
          );
          if (ok) await state.applyToRoot(p.name);
        case 'delete':
          final ok = await _confirm(context, 'Delete "${p.name}"?', 'Deletes ${p.file}.', 'Delete');
          if (ok) await state.delete(p.name);
      }
    },
    itemBuilder: (context) => const [
      PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
      PopupMenuItem(value: 'root', child: Text('Copy to project .env')),
      PopupMenuItem(value: 'delete', child: Text('Delete')),
    ],
  );

  Future<bool> _confirm(BuildContext context, String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
          ],
        ),
      ) ??
      false;

  Future<void> _newProfile(BuildContext context, {ProfileSummary? from}) async {
    if (!await confirmLeave(context, state)) return;
    if (!context.mounted) return;
    final list = state.profiles;
    final sources = <String, String>{
      '': 'Empty',
      if (list?.rootEnv == true) rootEnv: 'Copy of .env',
      if (list?.example == true) '.env.example': 'Copy of .env.example',
      for (final p in list?.profiles ?? const <ProfileSummary>[]) p.name: 'Copy of ${p.name}',
    };
    final result = await showDialog<({String name, String from, String category, String description})>(
      context: context,
      builder: (context) => _NewProfileDialog(
        sources: sources,
        from: from?.name ?? (list?.rootEnv == true ? rootEnv : ''),
        category: from?.category ?? 'debug',
        name: from == null ? '' : '${from.name}-copy',
      ),
    );
    if (result == null) return;
    await state.create(
      result.name,
      from: result.from.isEmpty ? null : result.from,
      category: result.category,
      description: result.description,
    );
  }
}

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.dirty = false,
    this.menu,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final bool dirty;
  final VoidCallback onTap;
  final Widget? menu;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    selected: selected,
    selectedTileColor: Theme.of(context).colorScheme.secondaryContainer.withValues(alpha: 0.5),
    leading: Icon(icon, size: 20),
    title: Text(dirty ? '$title •' : title, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
    trailing: menu,
    onTap: onTap,
  );
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.state, required this.onNew});

  final RunnerState state;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('No profiles yet. Make one per situation: local debug, a feature you are testing, '
            'QA, release…'),
        const SizedBox(height: 12),
        if (state.profiles?.rootEnv == true)
          FilledButton.tonalIcon(
            onPressed: () => state.create('debug', from: rootEnv, category: 'debug', description: 'From .env'),
            icon: const Icon(Icons.content_copy, size: 18),
            label: const Text('Start from .env as "debug"'),
          ),
        TextButton(onPressed: onNew, child: const Text('New profile…')),
      ],
    ),
  );
}

class _NewProfileDialog extends StatefulWidget {
  const _NewProfileDialog({required this.sources, required this.from, required this.category, required this.name});

  final Map<String, String> sources;
  final String from;
  final String category;
  final String name;

  @override
  State<_NewProfileDialog> createState() => _NewProfileDialogState();
}

class _NewProfileDialogState extends State<_NewProfileDialog> {
  late final _name = TextEditingController(text: widget.name);
  final _description = TextEditingController();
  late String _from = widget.sources.containsKey(widget.from) ? widget.from : '';
  late String _category = widget.category;

  static final _valid = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$');

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  bool get _ok => _valid.hasMatch(_name.text) && !_name.text.endsWith('.env');

  void _submit() {
    if (!_ok) return;
    Navigator.pop(context, (name: _name.text, from: _from, category: _category, description: _description.text));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New env profile'),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Name',
              hintText: 'e.g. debug, checkin-feature, release',
              errorText: _name.text.isEmpty || _ok ? null : 'Letters, digits, "_", "-" and "." only',
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            decoration: const InputDecoration(labelText: 'Description (optional)'),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _category,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: [
                    for (final MapEntry(:key, :value) in categoryLabels.entries)
                      DropdownMenuItem(value: key, child: Text(value)),
                  ],
                  onChanged: (v) => setState(() => _category = v ?? _category),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _from,
                  decoration: const InputDecoration(labelText: 'Start from'),
                  items: [
                    for (final MapEntry(:key, :value) in widget.sources.entries)
                      DropdownMenuItem(value: key, child: Text(value, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() => _from = v ?? ''),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _ok ? _submit : null, child: const Text('Create')),
    ],
  );
}
