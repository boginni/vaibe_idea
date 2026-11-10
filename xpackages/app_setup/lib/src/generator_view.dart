import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'feature_form.dart' show mono;
import 'setup_api.dart';

/// A form on the left, the files it would generate on the right (refreshed as
/// the form changes), and the button that writes them.
class GeneratorView extends StatefulWidget {
  const GeneratorView({
    super.key,
    required this.api,
    required this.app,
    required this.listenable,
    required this.spec,
    required this.form,
    required this.createLabel,
    required this.onCreated,
    this.warning,
    this.waitingFor,
    this.blocked = false,
  });

  final SetupApi api;

  /// App setup (true) or a feature (false).
  final bool app;
  final Listenable listenable;
  final Map<String, Object?> Function() spec;
  final Widget form;
  final String createLabel;
  final ValueChanged<Created> onCreated;

  /// Shown above the create button (e.g. "already set up").
  final String? warning;

  /// Preview only: [warning] says why nothing can be written.
  final bool blocked;

  /// What the form still needs before a preview makes sense, or null.
  final String? Function()? waitingFor;

  @override
  State<GeneratorView> createState() => _GeneratorViewState();
}

class _GeneratorViewState extends State<GeneratorView> {
  Preview? _preview;
  String? _error;
  String? _shown;
  bool _busy = false;
  bool _overwrite = false;
  Timer? _debounce;
  int _request = 0;

  String? _waiting;

  /// Result of the last create.
  Created? _created;

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_schedule);
    _refresh();
  }

  @override
  void didUpdateWidget(GeneratorView old) {
    super.didUpdateWidget(old);
    if (old.listenable != widget.listenable) {
      old.listenable.removeListener(_schedule);
      widget.listenable.addListener(_schedule);
    }
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_schedule);
    _debounce?.cancel();
    super.dispose();
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _refresh);
  }

  Future<void> _refresh() async {
    final id = ++_request;
    if (widget.waitingFor?.call() case final waiting?) {
      setState(() {
        _preview = null;
        _error = null;
        _waiting = waiting;
      });
      return;
    }
    if (_waiting != null) setState(() => _waiting = null);
    try {
      final preview = await widget.api.preview(app: widget.app, spec: widget.spec());
      if (!mounted || id != _request) return;
      setState(() {
        _preview = preview;
        _error = null;
        if (!preview.files.any((f) => f.path == _shown)) _shown = preview.files.firstOrNull?.path;
      });
    } catch (e) {
      if (!mounted || id != _request) return;
      setState(() => _error = '$e');
    }
  }

  Future<void> _create() async {
    setState(() => _busy = true);
    try {
      final created = await widget.api.create(app: widget.app, spec: widget.spec(), overwrite: _overwrite);
      if (!mounted) return;
      setState(() => _created = created);
      widget.onCreated(created);
      await _refresh();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preview = _preview;
    final existing = preview?.files.where((f) => f.action == 'replace').toList() ?? const [];
    final canCreate =
        !widget.blocked &&
        !_busy &&
        _error == null &&
        preview != null &&
        (existing.isEmpty || _overwrite || widget.app);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 600,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 8), children: [widget.form]),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.warning case final w?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(w, style: const TextStyle(color: Colors.amber)),
                      ),
                    Row(
                      children: [
                        if (existing.isNotEmpty && !widget.app)
                          Expanded(
                            child: CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              value: _overwrite,
                              onChanged: (v) => setState(() => _overwrite = v ?? false),
                              title: Text('Replace ${existing.length} existing file${existing.length == 1 ? '' : 's'}'),
                            ),
                          )
                        else
                          Expanded(
                            child: Text(
                              preview == null ? '' : '${preview.files.length} files',
                              style: TextStyle(color: theme.colorScheme.outline),
                            ),
                          ),
                        FilledButton.icon(
                          onPressed: canCreate ? _create : null,
                          icon: _busy
                              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.auto_fix_high, size: 18),
                          label: Text(widget.createLabel),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(child: _previewPane(theme)),
      ],
    );
  }

  Widget _previewPane(ThemeData theme) {
    final preview = _preview;
    final created = _created;
    final file = preview?.files.where((f) => f.path == _shown).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error case final e?)
          Container(
            color: theme.colorScheme.errorContainer,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Text(e),
          ),
        if (created != null)
          Container(
            color: theme.colorScheme.secondaryContainer,
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    [
                      'Wrote ${created.written.length} files'
                          '${created.formatted ? ' and formatted them.' : '; dart format failed:\n${created.formatOutput}'}',
                      ...created.notes,
                    ].join('\n'),
                  ),
                ),
                IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => _created = null)),
              ],
            ),
          ),
        if (preview != null && preview.notes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(preview.notes.join('\n'), style: const TextStyle(color: Colors.amber)),
          ),
        Expanded(
          child: preview == null
              ? Center(
                  child: _waiting != null
                      ? Text(_waiting!, style: TextStyle(color: theme.colorScheme.outline))
                      : _error == null
                      ? const CircularProgressIndicator()
                      : const SizedBox(),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 330,
                      child: ListView(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        children: [
                          for (final f in preview.files)
                            ListTile(
                              dense: true,
                              selected: f.path == _shown,
                              leading: _ActionBadge(action: f.action),
                              title: Text(f.path.split('/').last, overflow: TextOverflow.ellipsis),
                              subtitle: Text(
                                f.path.substring(0, f.path.lastIndexOf('/') + 1),
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11),
                              ),
                              onTap: () => setState(() => _shown = f.path),
                            ),
                        ],
                      ),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: file == null
                          ? const SizedBox()
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                                  child: Row(
                                    children: [
                                      Expanded(child: SelectableText(file.path, style: theme.textTheme.titleSmall)),
                                      IconButton(
                                        tooltip: 'Copy',
                                        icon: const Icon(Icons.copy, size: 18),
                                        onPressed: () => Clipboard.setData(ClipboardData(text: file.content)),
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: Container(
                                    margin: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.surfaceContainerLowest,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: theme.colorScheme.outlineVariant),
                                    ),
                                    child: SingleChildScrollView(
                                      padding: const EdgeInsets.all(12),
                                      child: SingleChildScrollView(
                                        scrollDirection: Axis.horizontal,
                                        child: SelectableText(
                                          file.content.isEmpty ? '(empty)' : file.content,
                                          style: mono.copyWith(fontSize: 12.5, height: 1.45),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _ActionBadge extends StatelessWidget {
  const _ActionBadge({required this.action});

  final String action;

  @override
  Widget build(BuildContext context) {
    final (color, label) = switch (action) {
      'create' => (Colors.green, 'new'),
      'modify' => (Colors.lightBlue, 'edit'),
      _ => (Colors.amber, 'replace'),
    };
    return Container(
      width: 54,
      padding: const EdgeInsets.symmetric(vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(color: color, fontSize: 11),
      ),
    );
  }
}
