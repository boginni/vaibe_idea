import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'editor_document.dart';
import 'editor_metrics.dart';

/// Holds everything the editor UI reads. No logic lives here.
class EditorStore extends ChangeNotifier
    implements ValueListenable<EditorDocument> {
  EditorStore({String text = ''}) : _document = EditorDocument.fromText(text);

  final focusNode = FocusNode(debugLabel: 'Editor');
  final verticalScroll = ScrollController();
  final horizontalScroll = ScrollController();
  final textAreaKey = GlobalKey();
  final caretVisible = ValueNotifier(true);

  late final metrics = EditorMetrics();

  /// Column the caret returns to when moving up/down over shorter lines.
  int? preferredColumn;

  EditorDocument _document;

  EditorDocument get document => _document;

  set document(EditorDocument value) {
    _document = value;
    notifyListeners();
  }

  @override
  EditorDocument get value => _document;

  @override
  void dispose() {
    focusNode.dispose();
    verticalScroll.dispose();
    horizontalScroll.dispose();
    caretVisible.dispose();
    super.dispose();
  }
}
