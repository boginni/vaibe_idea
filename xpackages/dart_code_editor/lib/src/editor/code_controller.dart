import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../editor_api.dart';
import 'highlight.dart';

/// A text controller that paints Dart: lexer colors right away, the
/// analyzer's semantic tokens and diagnostics when they arrive, and the
/// Ctrl+hover link.
///
/// Analysis results belong to the text they were computed for. While the
/// user keeps typing they are shifted around the edited range (and dropped
/// inside it) until fresh ones arrive.
class CodeController extends TextEditingController {
  CodeController({super.text, this.dart = true});

  final bool dart;

  Analysis? _analysis;
  List<Diagnostic> _diagnostics = const [];
  String _diagnosticsText = '';

  /// Underlined range under the mouse while Ctrl is held.
  TextRange? _link;

  // Cache of the last built span.
  String? _builtText;
  Object? _builtKey;
  TextSpan? _built;
  final _styles = <int, TextStyle>{};

  Analysis? get analysis => _analysis;
  List<Diagnostic> get diagnostics => _diagnostics;

  set analysis(Analysis? value) {
    _analysis = value;
    if (value != null) {
      _diagnostics = value.diagnostics;
      _diagnosticsText = value.text;
    }
    _invalidate();
  }

  void setDiagnostics(String forText, List<Diagnostic> value) {
    _diagnostics = value;
    _diagnosticsText = forText;
    _invalidate();
  }

  TextRange? get link => _link;
  set link(TextRange? value) {
    if (value == _link) return;
    _link = value;
    _invalidate();
  }

  void _invalidate() {
    _built = null;
    notifyListeners();
  }

  /// Diagnostics mapped onto the current text.
  List<Diagnostic> get currentDiagnostics {
    final shift = _Shift(_diagnosticsText, text);
    return [
      for (final d in _diagnostics)
        if (shift.map(d.start, d.end) != null) d,
    ];
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final composing = withComposing && value.isComposingRangeValid ? value.composing : null;
    final key = (_analysis, _diagnostics, _link, composing);
    if (_built != null && identical(_builtText, text) && _builtKey == key) return _built!;
    _builtText = text;
    _builtKey = key;
    return _built = _build(style ?? EditorTheme.base, composing);
  }

  TextSpan _build(TextStyle base, TextRange? composing) {
    final s = text;
    final n = s.length;
    final codes = dart ? lexDart(s) : Uint8List(n);

    // Semantic tokens override the lexer.
    if (_analysis case final a?) {
      final shift = _Shift(a.text, s);
      final modifierSets = <int, Set<String>>{};
      for (var i = 0; i + 3 < a.tokens.length; i += 4) {
        final type = a.tokens[i + 2];
        if (type >= a.types.length) continue;
        final bits = a.tokens[i + 3];
        final mods = modifierSets.putIfAbsent(
          bits,
          () => {
            for (var b = 0; b < a.modifiers.length; b++)
              if (bits & (1 << b) != 0) a.modifiers[b],
          },
        );
        final code = semanticCode(a.types[type], mods);
        if (code < 0) continue;
        final range = shift.map(a.tokens[i], a.tokens[i] + a.tokens[i + 1]);
        if (range == null) continue;
        codes.fillRange(range.$1.clamp(0, n), range.$2.clamp(0, n), code);
      }
    }

    // Diagnostics: most severe wins. 0 = none.
    final severity = Uint8List(n);
    final dShift = _Shift(_diagnosticsText, s);
    for (final d in _diagnostics) {
      final range = dShift.map(d.start, d.end);
      if (range == null) continue;
      var (from, to) = (range.$1.clamp(0, n), range.$2.clamp(0, n));
      if (from == to) {
        // Zero-width (e.g. "expected ;"): mark the char before it.
        if (from > 0) {
          from--;
        } else if (to < n) {
          to++;
        }
      }
      for (var i = from; i < to; i++) {
        if (severity[i] == 0 || severity[i] > d.severity) severity[i] = d.severity;
      }
    }

    int flags(int i) {
      var f = codes[i] | (severity[i] << 8);
      if (_link case final l? when i >= l.start && i < l.end) f |= 1 << 12;
      if (composing case final c? when i >= c.start && i < c.end) f |= 1 << 13;
      return f;
    }

    final spans = <TextSpan>[];
    var start = 0;
    var current = n == 0 ? 0 : flags(0);
    for (var i = 1; i <= n; i++) {
      final f = i == n ? -1 : flags(i);
      if (f != current) {
        spans.add(TextSpan(text: s.substring(start, i), style: _styleFor(current)));
        start = i;
        current = f;
      }
    }
    return TextSpan(style: base, children: spans);
  }

  TextStyle _styleFor(int f) => _styles.putIfAbsent(f, () {
    final code = f & 0xff;
    final severity = (f >> 8) & 0xf;
    final link = f & (1 << 12) != 0;
    final composing = f & (1 << 13) != 0;
    var color = EditorTheme.colorOf(code);
    if (link) color = Color.lerp(color, Colors.white, 0.35)!;
    return TextStyle(
      color: color,
      fontStyle: code & italic != 0 ? FontStyle.italic : null,
      decoration: link || composing || severity != 0 ? TextDecoration.underline : null,
      decorationStyle: severity != 0 && !link ? TextDecorationStyle.wavy : null,
      decorationColor: link ? color : (severity != 0 ? EditorTheme.severityColor(severity) : null),
      decorationThickness: severity != 0 ? 1.4 : null,
    );
  });
}

/// Where ranges computed for [from] land in [to], assuming one contiguous
/// edit (common prefix + common suffix). Ranges touching the edit are lost.
class _Shift {
  _Shift(String from, String to) : _same = identical(from, to) || from == to {
    if (_same) return;
    final max = from.length < to.length ? from.length : to.length;
    while (_prefix < max && from.codeUnitAt(_prefix) == to.codeUnitAt(_prefix)) {
      _prefix++;
    }
    var suffix = 0;
    while (suffix < max - _prefix &&
        from.codeUnitAt(from.length - 1 - suffix) == to.codeUnitAt(to.length - 1 - suffix)) {
      suffix++;
    }
    _oldEditEnd = from.length - suffix;
    _delta = to.length - from.length;
  }

  final bool _same;
  int _prefix = 0;
  int _oldEditEnd = 0;
  int _delta = 0;

  (int, int)? map(int start, int end) {
    if (_same || end <= _prefix) return (start, end);
    if (start >= _oldEditEnd) return (start + _delta, end + _delta);
    return null;
  }
}
