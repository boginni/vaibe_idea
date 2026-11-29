import 'dart:async';

import 'package:error_handler_with_result/error_handler_with_result.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../domain/dto/entities/editor_settings_entity.dart';
import 'editor_document.dart';
import 'editor_metrics.dart';

/// One editor's state. No logic lives here.
///
/// * [state] — what has been loaded: nothing yet, loading, failed, or
///   everything the editor needs (success).
/// * the fields below — handles the editor's widgets attach to (focus,
///   scrolling, caret blink). They aren't loaded data, so they exist from the
///   start, like a form's key.
class EditorStore extends ChangeNotifier
    implements ValueListenable<EditorStoreState> {
  final focusNode = FocusNode(debugLabel: 'Editor');
  final verticalScroll = ScrollController();
  final horizontalScroll = ScrollController();
  final caretVisible = ValueNotifier(true);

  late final metrics = EditorMetrics();

  /// Column the caret returns to when moving up/down over shorter lines.
  int? preferredColumn;

  Timer? blinkTimer;

  EditorStoreState _state = EditorStoreState.initial();

  EditorStoreState get state => _state;

  set state(EditorStoreState value) {
    _state = value;
    notifyListeners();
  }

  @override
  EditorStoreState get value => _state;

  @override
  void dispose() {
    final state = _state;

    if (state is EditorStoreSuccessState) {
      state.document.dispose();
    }

    focusNode.dispose();
    verticalScroll.dispose();
    horizontalScroll.dispose();
    caretVisible.dispose();

    super.dispose();
  }
}

sealed class EditorStoreState {
  const EditorStoreState();

  factory EditorStoreState.initial() = EditorStoreInitialState;

  factory EditorStoreState.loading() = EditorStoreLoadingState;

  factory EditorStoreState.failure(Failure failure) = EditorStoreFailureState;

  factory EditorStoreState.success({
    required EditorSettingsEntity settings,
    required ValueNotifier<EditorDocument> document,
  }) = EditorStoreSuccessState;
}

class EditorStoreInitialState extends EditorStoreState {
  const EditorStoreInitialState();
}

class EditorStoreLoadingState extends EditorStoreState {
  const EditorStoreLoadingState();
}

class EditorStoreFailureState extends EditorStoreState {
  const EditorStoreFailureState(this.failure);

  final Failure failure;
}

/// Everything the editor needs, loaded once in `EditorController.load`.
///
/// [document] changes on every keystroke, so it's a notifier created with the
/// loaded document — this state itself is created once per load.
class EditorStoreSuccessState extends EditorStoreState {
  const EditorStoreSuccessState({
    required this.settings,
    required this.document,
  });

  final EditorSettingsEntity settings;
  final ValueNotifier<EditorDocument> document;
}
