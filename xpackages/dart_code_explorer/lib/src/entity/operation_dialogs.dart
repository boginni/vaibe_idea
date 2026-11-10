import 'package:flutter/material.dart';

const _mono = TextStyle(fontFamily: 'monospace', fontSize: 13);

/// One text field; resolves to the trimmed value, or null on cancel.
Future<String?> askText(BuildContext context,
    {required String title, required String label, String initial = '', String? helper}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 520,
        child: TextField(
          controller: controller,
          autofocus: true,
          style: _mono,
          decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 3),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Preview')),
      ],
    ),
  );
  controller.dispose();
  final v = result?.trim();
  return v == null || v.isEmpty ? null : v;
}

Future<String?> askAddMethod(BuildContext context) => askText(
      context,
      title: 'Add method',
      label: 'Signature',
      initial: 'Future<Result<void>> ',
      helper: 'Added to the interface, forwarded in the impl, and added to the datasource and every '
          'implementation (others get a throwing stub).',
    );

class RenameMethod {
  RenameMethod(this.name, this.renameDatasource);
  final String name;
  final bool renameDatasource;
}

/// [datasourceTarget] is set when the impl forwards to a datasource method
/// with a different name, so the user decides whether it follows.
Future<RenameMethod?> askRenameMethod(BuildContext context, String current, {String? datasourceTarget}) =>
    showDialog<RenameMethod>(
      context: context,
      builder: (context) => _RenameMethodDialog(current: current, datasourceTarget: datasourceTarget),
    );

class _RenameMethodDialog extends StatefulWidget {
  const _RenameMethodDialog({required this.current, this.datasourceTarget});

  final String current;
  final String? datasourceTarget;

  @override
  State<_RenameMethodDialog> createState() => _RenameMethodDialogState();
}

class _RenameMethodDialogState extends State<_RenameMethodDialog> {
  late final _name = TextEditingController(text: widget.current);
  bool _datasource = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _name.text.trim();
    if (v.isNotEmpty) Navigator.pop(context, RenameMethod(v, _datasource));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Rename ${widget.current}'),
        content: SizedBox(
          width: 480,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(
              controller: _name,
              autofocus: true,
              style: _mono,
              decoration: const InputDecoration(
                labelText: 'New name',
                helperText: 'Renamed in the interface, every impl and every call site.',
              ),
              onSubmitted: (_) => _submit(),
            ),
            if (widget.datasourceTarget case final target?)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _datasource,
                onChanged: (v) => setState(() => _datasource = v ?? false),
                title: Text('Rename datasource.$target too'),
                subtitle: const Text('The impl calls a datasource method with another name.'),
              )
            else
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('When the impl just forwards to datasource.sameName, the datasource follows.'),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _submit, child: const Text('Preview')),
        ],
      );
}

class RenameRepository {
  RenameRepository(this.name, this.renameDatasource, this.folder);
  final String name;
  final bool renameDatasource;
  final String folder;
}

Future<RenameRepository?> askRenameRepository(BuildContext context, String current, String suffix,
        {String? datasource}) =>
    showDialog<RenameRepository>(
      context: context,
      builder: (context) => _RenameRepositoryDialog(current: current, suffix: suffix, datasource: datasource),
    );

class _RenameRepositoryDialog extends StatefulWidget {
  const _RenameRepositoryDialog({required this.current, required this.suffix, this.datasource});

  final String current;
  final String suffix;
  final String? datasource;

  @override
  State<_RenameRepositoryDialog> createState() => _RenameRepositoryDialogState();
}

class _RenameRepositoryDialogState extends State<_RenameRepositoryDialog> {
  late final _name = TextEditingController(text: widget.current);
  final _folder = TextEditingController();
  bool _datasource = true;

  @override
  void dispose() {
    _name.dispose();
    _folder.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _name.text.trim();
    if (v.isNotEmpty) Navigator.pop(context, RenameRepository(v, _datasource, _folder.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Rename ${widget.current}'),
        content: SizedBox(
          width: 520,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: _name,
              autofocus: true,
              style: _mono,
              decoration: InputDecoration(
                labelText: 'New name',
                helperText: 'Classes starting with the old name are renamed (impls too); files named '
                    'after a class move with it, and every import is updated. "${widget.suffix}" is optional.',
                helperMaxLines: 3,
              ),
              onSubmitted: (_) => _submit(),
            ),
            if (widget.datasource != null)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _datasource,
                onChanged: (v) => setState(() => _datasource = v ?? false),
                title: Text('Rename ${widget.datasource} and its impls too'),
              ),
            TextField(
              controller: _folder,
              style: _mono,
              decoration: const InputDecoration(
                labelText: 'Move the interface to folder (optional)',
                hintText: 'lib/src/domain/repositories/sales',
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _submit, child: const Text('Preview')),
        ],
      );
}
