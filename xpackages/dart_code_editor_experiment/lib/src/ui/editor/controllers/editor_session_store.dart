import 'package:error_handler_with_result/error_handler_with_result.dart';
import 'package:flutter/foundation.dart';

import '../../../domain/dto/entities/editor_settings_entity.dart';
import 'editor_controller.dart';

/// Where the editor is in its lifecycle: not loaded yet, loading, failed,
/// or ready to use (success).
class EditorSessionStore extends ChangeNotifier
    implements ValueListenable<EditorSessionStoreState> {
  EditorSessionStoreState _state = EditorSessionStoreState.initial();

  EditorSessionStoreState get state => _state;

  set state(EditorSessionStoreState value) {
    _state = value;
    notifyListeners();
  }

  @override
  EditorSessionStoreState get value => _state;
}

sealed class EditorSessionStoreState {
  const EditorSessionStoreState();

  factory EditorSessionStoreState.initial() = EditorSessionStoreInitialState;

  factory EditorSessionStoreState.loading() = EditorSessionStoreLoadingState;

  factory EditorSessionStoreState.failure(Failure failure) =
      EditorSessionStoreFailureState;

  factory EditorSessionStoreState.success({
    required EditorSettingsEntity settings,
    required EditorController controller,
  }) = EditorSessionStoreSuccessState;
}

class EditorSessionStoreInitialState extends EditorSessionStoreState {
  const EditorSessionStoreInitialState();
}

class EditorSessionStoreLoadingState extends EditorSessionStoreState {
  const EditorSessionStoreLoadingState();
}

class EditorSessionStoreFailureState extends EditorSessionStoreState {
  const EditorSessionStoreFailureState(this.failure);

  final Failure failure;
}

/// Everything the editor needs once it's ready to use, built in one place
/// (`EditorSessionController.load`) right after loading succeeds. Anything
/// that needs settings gets them there, in its constructor.
class EditorSessionStoreSuccessState extends EditorSessionStoreState {
  const EditorSessionStoreSuccessState({
    required this.settings,
    required this.controller,
  });

  final EditorSettingsEntity settings;
  final EditorController controller;
}
