import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'editor_document.dart';
import 'editor_key_bindings.dart';
import 'editor_metrics.dart';

/// Holds everything the editor UI reads. No logic lives here.
class EditorStore extends ChangeNotifier
    implements ValueListenable<EditorDocument> {
  EditorStore({
    String text = '',
    this.tabSize = 2,
    this.keyBindings = EditorKeyBindings.defaults,
  }) : _document = EditorDocument.fromText(text);

  final focusNode = FocusNode(debugLabel: 'Editor');
  final verticalScroll = ScrollController();
  final horizontalScroll = ScrollController();
  final caretVisible = ValueNotifier(true);

  late final metrics = EditorMetrics();

  /// Column the caret returns to when moving up/down over shorter lines.
  int? preferredColumn;

  EditorDocument _document;

  final int tabSize;

  /// Which keys trigger which action. Replace it to remap keys.
  EditorKeyBindings keyBindings;

  Timer? blinkTimer;

  EditorDocument get document {
    return _document;
  }

  set document(EditorDocument value) {
    _document = value;
    notifyListeners();
  }

  @override
  EditorDocument get value {
    return _document;
  }

  @override
  void dispose() {
    focusNode.dispose();
    verticalScroll.dispose();
    horizontalScroll.dispose();
    caretVisible.dispose();

    super.dispose();
  }
}
