import 'package:flutter/material.dart';

import 'diff.dart';

const _mono = TextStyle(fontFamily: 'monospace', fontSize: 12.5, height: 1.5);
const _lineHeight = 12.5 * 1.5;

const _keywords = {
  'abstract', 'as', 'assert', 'async', 'await', 'base', 'break', 'case', 'catch', 'class', 'const',
  'continue', 'default', 'deferred', 'do', 'dynamic', 'else', 'enum', 'export', 'extends', 'extension',
  'external', 'factory', 'false', 'final', 'finally', 'for', 'get', 'if', 'implements', 'import', 'in',
  'interface', 'is', 'late', 'library', 'mixin', 'new', 'null', 'on', 'operator', 'part', 'required',
  'rethrow', 'return', 'sealed', 'set', 'show', 'static', 'super', 'switch', 'sync', 'this', 'throw',
  'true', 'try', 'typedef', 'var', 'void', 'when', 'while', 'with', 'yield',
};

final _token = RegExp(
  r'''(//.*$)|('(?:[^'\\]|\\.)*'?|"(?:[^"\\]|\\.)*"?)|(@\w+)|\b([A-Za-z_]\w*)\b|(\d+(?:\.\d+)?)''',
);

class _Palette {
  _Palette(ColorScheme s, Brightness b)
      : keyword = b == Brightness.dark ? const Color(0xFFC792EA) : const Color(0xFF7B30D0),
        type = b == Brightness.dark ? const Color(0xFF82AAFF) : const Color(0xFF1F5FBF),
        string = b == Brightness.dark ? const Color(0xFFC3E88D) : const Color(0xFF2E7D32),
        comment = s.onSurfaceVariant.withValues(alpha: 0.7),
        number = b == Brightness.dark ? const Color(0xFFF78C6C) : const Color(0xFFB45309);

  final Color keyword, type, string, comment, number;
}

/// Small regex highlighter: good enough to read code, not a real lexer.
TextSpan highlightDart(String line, BuildContext context, {Set<String> knownTypes = const {}}) {
  final theme = Theme.of(context);
  final pal = _Palette(theme.colorScheme, theme.brightness);
  final spans = <TextSpan>[];
  var last = 0;
  for (final m in _token.allMatches(line)) {
    if (m.start > last) spans.add(TextSpan(text: line.substring(last, m.start)));
    final text = m[0]!;
    TextStyle? style;
    if (m[1] != null) {
      style = TextStyle(color: pal.comment, fontStyle: FontStyle.italic);
    } else if (m[2] != null) {
      style = TextStyle(color: pal.string);
    } else if (m[3] != null) {
      style = TextStyle(color: pal.comment);
    } else if (m[4] != null) {
      if (_keywords.contains(text)) {
        style = TextStyle(color: pal.keyword, fontWeight: FontWeight.w600);
      } else if (text[0].toUpperCase() == text[0] && text[0] != '_') {
        style = TextStyle(
          color: pal.type,
          decoration: knownTypes.contains(text) ? TextDecoration.underline : null,
          decorationColor: pal.type.withValues(alpha: 0.4),
        );
      }
    } else if (m[5] != null) {
      style = TextStyle(color: pal.number);
    }
    spans.add(TextSpan(text: text, style: style));
    last = m.end;
  }
  if (last < line.length) spans.add(TextSpan(text: line.substring(last)));
  return TextSpan(children: spans);
}

/// Source with line numbers; scrolls to and highlights [focusLine].
class CodeView extends StatefulWidget {
  const CodeView({
    super.key,
    required this.source,
    this.focusLine,
    this.knownTypes = const {},
    this.highlight = true,
    this.firstLine = 1,
    this.shrinkWrap = false,
  });

  final String source;
  final int? focusLine;
  final Set<String> knownTypes;

  /// Dart syntax colors; off for non-Dart files.
  final bool highlight;

  /// Number shown for the first line (for snippets taken from a file).
  final int firstLine;

  /// Size to the content instead of filling the parent (for stacked snippets).
  final bool shrinkWrap;

  @override
  State<CodeView> createState() => _CodeViewState();
}

class _CodeViewState extends State<CodeView> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _jump());
  }

  @override
  void didUpdateWidget(CodeView old) {
    super.didUpdateWidget(old);
    if (old.focusLine != widget.focusLine || old.source != widget.source) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _jump());
    }
  }

  void _jump() {
    final line = widget.focusLine;
    if (line == null || !_scroll.hasClients) return;
    final target = ((line - 6) * _lineHeight).clamp(0.0, _scroll.position.maxScrollExtent);
    _scroll.animateTo(target, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.source.split('\n');
    final scheme = Theme.of(context).colorScheme;
    final gutter = '${lines.length + widget.firstLine}'.length * 8.0 + 16;
    return SelectionArea(
      child: ListView.builder(
        controller: widget.shrinkWrap ? null : _scroll,
        shrinkWrap: widget.shrinkWrap,
        physics: widget.shrinkWrap ? const NeverScrollableScrollPhysics() : null,
        itemExtent: _lineHeight,
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: lines.length,
        itemBuilder: (context, i) {
          final focused = widget.focusLine == i + widget.firstLine;
          return Container(
            color: focused ? scheme.primaryContainer.withValues(alpha: 0.6) : null,
            child: Row(children: [
              SizedBox(
                width: gutter,
                child: SelectionContainer.disabled(
                  child: Text('${i + widget.firstLine}',
                      textAlign: TextAlign.right,
                      style: _mono.copyWith(color: scheme.onSurfaceVariant.withValues(alpha: 0.5))),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(
                  widget.highlight
                      ? highlightDart(lines[i], context, knownTypes: widget.knownTypes)
                      : TextSpan(text: lines[i]),
                  style: _mono.copyWith(color: scheme.onSurface),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.clip,
                ),
              ),
            ]),
          );
        },
      ),
    );
  }
}

/// Unified diff, collapsed to the changed hunks.
class DiffView extends StatelessWidget {
  const DiffView({super.key, required this.before, required this.after});

  final String before;
  final String after;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hunks = diffHunks(before.split('\n'), after.split('\n'));
    final added = Colors.green.withValues(alpha: 0.16);
    final removed = Colors.red.withValues(alpha: 0.16);
    return SelectionArea(
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          for (final hunk in hunks) ...[
            Container(
              color: scheme.surfaceContainerHighest,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              child: Text('@@ line ${hunk.firstNewLine} @@',
                  style: _mono.copyWith(color: scheme.onSurfaceVariant)),
            ),
            for (final l in hunk.lines)
              Container(
                color: switch (l.op) { DiffOp.add => added, DiffOp.remove => removed, DiffOp.same => null },
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: switch (l.op) { DiffOp.add => '+ ', DiffOp.remove => '- ', DiffOp.same => '  ' }),
                    highlightDart(l.text, context),
                  ]),
                  style: _mono.copyWith(color: scheme.onSurface),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
