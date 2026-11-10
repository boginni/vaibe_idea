import 'package:flutter/material.dart';

import '../plan_dialog.dart';
import '../state.dart';

/// Type a name + signatures; get interface, impls and DI in one go.
class NewRepositoryPage extends StatefulWidget {
  const NewRepositoryPage({super.key, required this.state, required this.onCreated});

  final ExplorerState state;

  /// Opens the new repository in the entity view.
  final ValueChanged<String> onCreated;

  @override
  State<NewRepositoryPage> createState() => _NewRepositoryPageState();
}

class _NewRepositoryPageState extends State<NewRepositoryPage> {
  final _name = TextEditingController(text: 'Customer');
  final _imports = TextEditingController(text: 'package:smartpad_models/smartpad_models.dart');
  final _members = TextEditingController(text: '''
Future<Result<List<PdvAtividadeModel>>> getAll({int page = 1})
Future<Result<void>> delete(String id)
Stream<int> watchCount()''');

  ExplorerState get state => widget.state;

  @override
  void dispose() {
    _name.dispose();
    _imports.dispose();
    _members.dispose();
    super.dispose();
  }

  Map<String, Object?> get _body => {
        'name': _name.text,
        'members': _members.text,
        'imports': _imports.text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList(),
      };

  Future<void> _preview() async {
    final plan = await state.run(() => state.api.post('/repository/new', _body));
    if (plan == null || !mounted) return;
    final applied = await showPlan(
      context,
      state,
      title: 'New ${plan['repository']}',
      plan: plan,
      apply: () => state.api.post('/repository/new', {..._body, 'apply': true}),
    );
    if (applied) widget.onCreated(plan['repository'] as String);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final recipe = state.recipe ?? const {};
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 13);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('New repository', style: t.titleLarge),
      const SizedBox(height: 4),
      Text(
        'Creates ${recipe['repositoryDir']}/<name>_repository.dart, its datasource + impls, '
        'and registers both in ${recipe['diFile']}. Return types wrapped in Result are unwrapped '
        'for the datasource and re-wrapped with try/catch in the repository impl.',
        style: t.bodySmall,
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _name,
        decoration: const InputDecoration(labelText: 'Name', helperText: 'UpperCamelCase; "Repository" is appended'),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _imports,
        style: mono,
        minLines: 1,
        maxLines: 4,
        decoration: const InputDecoration(
          labelText: 'Extra imports (one per line)',
          helperText: 'The Result import is added automatically',
        ),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _members,
        style: mono,
        minLines: 6,
        maxLines: 20,
        decoration: const InputDecoration(
          labelText: 'Members (one signature per line)',
          alignLabelWithHint: true,
          helperText: 'Methods, getters (bool get isReady) and generics are supported',
        ),
      ),
      const SizedBox(height: 16),
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton.icon(
          onPressed: state.busy ? null : _preview,
          icon: const Icon(Icons.preview),
          label: const Text('Preview'),
        ),
      ),
    ]);
  }
}
