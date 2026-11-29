import 'package:error_handler_with_result/error_handler_with_result.dart';
import 'package:flutter/foundation.dart';

import '../../../domain/dto/entities/editor_settings_entity.dart';

/// Holds the editor settings and where they are in their lifecycle
/// (not loaded yet, loading, failed, ready).
class EditorSettingsStore extends ChangeNotifier
    implements ValueListenable<EditorSettingsStoreState> {
  EditorSettingsStoreState _state = EditorSettingsStoreState.initial();

  EditorSettingsStoreState get state => _state;

  set state(EditorSettingsStoreState value) {
    _state = value;
    notifyListeners();
  }

  @override
  EditorSettingsStoreState get value => _state;
}

sealed class EditorSettingsStoreState {
  const EditorSettingsStoreState();

  factory EditorSettingsStoreState.initial() = EditorSettingsStoreInitialState;

  factory EditorSettingsStoreState.loading() = EditorSettingsStoreLoadingState;

  factory EditorSettingsStoreState.failure(Failure failure) =
      EditorSettingsStoreFailureState;

  factory EditorSettingsStoreState.success(EditorSettingsEntity settings) =
      EditorSettingsStoreSuccessState;
}

class EditorSettingsStoreInitialState extends EditorSettingsStoreState {
  const EditorSettingsStoreInitialState();
}

class EditorSettingsStoreLoadingState extends EditorSettingsStoreState {
  const EditorSettingsStoreLoadingState();
}

class EditorSettingsStoreFailureState extends EditorSettingsStoreState {
  const EditorSettingsStoreFailureState(this.failure);

  final Failure failure;
}

class EditorSettingsStoreSuccessState extends EditorSettingsStoreState {
  const EditorSettingsStoreSuccessState(this.settings);

  final EditorSettingsEntity settings;
}
