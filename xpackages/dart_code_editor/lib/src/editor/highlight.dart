import 'dart:typed_data';

import 'package:flutter/painting.dart';

/// What a character is, for coloring. Stored per character in a [Uint8List];
/// [italic] is or-ed in for static members.
enum Hl {
  plain,
  keyword,
  string,
  escape,
  interpolation,
  number,
  comment,
  docComment,
  type,
  typeParameter,
  function,
  method,
  property,
  variable,
  parameter,
  enumMember,
  annotation,
  namespace,
}

const italic = 0x80;

/// Dark editor colors (close to Android Studio's default dark scheme).
class EditorTheme {
  const EditorTheme();

  static const background = Color(0xFF1E1F22);
  static const gutter = Color(0xFF1E1F22);
  static const gutterText = Color(0xFF4B5059);
  static const gutterTextActive = Color(0xFFA1A3AB);
  static const currentLine = Color(0xFF26282E);
  static const selection = Color(0xFF214283);
  static const caret = Color(0xFFCED0D6);
  static const foreground = Color(0xFFBCBEC4);
  static const error = Color(0xFFF75464);
  static const warning = Color(0xFFE0A33A);
  static const info = Color(0xFF6E9FD8);
  static const popup = Color(0xFF2B2D30);
  static const popupSelected = Color(0xFF2E436E);
  static const popupBorder = Color(0xFF43454A);

  static const fontSize = 13.5;
  static const lineHeight = 1.5;
  static const fontFamily = 'EditorMono';
  static const fontFallback = ['monospace'];

  static const base = TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFallback,
    fontSize: fontSize,
    height: lineHeight,
    color: foreground,
  );

  /// Height of one line as laid out (web rounds it, so it's measured rather
  /// than taken as fontSize × lineHeight). Gutter and painters use it.
  static final double lineExtent = () {
    final painter = TextPainter(
      text: TextSpan(text: List.filled(200, 'x').join('\n'), style: base),
      strutStyle: strut,
      textDirection: TextDirection.ltr,
    )..layout();
    final extent = painter.height / 200;
    painter.dispose();
    return extent;
  }();

  static const strut = StrutStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: fontFallback,
    fontSize: fontSize,
    height: lineHeight,
    forceStrutHeight: true,
  );

  static const colors = <Hl, Color>{
    Hl.plain: foreground,
    Hl.keyword: Color(0xFFCF8E6D),
    Hl.string: Color(0xFF6AAB73),
    Hl.escape: Color(0xFFCF8E6D),
    Hl.interpolation: Color(0xFFCF8E6D),
    Hl.number: Color(0xFF2AACB8),
    Hl.comment: Color(0xFF7A7E85),
    Hl.docComment: Color(0xFF5F826B),
    Hl.type: Color(0xFF4EC9B0),
    Hl.typeParameter: Color(0xFF16BAAC),
    Hl.function: Color(0xFF56A8F5),
    Hl.method: Color(0xFF56A8F5),
    Hl.property: Color(0xFFC77DBB),
    Hl.variable: foreground,
    Hl.parameter: Color(0xFFD5B778),
    Hl.enumMember: Color(0xFFC77DBB),
    Hl.annotation: Color(0xFFB3AE60),
    Hl.namespace: Color(0xFFB3AE60),
  };

  static Color colorOf(int code) => colors[Hl.values[code & 0x7f]] ?? foreground;

  static Color severityColor(int severity) => switch (severity) {
    1 => error,
    2 => warning,
    _ => info,
  };
}

/// Maps a semantic token (type + modifiers from the server's legend) to a code.
int semanticCode(String type, Set<String> modifiers) {
  final hl = switch (type) {
    'keyword' => Hl.keyword,
    'string' when modifiers.contains('escape') => Hl.escape,
    'string' when modifiers.contains('interpolation') => Hl.interpolation,
    'string' => Hl.string,
    'number' => Hl.number,
    'comment' when modifiers.contains('documentation') => Hl.docComment,
    'comment' => Hl.comment,
    'class' || 'type' || 'enum' || 'interface' || 'struct' || 'typeAlias' || 'mixin' => Hl.type,
    'typeParameter' => Hl.typeParameter,
    'function' => Hl.function,
    'method' => Hl.method,
    'property' => Hl.property,
    'variable' => Hl.variable,
    'parameter' => Hl.parameter,
    'enumMember' => Hl.enumMember,
    'annotation' => Hl.annotation,
    'namespace' => Hl.namespace,
    'label' => Hl.keyword,
    _ => null,
  };
  if (hl == null) return -1;
  return hl.index | (modifiers.contains('static') && hl != Hl.type ? italic : 0);
}

const _keywords = {
  'abstract', 'as', 'assert', 'async', 'await', 'base', 'break', 'case', 'catch', 'class', 'const', //
  'continue', 'covariant', 'default', 'deferred', 'do', 'dynamic', 'else', 'enum', 'export', 'extends',
  'extension', 'external', 'factory', 'false', 'final', 'finally', 'for', 'Function', 'get', 'hide', 'if',
  'implements', 'import', 'in', 'interface', 'is', 'late', 'library', 'mixin', 'new', 'null', 'of', 'on',
  'operator', 'part', 'required', 'rethrow', 'return', 'sealed', 'set', 'show', 'static', 'super', 'switch',
  'sync', 'this', 'throw', 'true', 'try', 'type', 'typedef', 'var', 'void', 'when', 'while', 'with', 'yield',
};

