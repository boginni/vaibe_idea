enum DiffOp { same, add, remove }

class DiffLine {
  const DiffLine(this.op, this.text, this.newLine);
  final DiffOp op;
  final String text;

  /// 1-based line in the new text (for removed lines: where it would be).
  final int newLine;
}

class DiffHunk {
  DiffHunk(this.lines);
  final List<DiffLine> lines;
  int get firstNewLine => lines.first.newLine;
}

/// Line diff via LCS. Files here are a few hundred lines, so O(n·m) is fine.
List<DiffLine> diffLines(List<String> a, List<String> b) {
  // Trim the common prefix/suffix first; scaffold edits are small.
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    start++;
  }
  var endA = a.length, endB = b.length;
  while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
    endA--;
    endB--;
  }
  final n = endA - start, m = endB - start;
  final lcs = List.generate(n + 1, (_) => List.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      lcs[i][j] = a[start + i] == b[start + j]
          ? lcs[i + 1][j + 1] + 1
          : (lcs[i + 1][j] >= lcs[i][j + 1] ? lcs[i + 1][j] : lcs[i][j + 1]);
    }
  }

  final out = <DiffLine>[
    for (var k = 0; k < start; k++) DiffLine(DiffOp.same, a[k], k + 1),
  ];
  var i = 0, j = 0;
  while (i < n || j < m) {
    if (i < n && j < m && a[start + i] == b[start + j]) {
      out.add(DiffLine(DiffOp.same, a[start + i], start + j + 1));
      i++;
      j++;
    } else if (j < m && (i >= n || lcs[i][j + 1] >= lcs[i + 1][j])) {
      out.add(DiffLine(DiffOp.add, b[start + j], start + j + 1));
      j++;
    } else {
      out.add(DiffLine(DiffOp.remove, a[start + i], start + j + 1));
      i++;
    }
  }
  for (var k = endA; k < a.length; k++) {
    out.add(DiffLine(DiffOp.same, a[k], k - endA + endB + 1));
  }
  return out;
}

/// Groups changes with [context] lines around them.
List<DiffHunk> diffHunks(List<String> a, List<String> b, {int context = 3}) {
  final lines = diffLines(a, b);
  final keep = List.filled(lines.length, false);
  for (var k = 0; k < lines.length; k++) {
    if (lines[k].op == DiffOp.same) continue;
    for (var c = k - context; c <= k + context; c++) {
      if (c >= 0 && c < lines.length) keep[c] = true;
    }
  }
  final hunks = <DiffHunk>[];
  List<DiffLine>? current;
  for (var k = 0; k < lines.length; k++) {
    if (keep[k]) {
      (current ??= []).add(lines[k]);
    } else if (current != null) {
      hunks.add(DiffHunk(current));
      current = null;
    }
  }
  if (current != null) hunks.add(DiffHunk(current));
  return hunks;
}
