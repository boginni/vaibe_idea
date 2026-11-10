import 'dart:async';

import 'package:flutter/material.dart';

import 'editor/code_editor.dart';
import 'editor/highlight.dart';
import 'file_panel.dart';
import 'workspace.dart';

/// Files on the left, tabs + editor in the middle, problems below.
class EditorPage extends StatefulWidget {
  const EditorPage({super.key, required this.workspace});

  final Workspace workspace;

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  bool _files = true;
  bool _problems = true;

  Workspace get ws => widget.workspace;

  Future<void> _close(Document doc) async {
    if (doc.dirty) {
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Save ${doc.name}?'),
          content: const Text('It has changes that are not saved.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(context, 'discard'), child: const Text('Discard')),
            FilledButton(onPressed: () => Navigator.pop(context, 'save'), child: const Text('Save')),
          ],
        ),
      );
      if (choice == null) return;
      if (choice == 'save') {
        try {
          await doc.save();
        } catch (e) {
          ws.report('Save failed: $e');
          return;
        }
      }
    }
    await ws.close(doc);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ws,
      builder: (context, _) {
        final doc = ws.active;
        return Scaffold(
          body: Column(
            children: [
              _toolbar(context, doc),
              if (ws.error case final e?)
                MaterialBanner(
                  content: Text(e),
                  leading: const Icon(Icons.error_outline, color: Colors.red),
                  actions: [TextButton(onPressed: ws.clearError, child: const Text('Dismiss'))],
                ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_files && ws.info != null) ...[
                      SizedBox(width: 280, child: FilePanel(workspace: ws)),
                      const VerticalDivider(width: 1),
                    ],
                    Expanded(
                      child: Column(
                        children: [
                          _tabs(context),
                          Expanded(
                            child: doc == null
                                ? _empty(context)
                                : CodeEditor(key: ObjectKey(doc), workspace: ws, document: doc),
                          ),
                          if (_problems && doc != null) _ProblemsPanel(workspace: ws, document: doc),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              ListenableBuilder(listenable: doc?.controller ?? ws, builder: (context, _) => _statusBar(context, doc)),
            ],
          ),
        );
      },
    );
  }

  Widget _toolbar(BuildContext context, Document? doc) {
    final project = ws.api.client.project;
    return Material(
      elevation: 1,
      child: SizedBox(
        height: 44,
        child: Row(
          children: [
            IconButton(
              tooltip: 'Files',
              icon: Icon(_files ? Icons.view_sidebar : Icons.view_sidebar_outlined),
              onPressed: () => setState(() => _files = !_files),
            ),
            IconButton(
              tooltip: 'Back (Alt+←)',
              icon: const Icon(Icons.arrow_back),
              onPressed: ws.canGoBack ? ws.goBack : null,
            ),
            IconButton(
              tooltip: 'Forward (Alt+→)',
              icon: const Icon(Icons.arrow_forward),
              onPressed: ws.canGoForward ? ws.goForward : null,
            ),
            const VerticalDivider(indent: 10, endIndent: 10),
            IconButton(
              tooltip: 'Save (Ctrl+S)',
              icon: const Icon(Icons.save_outlined),
              onPressed: doc != null && doc.dirty ? () => doc.save().catchError((Object e) => ws.report(e)) : null,
            ),
            IconButton(
              tooltip: 'Format (Ctrl+Shift+F)',
              icon: const Icon(Icons.format_align_left),
              onPressed: doc != null && doc.dart && !doc.readOnly
                  ? () => doc.format().catchError((Object e) => ws.report(e))
                  : null,
            ),
            IconButton(
              tooltip: 'Open in IDE',
              icon: const Icon(Icons.open_in_new),
              onPressed: doc == null || doc.readOnly
                  ? null
                  : () {
                      final text = doc.controller.text;
                      final caret = doc.controller.selection.baseOffset.clamp(0, text.length);
                      final line = '\n'.allMatches(text.substring(0, caret)).length + 1;
                      unawaited(
                        ws.api.client.openInIde(doc.path, line: line).catchError((Object e) {
                          ws.report(e);
                          return <String, Object?>{};
                        }),
                      );
                    },
            ),
            IconButton(
              tooltip: 'Problems',
              icon: Icon(_problems ? Icons.report : Icons.report_outlined),
              onPressed: () => setState(() => _problems = !_problems),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                project == null ? 'Not connected' : 'Code editor (experiment) · $project',
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            const SizedBox(width: 12),
          ],
        ),
      ),
    );
  }

  Widget _tabs(BuildContext context) {
    if (ws.documents.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 36,
      color: scheme.surfaceContainer,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final d in ws.documents)
            Listener(
              // Middle click closes, like browsers and IDEs.
              onPointerDown: (e) => e.buttons == 4 ? _close(d) : null,
              child: InkWell(
                onTap: () => ws.activate(d),
                child: Container(
                  padding: const EdgeInsets.only(left: 12, right: 4),
                  decoration: BoxDecoration(
                    color: d == ws.active ? scheme.surface : null,
                    border: Border(
                      bottom: BorderSide(color: d == ws.active ? scheme.primary : Colors.transparent, width: 2),
                    ),
                  ),
                  child: Row(
                    children: [
                      if (d.readOnly)
                        const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.lock_outline, size: 13)),
                      Tooltip(
                        message: d.path,
                        child: Text(
                          d.name,
                          style: TextStyle(fontStyle: d.readOnly ? FontStyle.italic : null, fontSize: 13),
                        ),
                      ),
                      if (d.dirty)
                        const Padding(
                          padding: EdgeInsets.only(left: 4),
                          child: Text('●', style: TextStyle(fontSize: 10)),
                        ),
                      IconButton(
                        iconSize: 14,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close),
                        onPressed: () => _close(d),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _empty(BuildContext context) {
    final t = Theme.of(context).textTheme;
    if (ws.info == null) {
      return Center(child: ws.error == null ? const CircularProgressIndicator() : const Text('Not connected.'));
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Open a file from the left', style: t.titleMedium),
          const SizedBox(height: 12),
          Text(
            'Ctrl+Space  complete      Ctrl+click / F12  go to definition\n'
            'Ctrl+S  save      Ctrl+Shift+F  format      Alt+←/→  back/forward\n'
            'Ctrl+/  comment      Ctrl+D  duplicate line      hover  type and docs',
            textAlign: TextAlign.center,
            style: t.bodySmall?.copyWith(fontFamily: EditorTheme.fontFamily, height: 1.8),
          ),
        ],
      ),
    );
  }

  Widget _statusBar(BuildContext context, Document? doc) {
    final status = ws.status;
    final t = Theme.of(context).textTheme.bodySmall;
    String? position;
    if (doc != null) {
      final text = doc.controller.text;
      final caret = doc.controller.selection.baseOffset.clamp(0, text.length);
      final before = text.substring(0, caret);
      position = 'Ln ${'\n'.allMatches(before).length + 1}, Col ${caret - before.lastIndexOf('\n')}';
    }
    final analyzing = status['analyzing'] == true || (doc?.analyzing ?? false);
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Row(
        children: [
          if (status['running'] != true)
            Text('analysis server starts with the first Dart file', style: t)
          else ...[
            if (analyzing) ...[
              const SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.5)),
              const SizedBox(width: 6),
              Text('${status['progress'] ?? 'Analyzing'}', style: t),
              const SizedBox(width: 16),
            ],
            Icon(Icons.error_outline, size: 13, color: EditorTheme.error),
            Text(' ${status['errors'] ?? 0}   ', style: t),
            Icon(Icons.warning_amber, size: 13, color: EditorTheme.warning),
            Text(' ${status['warnings'] ?? 0}  in the project', style: t),
          ],
          const Spacer(),
          if (doc != null) ...[if (doc.readOnly) Text('read-only   ', style: t), Text(position ?? '', style: t)],
        ],
      ),
    );
  }
}

