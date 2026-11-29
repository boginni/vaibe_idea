import '../../../domain/repositories/editor_settings_repository.dart';
import 'editor_controller.dart';
import 'editor_session_store.dart';
import 'editor_store.dart';

/// Loads what the editor needs, then builds everything that depends on it.
///
/// It owns the two stores of one editor side by side — neither contains the
/// other:
/// * [editorStore]: the document (text, caret, scroll). Lives as long as the
///   editor.
/// * [store]: the session lifecycle (initial → loading → success / failure).
class EditorSessionController {
  EditorSessionController(
    this.repository, {
    required this.editorStore,
    required this.store,
  });

  final EditorSettingsRepository repository;
  final EditorStore editorStore;
  final EditorSessionStore store;

  /// Loads the session once. Does nothing if it's loading or already loaded.
  Future<void> init() async {
    if (store.state is EditorSessionStoreInitialState) {
      await load();
    }
  }

  /// Loads every prerequisite, then builds what depends on them in one go.
  /// New prerequisites (a file, a grammar...) become more steps here.
  Future<void> load() async {
    store.state = EditorSessionStoreState.loading();

    final result = await repository.getSettings();

    if (result.isFailure) {
      store.state = EditorSessionStoreState.failure(result.failure);

      result.failure.throwError();
    }

    final settings = result.success;
    final controller = EditorController(store: editorStore, settings: settings);

    store.state = EditorSessionStoreState.success(
      settings: settings,
      controller: controller,
    );
  }

  void dispose() {
    editorStore.dispose();
    store.dispose();
  }
}