bool isIdentChar(int c) => (c >= 97 && c <= 122) || (c >= 65 && c <= 90) || (c >= 48 && c <= 57) || c == 95 || c == 36;

/// Instant, syntax-only coloring of Dart (comments, strings, keywords,
/// numbers, capitalized names as types). Semantic tokens from the analyzer
/// replace it when they arrive.
Uint8List lexDart(String s) {
  final out = Uint8List(s.length);
  final n = s.length;
  var i = 0;
  void fill(int from, int to, Hl hl) => out.fillRange(from, to.clamp(from, n), hl.index);

  while (i < n) {
    final c = s.codeUnitAt(i);
    // Comments.
    if (c == 47 && i + 1 < n) {
      final d = s.codeUnitAt(i + 1);
      if (d == 47) {
        var end = s.indexOf('\n', i);
        if (end < 0) end = n;
        fill(i, end, s.startsWith('///', i) ? Hl.docComment : Hl.comment);
        i = end;
        continue;
      }
      if (d == 42) {
        final doc = s.startsWith('/**', i);
        var depth = 1, j = i + 2;
        while (j < n && depth > 0) {
          if (s.startsWith('/*', j)) {
            depth++;
            j += 2;
          } else if (s.startsWith('*/', j)) {
            depth--;
            j += 2;
          } else {
            j++;
          }
        }
        fill(i, j, doc ? Hl.docComment : Hl.comment);
        i = j;
        continue;
      }
    }
    // Strings (raw, triple, with $interpolation).
    final raw = (c == 114 || c == 82) && i + 1 < n && (s.codeUnitAt(i + 1) == 39 || s.codeUnitAt(i + 1) == 34);
    if (c == 39 || c == 34 || raw) {
      final start = i;
      if (raw) i++;
      final q = s.codeUnitAt(i);
      final triple = i + 2 < n && s.codeUnitAt(i + 1) == q && s.codeUnitAt(i + 2) == q;
      i += triple ? 3 : 1;
      fill(start, i, Hl.string);
      while (i < n) {
        final e = s.codeUnitAt(i);
        if (!triple && e == 10) break;
        if (e == q && (!triple || (i + 2 < n && s.codeUnitAt(i + 1) == q && s.codeUnitAt(i + 2) == q))) {
          fill(i, i + (triple ? 3 : 1), Hl.string);
          i += triple ? 3 : 1;
          break;
        }
        if (!raw && e == 92 && i + 1 < n) {
          fill(i, i + 2, Hl.escape);
          i += 2;
          continue;
        }
        if (!raw && e == 36 && i + 1 < n) {
          if (s.codeUnitAt(i + 1) == 123) {
            // ${ expression }: braces as interpolation, the inside as code.
            var depth = 1, j = i + 2;
            while (j < n && depth > 0) {
              final k = s.codeUnitAt(j);
              if (k == 123) depth++;
              if (k == 125) depth--;
              if (k == 10 && !triple) break;
              j++;
            }
            fill(i, i + 2, Hl.interpolation);
            final inner = lexDart(s.substring(i + 2, (j - 1).clamp(i + 2, n)));
            out.setRange(i + 2, i + 2 + inner.length, inner);
            if (j - 1 >= i + 2 && j - 1 < n) fill(j - 1, j, Hl.interpolation);
            i = j;
            continue;
          }
          if (isIdentChar(s.codeUnitAt(i + 1))) {
            var j = i + 1;
            while (j < n && isIdentChar(s.codeUnitAt(j)) && s.codeUnitAt(j) != 36) {
              j++;
            }
            fill(i, i + 1, Hl.interpolation);
            fill(i + 1, j, Hl.variable);
            i = j;
            continue;
          }
        }
        out[i] = Hl.string.index;
        i++;
      }
      continue;
    }
    // Numbers.
    if (c >= 48 && c <= 57) {
      var j = i + 1;
      while (j < n && (isIdentChar(s.codeUnitAt(j)) || s.codeUnitAt(j) == 46)) {
        j++;
      }
      fill(i, j, Hl.number);
      i = j;
      continue;
    }
    // Annotations.
    if (c == 64) {
      var j = i + 1;
      while (j < n && (isIdentChar(s.codeUnitAt(j)) || s.codeUnitAt(j) == 46)) {
        j++;
      }
      fill(i, j, Hl.annotation);
      i = j;
      continue;
    }
    // Identifiers and keywords.
    if (isIdentChar(c)) {
      var j = i + 1;
      while (j < n && isIdentChar(s.codeUnitAt(j))) {
        j++;
      }
      final word = s.substring(i, j);
      if (_keywords.contains(word)) {
        fill(i, j, Hl.keyword);
      } else if (c >= 65 && c <= 90) {
        fill(i, j, Hl.type);
      } else if (j < n && s.codeUnitAt(j) == 40) {
        fill(i, j, Hl.function);
      }
      i = j;
      continue;
    }
    i++;
  }
  return out;
}

/// Builds colored spans for [text] from per-character codes (used by the
/// hover popup for its code blocks).
TextSpan highlightSpan(String text, {TextStyle base = EditorTheme.base}) {
  final codes = lexDart(text);
  final spans = <TextSpan>[];
  var start = 0;
  for (var i = 1; i <= text.length; i++) {
    if (i == text.length || codes[i] != codes[start]) {
      spans.add(
        TextSpan(
          text: text.substring(start, i),
          style: TextStyle(color: EditorTheme.colorOf(codes[start])),
        ),
      );
      start = i;
    }
  }
  return TextSpan(style: base, children: spans);
}