/// Problems in the active file, and project files that have errors.
class _ProblemsPanel extends StatelessWidget {
  const _ProblemsPanel({required this.workspace, required this.document});

  final Workspace workspace;
  final Document document;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: document.controller,
      builder: (context, _) {
        final problems = [...document.controller.currentDiagnostics]..sort((a, b) => a.line.compareTo(b.line));
        final others = [
          for (final f in (workspace.status['filesWithErrors'] as List? ?? const []).cast<String>())
            if (f != document.path) f,
        ];
        if (problems.isEmpty && others.isEmpty) return const SizedBox.shrink();
        final t = Theme.of(context).textTheme.bodySmall;
        return Container(
          constraints: const BoxConstraints(maxHeight: 150),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 4),
            children: [
              for (final d in problems)
                InkWell(
                  onTap: () => workspace.jump(d.start),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          d.severity == 1
                              ? Icons.error_outline
                              : (d.severity == 2 ? Icons.warning_amber : Icons.info_outline),
                          size: 14,
                          color: EditorTheme.severityColor(d.severity),
                        ),
                        const SizedBox(width: 6),
                        SizedBox(width: 56, child: Text('line ${d.line + 1}', style: t)),
                        Expanded(child: Text(d.message.split('\n').first, style: t)),
                        if (d.code != null) Text('  ${d.code}', style: t?.copyWith(color: Colors.grey)),
                      ],
                    ),
                  ),
                ),
              for (final f in others)
                InkWell(
                  onTap: () => workspace.open(f),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    child: Row(
                      children: [
                        const Icon(Icons.description_outlined, size: 14, color: EditorTheme.error),
                        const SizedBox(width: 6),
                        Expanded(child: Text('$f has errors', style: t)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
