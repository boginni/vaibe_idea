import 'package:flutter/material.dart';

import 'feature_draft.dart';
import 'setup_api.dart';

const mono = TextStyle(fontFamily: 'CodeMono', fontFamilyFallback: ['monospace']);

/// The options of one presenter feature. [forApp] hides what app setup
/// decides itself (group, registration).
class FeatureForm extends StatelessWidget {
  const FeatureForm({super.key, required this.draft, required this.api, required this.project, this.forApp = false});

  final FeatureDraft draft;
  final SetupApi api;
  final ProjectInfo project;
  final bool forApp;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) {
        final d = draft;
        final group = project.groups.where((g) => g.id == d.group).firstOrNull;
        final snake = snakeCase(d.name.trim());
        final segment = d.basePath.trim().isEmpty ? snake : d.basePath.trim();
        final url = forApp || group == null ? '/$segment' : '${group.path == '/' ? '' : group.path}/$segment';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Section(
              title: forApp ? 'Home feature' : 'Feature',
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _Text(
                        key: ValueKey(('name', d.revision)),
                        label: 'Name (PascalCase)',
                        hint: 'PdvVisitaMaterial',
                        initial: d.name,
                        onChanged: (v) => d
                          ..name = v
                          ..changed(),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 200,
                      child: _Text(
                        key: ValueKey(('path', d.revision)),
                        label: 'Path segment',
                        hint: snake.isEmpty ? 'snake_case name' : snake,
                        initial: d.basePath,
                        onChanged: (v) => d
                          ..basePath = v
                          ..changed(),
                      ),
                    ),
                  ],
                ),
                if (!forApp) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: project.groups.any((g) => g.id == d.group) ? d.group : null,
                    decoration: const InputDecoration(labelText: 'Inside route group'),
                    items: [
                      for (final g in project.groups)
                        DropdownMenuItem(
                          value: g.id,
                          child: Text('${g.label}   ${g.path}', overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => d
                      ..group = v ?? 'core'
                      ..changed(),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  'URL: $url${d.params.isEmpty ? '' : '?${d.params.where((p) => p.name.isNotEmpty).map((p) => '${p.name}=…').join('&')}'}'
                  '${group == null || forApp ? '' : '   ·   folder: ${group.featuresDir}/$snake/'}',
                  style: TextStyle(color: Theme.of(context).colorScheme.outline, fontSize: 12.5),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: d.isGroup,
                  title: const Text('Route group'),
                  subtitle: const Text('Can hold child routes (like Shell): generates <name>_routes.dart'),
                  onChanged: (v) => d
                    ..isGroup = v
                    ..changed(),
                ),
                if (!forApp)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: d.register,
                    title: const Text('Register the route'),
                    subtitle: Text('Adds it to ${group?.file.split('/').last ?? 'the group'}\'s routes list'),
                    onChanged: (v) => d
                      ..register = v
                      ..changed(),
                  ),
              ],
            ),
            _Section(
              title: 'Route parameters',
              subtitle: 'Query parameters; parsed in the route config, passed to the page and to load()',
              children: [
                for (final p in d.params) _ParamRow(key: ObjectKey(p), param: p, draft: d),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => d
                      ..params.add(ParamDraft())
                      ..changed(),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add parameter'),
                  ),
                ),
              ],
            ),
            _Section(
              title: 'Store',
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'states', label: Text('States'), icon: Icon(Icons.account_tree_outlined)),
                    ButtonSegment(value: 'values', label: Text('Values'), icon: Icon(Icons.data_object)),
                    ButtonSegment(value: 'both', label: Text('States + values'), icon: Icon(Icons.join_inner)),
                  ],
                  selected: {d.kind},
                  onSelectionChanged: (s) => d
                    ..kind = s.single
                    ..changed(),
                ),
                const SizedBox(height: 6),
                Text(switch (d.kind) {
                  'states' => 'A sealed state class; the page switches on it (like the generate script).',
                  'values' => 'Fields with getters/setters that notify (like AppStore); one page.',
                  _ => 'Fields and a sealed state (like PdvFotosDropdownsStore); state pages also get the store.',
                }, style: TextStyle(color: Theme.of(context).colorScheme.outline, fontSize: 12.5)),
                if (d.kind != 'values') ...[const SizedBox(height: 12), _States(draft: d)],
                if (d.kind != 'states') ...[
                  const SizedBox(height: 12),
                  Text('Values', style: Theme.of(context).textTheme.labelLarge),
                  for (final v in d.values)
                    _FieldRow(key: ObjectKey(v), field: v, list: d.values, draft: d, withInitial: true),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => d
                        ..values.add(FieldDraft())
                        ..changed(),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add value'),
                    ),
                  ),
                ],
              ],
            ),
            _Section(
              title: 'Controller dependencies',
              subtitle: project.hasCoreDependencies || forApp
                  ? 'Constructor parameters, resolved in the route with CoreDependencies.get()'
                  : 'This project has no CoreDependencies, so dependencies can\'t be injected',
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final dep in d.dependencies)
                      InputChip(
                        label: Text(dep, style: mono),
                        onDeleted: () => d
                          ..dependencies.remove(dep)
                          ..changed(),
                      ),
                  ],
                ),
                if (project.hasCoreDependencies && !forApp) _DependencyField(api: api, draft: d),
              ],
            ),
            _Section(
              title: 'Pages',
              children: [
                if (d.kind != 'values')
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: d.useGeneric,
                    onChanged: project.hasGenericPages || forApp
                        ? (v) => d
                            ..useGeneric = v ?? false
                            ..changed()
                        : null,
                    title: const Text('Use the generic loading/failure pages'),
                    subtitle: Text(
                      project.hasGenericPages || forApp
                          ? 'GenericLoadingStatePage / GenericFailureStatePage instead of feature files'
                          : 'Not found in this project',
                    ),
                  ),
                const SizedBox(height: 8),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Single layout'), icon: Icon(Icons.crop_portrait)),
                    ButtonSegment(value: true, label: Text('Responsive'), icon: Icon(Icons.devices)),
                  ],
                  selected: {d.responsive},
                  onSelectionChanged: (s) {
                    if (s.single && !project.hasResponsiveBuilder && !forApp) return;
                    d
                      ..responsive = s.single
                      ..changed();
                  },
                ),
                if (!project.hasResponsiveBuilder && !forApp)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Responsive needs ResponsiveBuilder (App setup adds it).',
                      style: TextStyle(color: Theme.of(context).colorScheme.outline, fontSize: 12.5),
                    ),
                  ),
                if (d.responsive) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final s in layoutSizes)
                        FilterChip(
                          label: Text(switch (s) {
                            'phone' => 'Phone (≥300)',
                            'tablet' => 'Tablet (≥720)',
                            'desktop' => 'Desktop / web (≥1024)',
                            'wide' => 'Wide (≥1440)',
                            _ => 'Ultra wide (≥1920)',
                          }),
                          selected: d.sizes.contains(s),
                          onSelected: s == 'phone'
                              ? null
                              : (on) {
                                  on ? d.sizes.add(s) : d.sizes.remove(s);
                                  d.changed();
                                },
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Each layout gets pages/<size>/ with its own page and state widgets; '
                    'bigger screens fall back to the next smaller layout.',
                    style: TextStyle(color: Theme.of(context).colorScheme.outline, fontSize: 12.5),
                  ),
                ],
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.subtitle});

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
            if (subtitle case final s?)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(s, style: TextStyle(color: theme.colorScheme.outline, fontSize: 12.5)),
              ),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _Text extends StatelessWidget {
  const _Text({
    super.key,
    required this.label,
    required this.initial,
    required this.onChanged,
    this.hint,
    this.monospace = false,
  });

  final String label;
  final String? hint;
  final String initial;
  final ValueChanged<String> onChanged;
  final bool monospace;

  @override
  Widget build(BuildContext context) => TextFormField(
    initialValue: initial,
    style: monospace ? mono.copyWith(fontSize: 13) : null,
    decoration: InputDecoration(labelText: label, hintText: hint),
    onChanged: onChanged,
  );
}

