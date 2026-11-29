import 'package:error_handler_with_result/error_handler_with_result.dart';

import '../../domain/dto/entities/editor_settings_entity.dart';
import '../../domain/repositories/editor_settings_repository.dart';

/// For now there is nowhere to load settings from, so this returns the
/// defaults. Later it can read a file, `shared_preferences` or a server
/// (through a datasource) without the UI changing.
class EditorSettingsRepositoryImpl implements EditorSettingsRepository {
  const EditorSettingsRepositoryImpl();

  @override
  Future<Result<EditorSettingsEntity>> getSettings() async {
    try {
      return const Result.success(EditorSettingsEntity.defaults);
    } catch (e, s) {
      return Result.failureFromCatch(e, s);
    }
  }
}
