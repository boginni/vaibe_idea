import 'editor_key_bindings_entity.dart';

/// User-configurable editor options. New settings get added here.
class EditorSettingsEntity {
  const EditorSettingsEntity({
    required this.keyBindings,
    required this.tabSize,
  });

  static const defaults = EditorSettingsEntity(
    keyBindings: EditorKeyBindingsEntity.defaults,
    tabSize: 2,
  );

  final EditorKeyBindingsEntity keyBindings;

  /// How many spaces the Tab key inserts.
  final int tabSize;

  EditorSettingsEntity copyWith({
    EditorKeyBindingsEntity? keyBindings,
    int? tabSize,
  }) {
    return EditorSettingsEntity(
      keyBindings: keyBindings ?? this.keyBindings,
      tabSize: tabSize ?? this.tabSize,
    );
  }
}
