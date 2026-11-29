import 'package:error_handler_with_result/error_handler_with_result.dart';

import '../dto/entities/editor_settings_entity.dart';

abstract interface class EditorSettingsRepository {
  Future<Result<EditorSettingsEntity>> getSettings();
}
