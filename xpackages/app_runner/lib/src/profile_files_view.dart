import 'package:flutter/material.dart';

import 'profile_editor.dart' show mono;
import 'runner_state.dart';

/// Files that commonly differ per environment, offered when adding one.
const _suggestions = [
  '.env',
  'lib/firebase_options.dart',
  'android/app/google-services.json',
  'ios/Runner/GoogleService-Info.plist',
  'macos/Runner/GoogleService-Info.plist',
  'firebase.json',
  'android/key.properties',
];

enum _Source { text, project, disk }

/// Asks for a project path and where the content comes from, then adds the
/// file to the selected profile.
Future<void> addProfileFile(BuildContext context, RunnerState state) async {
  final taken = {for (final f in state.loaded?.files ?? const []) f.path};
  final result = await showDialog<({String path, _Source source, String text})>(
    context: context,
    builder: (context) => _AddFileDialog(suggestions: [..._suggestions.where((s) => !taken.contains(s))]),
  );
  if (result == null) return;
  await state.putFile(
    result.path,
    text: result.source == _Source.text ? result.text : null,
    fromProject: result.source == _Source.project,
    fromPath: result.source == _Source.disk ? result.text : null,
  );
}

/// Replaces [path] of the selected profile with a file from disk.
Future<void> replaceFromDisk(BuildContext context, RunnerState state, String path) async {
  final controller = TextEditingController();
  final from = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Replace $path'),
      content: SizedBox(
        width: 480,
        child: TextField(
          controller: controller,
          autofocus: true,
          style: mono,
          decoration: const InputDecoration(labelText: 'File on disk', hintText: '~/Downloads/google-services.json'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Replace')),
      ],
    ),
  );
  controller.dispose();
  if (from != null && from.trim().isNotEmpty) await state.putFile(path, fromPath: from.trim());
}

class _AddFileDialog extends StatefulWidget {
  const _AddFileDialog({required this.suggestions});

  final List<String> suggestions;

  @override
  State<_AddFileDialog> createState() => _AddFileDialogState();
}

class _AddFileDialogState extends State<_AddFileDialog> {
  final _path = TextEditingController();
  final _text = TextEditingController();
  _Source _source = _Source.text;

  @override
  void dispose() {
    _path.dispose();
    _text.dispose();
    super.dispose();
  }

  bool get _ok => _path.text.trim().isNotEmpty && (_source != _Source.disk || _text.text.trim().isNotEmpty);

  void _submit() {
    if (_ok) Navigator.pop(context, (path: _path.text.trim(), source: _source, text: _text.text));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add a file to the profile'),
    content: SizedBox(
      width: 560,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _path,
            autofocus: true,
            style: mono,
            decoration: const InputDecoration(
              labelText: 'Path in the project',
              hintText: 'android/app/google-services.json',
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in widget.suggestions)
                ActionChip(
                  label: Text(s, style: mono.copyWith(fontSize: 11)),
                  onPressed: () => setState(() => _path.text = s),
                ),
            ],
          ),
          const SizedBox(height: 16),
          SegmentedButton<_Source>(
            segments: const [
              ButtonSegment(value: _Source.text, label: Text('New file')),
              ButtonSegment(value: _Source.project, label: Text('Copy from project')),
              ButtonSegment(value: _Source.disk, label: Text('File on disk')),
            ],
            selected: {_source},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _source = s.first),
          ),
          const SizedBox(height: 12),
          switch (_source) {
            _Source.project => const Text(
              'Copies what the project has at that path now (an empty file if it has none); edit it afterwards.',
            ),
            _Source.disk => TextField(
              controller: _text,
              style: mono,
              decoration: const InputDecoration(
                labelText: 'Absolute path',
                hintText: '~/Downloads/google-services.json',
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
            ),
            _Source.text => SizedBox(
              height: 220,
              child: TextField(
                controller: _text,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                style: mono,
                decoration: const InputDecoration(hintText: 'Content (optional: leave empty and edit it afterwards)'),
              ),
            ),
          },
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _ok ? _submit : null, child: const Text('Add')),
    ],
  );
}
