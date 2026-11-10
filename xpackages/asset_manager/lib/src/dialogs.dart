import 'package:flutter/material.dart';

final _validName = RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_. -]{0,99}$');
final _validPackage = RegExp(r'^[a-z][a-z0-9_]{0,63}$');
final _validClass = RegExp(r'^[A-Z][A-Za-z0-9]{0,63}$');

String _capitalize(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Same rule as the server: `assets/icons/home_filled.svg` → `iconsHomeFilledSvg`.
/// Used to preview the constant a rename will produce.
String constantNameFor(String path) {
  final words = path.split('/').skip(1).join('/').split(RegExp(r'[^A-Za-z0-9]+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return 'asset';
  final name = [
    words.first[0].toLowerCase() + words.first.substring(1),
    for (final w in words.skip(1)) _capitalize(w),
  ].join();
  return RegExp(r'^[0-9]').hasMatch(name) ? 'asset${_capitalize(name)}' : name;
}

/// `smartpad_assets` → `SmartpadAssets`.
String classNameFor(String package) => package.split('_').where((w) => w.isNotEmpty).map(_capitalize).join();

String? validateFileName(String? v) {
  final s = v?.trim() ?? '';
  if (s.isEmpty) return 'Required';
  if (!_validName.hasMatch(s)) return 'Letters, digits, _ . - and spaces; no slashes';
  return null;
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String message, {
  String action = 'OK',
  bool danger = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: Text(message)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error) : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Asks for one name. [preview] shows what the name turns into (e.g. the constant).
class NameDialog extends StatefulWidget {
  const NameDialog({
    super.key,
    required this.title,
    required this.label,
    this.initial = '',
    this.action = 'OK',
    this.validator = validateFileName,
    this.preview,
    this.selectBaseName = false,
  });

  final String title;
  final String label;
  final String initial;
  final String action;
  final String? Function(String?) validator;
  final String Function(String value)? preview;

  /// Pre-select the name without its extension.
  final bool selectBaseName;

  @override
  State<NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<NameDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  final _form = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    final dot = widget.initial.lastIndexOf('.');
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.selectBaseName && dot > 0 ? dot : widget.initial.length,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_form.currentState!.validate()) Navigator.pop(context, _controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: _controller,
                autofocus: true,
                decoration: InputDecoration(labelText: widget.label),
                validator: widget.validator,
                onFieldSubmitted: (_) => _submit(),
              ),
              if (widget.preview case final preview?)
                ListenableBuilder(
                  listenable: _controller,
                  builder: (context, _) => Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      preview(_controller.text.trim()),
                      style: TextStyle(color: Theme.of(context).colorScheme.outline),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: Text(widget.action)),
      ],
    );
  }
}

/// Picks the folder to move something into.
Future<String?> pickFolder(BuildContext context, List<String> folders, {required String title, String? current}) =>
    showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(title),
        children: [
          for (final f in folders)
            SimpleDialogOption(
              onPressed: f == current ? null : () => Navigator.pop(context, f),
              child: Padding(
                padding: EdgeInsets.only(left: 16.0 * (f.split('/').length - 1)),
                child: Row(
                  children: [
                    Icon(Icons.folder_outlined, size: 18, color: f == current ? Theme.of(context).disabledColor : null),
                    const SizedBox(width: 8),
                    Text(
                      f.split('/').last + (f == current ? '  (here now)' : ''),
                      style: TextStyle(color: f == current ? Theme.of(context).disabledColor : null),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );

typedef NewPackageResult = ({String name, String className, String description});

class NewPackageDialog extends StatefulWidget {
  const NewPackageDialog({super.key});

  @override
  State<NewPackageDialog> createState() => _NewPackageDialogState();
}

class _NewPackageDialogState extends State<NewPackageDialog> {
  final _name = TextEditingController();
  final _className = TextEditingController();
  final _description = TextEditingController();
  final _form = GlobalKey<FormState>();

  /// The class name follows the package name until edited.
  bool _classEdited = false;

  @override
  void dispose() {
    _name.dispose();
    _className.dispose();
    _description.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop<NewPackageResult>(context, (
      name: _name.text.trim(),
      className: _className.text.trim(),
      description: _description.text.trim().isEmpty ? 'Assets' : _description.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New asset package'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Package name',
                  hintText: 'smartpad_images',
                  prefixText: 'packages/',
                ),
                validator: (v) => _validPackage.hasMatch(v?.trim() ?? '') ? null : 'lower_snake_case',
                onChanged: (v) {
                  if (!_classEdited) _className.text = classNameFor(v.trim());
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _className,
                decoration: const InputDecoration(labelText: 'Class with the path constants'),
                validator: (v) => _validClass.hasMatch(v?.trim() ?? '') ? null : 'UpperCamelCase',
                onChanged: (_) => _classEdited = true,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _description,
                decoration: const InputDecoration(labelText: 'Description (pubspec)', hintText: 'Assets'),
                onFieldSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 12),
              Text(
                'Creates packages/<name> with assets/, a generated class exported from lib/<name>.dart, '
                'and adds it to the app\'s dependencies. Run `flutter pub get` afterwards.',
                style: TextStyle(color: Theme.of(context).colorScheme.outline),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('Create')),
      ],
    );
  }
}

String? validateClassName(String? v) => _validClass.hasMatch(v?.trim() ?? '') ? null : 'UpperCamelCase';