class _ParamRow extends StatelessWidget {
  const _ParamRow({super.key, required this.param, required this.draft});

  final ParamDraft param;
  final FeatureDraft draft;

  @override
  Widget build(BuildContext context) {
    final p = param;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: _Text(
              label: 'Name',
              hint: 'farmaciaId',
              initial: p.name,
              monospace: true,
              onChanged: (v) {
                p.name = v;
                draft.changed();
              },
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 110,
            child: DropdownButtonFormField<String>(
              initialValue: p.type,
              decoration: const InputDecoration(labelText: 'Type'),
              items: [
                for (final t in const ['String', 'int', 'num', 'double', 'bool'])
                  DropdownMenuItem(value: t, child: Text(t)),
              ],
              onChanged: (v) {
                p.type = v ?? 'String';
                draft.changed();
              },
            ),
          ),
          const SizedBox(width: 4),
          Tooltip(
            message: 'Required: the route rejects URLs without it',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Checkbox(
                  value: p.required,
                  onChanged: (v) {
                    p.required = v ?? true;
                    draft.changed();
                  },
                ),
                const Text('required'),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Remove',
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => draft
              ..params.remove(p)
              ..changed(),
          ),
        ],
      ),
    );
  }
}

class _FieldRow extends StatelessWidget {
  const _FieldRow({super.key, required this.field, required this.list, required this.draft, this.withInitial = false});

  final FieldDraft field;
  final List<FieldDraft> list;
  final FeatureDraft draft;
  final bool withInitial;

