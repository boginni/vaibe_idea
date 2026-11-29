import '../../../domain/dto/entities/editor_settings_entity.dart';
import '../../../domain/repositories/editor_settings_repository.dart';
import 'editor_settings_store.dart';

/// Loads the editor settings. A future settings page can reuse this
/// controller (and its store) to change and save them.
class EditorSettingsController {
  const EditorSettingsController(
    this.repository, {
    required this.store,
  });

  final EditorSettingsRepository repository;
  final EditorSettingsStore store;

  /// The loaded settings, or the defaults while they aren't ready yet.
  EditorSettingsEntity get settings {
    final state = store.state;

    if (state is EditorSettingsStoreSuccessState) {
      return state.settings;
    }

    return EditorSettingsEntity.defaults;
  }

  /// Loads the settings once. Does nothing if they're loaded or loading.
  Future<void> init() async {
    if (store.state is EditorSettingsStoreInitialState) {
      await loadSettings();
    }
  }

  Future<void> loadSettings() async {
    store.state = EditorSettingsStoreState.loading();

    final result = await repository.getSettings();

    if (result.isFailure) {
      store.state = EditorSettingsStoreState.failure(result.failure);

      result.failure.throwError();
    }

    store.state = EditorSettingsStoreState.success(result.success);
  }
}
