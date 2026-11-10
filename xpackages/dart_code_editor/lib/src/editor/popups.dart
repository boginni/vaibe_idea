import 'package:flutter/material.dart';

import '../editor_api.dart';
import 'highlight.dart';

const _mono = TextStyle(
  fontFamily: EditorTheme.fontFamily,
  fontFamilyFallback: EditorTheme.fontFallback,
  fontSize: 12.5,
  color: EditorTheme.foreground,
);

/// Places [child] at a global point inside the overlay, kept on screen.
class _At extends StatelessWidget {
  const _At({required this.at, required this.child, this.width = 560});

  final Offset at;
  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) {
    final box = Overlay.of(context).context.findRenderObject() as RenderBox?;
    final local = box == null ? at : box.globalToLocal(at);
    final size = box?.size ?? MediaQuery.sizeOf(context);
    final left = local.dx.clamp(0.0, (size.width - width - 8).clamp(0.0, double.infinity));
    final below = size.height - local.dy;
    // Flip above the line when there's no room below.
    final top = below < 220 ? null : local.dy + 2;
    final bottom = below < 220 ? below + EditorTheme.lineExtent + 2 : null;
    return Positioned(left: left, top: top, bottom: bottom, width: width, child: child);
  }
}

BoxDecoration get _panel => BoxDecoration(
  color: EditorTheme.popup,
  border: Border.all(color: EditorTheme.popupBorder),
  borderRadius: BorderRadius.circular(4),
  boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12, offset: Offset(0, 4))],
);

/// The completion list under the caret.
class CompletionPopup extends StatefulWidget {
  const CompletionPopup({
    super.key,
    required this.at,
    required this.items,
    required this.selected,
    required this.incomplete,
    required this.onTap,
    required this.onHighlight,
  });

  final Offset at;
  final List<CompletionItem> items;
  final int selected;
  final bool incomplete;
  final ValueChanged<CompletionItem> onTap;
  final ValueChanged<int> onHighlight;

  @override
  State<CompletionPopup> createState() => _CompletionPopupState();
}

class _CompletionPopupState extends State<CompletionPopup> {
  static const _row = 24.0;
  static const _visible = 12;
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(CompletionPopup old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final top = widget.selected * _row;
      if (top < _scroll.offset) {
        _scroll.jumpTo(top);
      } else if (top + _row > _scroll.offset + _visible * _row) {
        _scroll.jumpTo(top + _row - _visible * _row);
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final selected = items.isEmpty ? null : items[widget.selected.clamp(0, items.length - 1)];
    final footer = selected == null
        ? null
        : [
            if (selected.detail case final d? when d.isNotEmpty) d,
            if (selected.import case final i?) "import '$i'",
          ].join('\n');
    return _At(
      at: widget.at,
      child: TextFieldTapRegion(
        child: Material(
          type: MaterialType.transparency,
          child: Container(
            decoration: _panel,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: _row * (items.length < _visible ? items.length : _visible),
                  child: ListView.builder(
                    controller: _scroll,
                    itemExtent: _row,
                    itemCount: items.length,
                    itemBuilder: (context, i) => _ItemRow(
                      item: items[i],
                      selected: i == widget.selected,
                      onTap: () => widget.onTap(items[i]),
                      onHover: () => widget.onHighlight(i),
                    ),
                  ),
                ),
                if (footer != null && footer.isNotEmpty)
                  Container(
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: EditorTheme.popupBorder)),
                    ),
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 5),
                    child: Text(
                      footer,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: _mono.copyWith(fontSize: 11.5, color: Colors.white60),
                    ),
                  ),
                if (widget.incomplete)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 3),
                    child: Text('keep typing for more', style: _mono.copyWith(fontSize: 10.5, color: Colors.white38)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.selected, required this.onTap, required this.onHover});

  final CompletionItem item;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onHover;

  static (String, Color) badge(int kind) => switch (kind) {
    2 || 3 || 4 => (kind == 4 ? 'c' : 'm', EditorTheme.colors[Hl.method]!),
    5 || 10 => ('f', EditorTheme.colors[Hl.property]!),
    6 => ('v', EditorTheme.foreground),
    7 || 8 || 22 || 25 => ('C', EditorTheme.colors[Hl.type]!),
    13 => ('E', EditorTheme.colors[Hl.type]!),
    20 => ('e', EditorTheme.colors[Hl.enumMember]!),
    14 => ('k', EditorTheme.colors[Hl.keyword]!),
    9 => ('L', EditorTheme.colors[Hl.namespace]!),
    21 => ('K', EditorTheme.colors[Hl.enumMember]!),
    _ => ('·', EditorTheme.foreground),
  };

  @override
  Widget build(BuildContext context) {
    final (letter, color) = badge(item.kind);
    final right = item.import ?? item.detail ?? '';
    return MouseRegion(
      onEnter: (_) => onHover(),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          color: selected ? EditorTheme.popupSelected : null,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            children: [
              Container(
                width: 16,
                height: 16,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: color.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(3)),
                child: Text(
                  letter,
                  style: _mono.copyWith(fontSize: 10.5, color: color, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                flex: 3,
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _mono.copyWith(
                    decoration: item.deprecated ? TextDecoration.lineThrough : null,
                    color: selected ? Colors.white : EditorTheme.foreground,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: Text(
                  right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: _mono.copyWith(fontSize: 11.5, color: Colors.white38),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Type/docs under the mouse, plus any problem at that spot.
class HoverPopup extends StatelessWidget {
  const HoverPopup({super.key, required this.at, required this.hover, required this.diagnostics});

  final Offset at;
  final Hover? hover;
  final List<Diagnostic> diagnostics;

  @override
  Widget build(BuildContext context) {
    final blocks = <Widget>[
      for (final d in diagnostics)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                d.severity == 1 ? Icons.error_outline : Icons.warning_amber,
                size: 15,
                color: EditorTheme.severityColor(d.severity),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${d.message}${d.code == null ? '' : '  (${d.code})'}',
                  style: _mono.copyWith(color: EditorTheme.severityColor(d.severity)),
                ),
              ),
            ],
          ),
        ),
      if (hover case final h?) ..._markdown(h.text),
    ];
    return _At(
      at: at + const Offset(0, 6),
      width: 620,
      child: IgnorePointer(
        child: Material(
          type: MaterialType.transparency,
          child: Container(
            decoration: _panel,
            constraints: const BoxConstraints(maxHeight: 320),
            padding: const EdgeInsets.all(10),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: blocks,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Just enough markdown for Dart hovers: ```dart blocks highlighted, the
  /// rest as text without emphasis markers.
  static List<Widget> _markdown(String md) {
    final out = <Widget>[];
    final parts = md.split('```');
    for (var i = 0; i < parts.length; i++) {
      var part = parts[i];
      if (i.isOdd) {
        part = part.replaceFirst(RegExp(r'^\w*\n'), '').trimRight();
        if (part.isEmpty) continue;
        out.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text.rich(highlightSpan(part, base: _mono)),
          ),
        );
      } else {
        final prose = part.replaceAll(RegExp(r'\*{1,2}'), '').replaceAll('`', '').trim();
        if (prose.isEmpty) continue;
        out.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(prose, style: const TextStyle(fontSize: 12.5, color: Colors.white70, height: 1.4)),
          ),
        );
      }
    }
    return out;
  }
}