  @override
  Widget build(BuildContext context) {
    final f = field;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: _Text(
              label: 'Name',
              initial: f.name,
              monospace: true,
              onChanged: (v) {
                f.name = v;
                draft.changed();
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _Text(
              label: 'Type',
              hint: 'List<PdvModel>',
              initial: f.type,
              monospace: true,
              onChanged: (v) {
                f.type = v;
                draft.changed();
              },
            ),
          ),
          if (withInitial) ...[
            const SizedBox(width: 8),
            Expanded(
              child: _Text(
                label: 'Initial value',
                hint: 'default',
                initial: f.initial,
                monospace: true,
                onChanged: (v) {
                  f.initial = v;
                  draft.changed();
                },
              ),
            ),
          ],
          IconButton(
            tooltip: 'Remove',
            icon: const Icon(Icons.close, size: 18),
            onPressed: () {
              list.remove(f);
              draft.changed();
            },
          ),
        ],
      ),
    );
  }
}

/// Preset state chips, custom states, and the fields of each state.
class _States extends StatelessWidget {
  const _States({required this.draft});

  final FeatureDraft draft;

  @override
  Widget build(BuildContext context) {
    final d = draft;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('States', style: theme.textTheme.labelLarge),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final s in presetStates)
              Tooltip(
                message: presetHelp[s]!,
                child: FilterChip(label: Text(s), selected: d.hasState(s), onSelected: (_) => d.togglePreset(s)),
              ),
            ActionChip(
              avatar: const Icon(Icons.add, size: 16),
              label: const Text('Custom state'),
              onPressed: () => d
                ..states.add(StateDraft(''))
                ..changed(),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (d.states.isNotEmpty)
          Text(
            'The first state (${d.states.first.name.isEmpty ? '…' : d.states.first.name}) is the store\'s starting value. '
            'Each state other than initial gets a page widget.',
            style: TextStyle(color: theme.colorScheme.outline, fontSize: 12.5),
          ),
        for (final s in d.states)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
            decoration: BoxDecoration(
              border: Border.all(color: theme.colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (presetStates.contains(s.name))
                      Expanded(
                        child: Text(s.name, style: mono.copyWith(fontWeight: FontWeight.w600)),
                      )
                    else
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: _Text(
                            key: ObjectKey(s),
                            label: 'Custom state name',
                            hint: 'partiallyLoaded',
                            initial: s.name,
                            monospace: true,
                            onChanged: (v) {
                              s.name = v;
                              d.changed();
                            },
                          ),
                        ),
                      ),
                    TextButton.icon(
                      onPressed: () {
                        s.fields.add(FieldDraft());
                        d.changed();
                      },
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Field'),
                    ),
                    IconButton(
                      tooltip: 'Remove state',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => d
                        ..states.remove(s)
                        ..changed(),
                    ),
                  ],
                ),
                for (final f in s.fields) _FieldRow(key: ObjectKey(f), field: f, list: s.fields, draft: d),
              ],
            ),
          ),
      ],
    );
  }
}

/// Type search over the project's classes.
class _DependencyField extends StatefulWidget {
  const _DependencyField({required this.api, required this.draft});

  final SetupApi api;
  final FeatureDraft draft;

  @override
  State<_DependencyField> createState() => _DependencyFieldState();
}

class _DependencyFieldState extends State<_DependencyField> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  FeatureDraft get draft => widget.draft;

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add(String name) {
    if (RegExp(r'^[A-Z]\w*$').hasMatch(name) && !draft.dependencies.contains(name)) {
      draft
        ..dependencies.add(name)
        ..changed();
    }
    _controller.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: RawAutocomplete<({String name, String from})>(
        textEditingController: _controller,
        focusNode: _focus,
        displayStringForOption: (o) => o.name,
        optionsBuilder: (value) async {
          final q = value.text.trim();
          if (q.length < 2) return const [];
          try {
            return [
              for (final t in await widget.api.types(q))
                if (!draft.dependencies.contains(t.name)) t,
            ];
          } catch (_) {
            return const [];
          }
        },
        onSelected: (o) => _add(o.name),
        fieldViewBuilder: (context, controller, focus, onSubmit) => TextField(
          controller: controller,
          focusNode: focus,
          style: mono.copyWith(fontSize: 13),
          decoration: const InputDecoration(
            labelText: 'Add a dependency',
            hintText: 'PdvRepository',
            prefixIcon: Icon(Icons.search, size: 18),
          ),
          onSubmitted: (v) => _add(v.trim()),
        ),
        optionsViewBuilder: (context, onSelected, options) => Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260, maxWidth: 480),
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                children: [
                  for (final o in options)
                    ListTile(
                      dense: true,
                      title: Text(o.name, style: mono),
                      subtitle: Text(o.from, overflow: TextOverflow.ellipsis),
                      onTap: () => onSelected(o),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
