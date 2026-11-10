import 'package:flutter/material.dart';

import '../app_state.dart';
import '../widgets.dart';

/// Runs shell commands in the project folder through the companion server.
class ConsolePage extends StatefulWidget {
  const ConsolePage({super.key, required this.state});

  final AppState state;

  @override
  State<ConsolePage> createState() => _ConsolePageState();
}

class _ConsolePageState extends State<ConsolePage> {
  final _command = TextEditingController();
  final _focus = FocusNode();

  AppState get state => widget.state;

  static const _quick = [
    'git status --short',
    'git diff --stat',
    'git diff -- android/app/build.gradle* linux/CMakeLists.txt',
    'flutter clean',
    'flutter build linux',
    'flutter build apk --debug',
  ];

  // Commands that throw work away: ask first.
  static const _dangerous = 'git checkout -- android ios linux && git clean -fd android ios linux';

  @override
  void dispose() {
    _command.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _run(String command) async {
    if (command.trim().isEmpty) return;
    _command.clear();
    await state.exec(command);
    _focus.requestFocus();
  }

  Future<void> _revert() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard platform changes?'),
        content: const Text('This runs:\n\n$_dangerous\n\n'
            'Every uncommitted change and untracked file under android/, ios/ and linux/ is lost.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await state.exec(_dangerous);
      await state.refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!state.execAllowed) {
      return const Center(child: Text('Shell execution is disabled on the server (--no-exec).'));
    }
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: TextField(
          controller: _command,
          focusNode: _focus,
          autofocus: true,
          style: const TextStyle(fontFamily: 'monospace'),
          decoration: InputDecoration(
            prefixText: '\$ ',
            labelText: 'Command (runs with bash -lc in ${state.projectRoot})',
            suffixIcon: IconButton(
              onPressed: state.busy ? null : () => _run(_command.text),
              icon: const Icon(Icons.play_arrow),
            ),
          ),
          onSubmitted: state.busy ? null : _run,
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Wrap(spacing: 6, runSpacing: 6, children: [
          for (final q in _quick)
            ActionChip(
              label: Text(q, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
              onPressed: state.busy ? null : () => _run(q),
            ),
          ActionChip(
            avatar: Icon(Icons.restore, size: 16, color: Theme.of(context).colorScheme.error),
            label: const Text('Revert android/ios/linux'),
            onPressed: state.busy ? null : _revert,
          ),
        ]),
      ),
      const Divider(height: 1),
      Expanded(
        child: state.history.isEmpty
            ? const Center(child: Text('No commands yet.'))
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: state.history.length,
                separatorBuilder: (_, _) => const Divider(height: 24),
                itemBuilder: (context, i) {
                  final r = state.history[i];
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SelectableText('\$ ${r.command}',
                        style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    ShellOutput(result: r),
                  ]);
                },
              ),
      ),
    ]);
  }
}
