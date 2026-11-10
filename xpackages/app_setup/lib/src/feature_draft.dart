import 'package:flutter/foundation.dart';

class FieldDraft {
  FieldDraft({this.name = '', this.type = 'String', this.initial = ''});

  String name;
  String type;

  /// Starting value (store values only).
  String initial;

  Map<String, Object?> toJson() => {'name': name.trim(), 'type': type.trim(), 'initial': initial.trim()};
}

class StateDraft {
  StateDraft(this.name, [List<FieldDraft>? fields]) : fields = fields ?? [];

  String name;
  final List<FieldDraft> fields;

  Map<String, Object?> toJson() => {
    'name': name.trim(),
    'fields': [
      for (final f in fields)
        if (f.name.trim().isNotEmpty) f.toJson(),
    ],
  };
}

class ParamDraft {
  String name = '';
  String type = 'String';
  bool required = true;

  Map<String, Object?> toJson() => {'name': name.trim(), 'type': type, 'required': required};
}

/// The states smartpad uses, in the order they're declared.
const presetStates = ['initial', 'loading', 'success', 'empty', 'failure'];

const presetHelp = {
  'initial': 'Before the first load; the page calls load() while in it',
  'loading': 'While loading',
  'success': 'Loaded; give it fields for the data',
  'empty': 'Loaded, nothing to show',
  'failure': 'Load failed',
};

const layoutSizes = ['phone', 'tablet', 'desktop', 'wide', 'ultraWide'];

/// Everything the feature form edits; [toJson] is the server's spec.
class FeatureDraft extends ChangeNotifier {
  FeatureDraft({this.name = ''});

  String name;
  String group = 'core';

  /// Path segment; empty means the snake_case name.
  String basePath = '';
  bool isGroup = false;
  bool register = true;
  final params = <ParamDraft>[];

  /// states, values or both.
  String kind = 'states';
  final states = <StateDraft>[
    for (final s in const ['initial', 'loading', 'success', 'failure']) StateDraft(s),
  ];
  final values = <FieldDraft>[];
  final dependencies = <String>[];
  bool useGeneric = false;
  bool responsive = false;
  final sizes = <String>{'phone'};

  /// Bumped when the whole draft is replaced, so text fields reset.
  int revision = 0;

  void changed() => notifyListeners();

  bool hasState(String name) => states.any((s) => s.name == name);

  /// Adds or removes a preset state, keeping presets in their usual order.
  void togglePreset(String name) {
    if (hasState(name)) {
      states.removeWhere((s) => s.name == name);
    } else {
      final order = presetStates.indexOf(name);
      final at = states.indexWhere((s) {
        final i = presetStates.indexOf(s.name);
        return i < 0 || i > order;
      });
      states.insert(at < 0 ? states.length : at, StateDraft(name));
    }
    changed();
  }

  Map<String, Object?> toJson({bool forApp = false}) => {
    'name': name.trim(),
    if (!forApp) 'group': group,
    if (basePath.trim().isNotEmpty) 'basePath': basePath.trim(),
    'isGroup': isGroup,
    if (!forApp) 'register': register,
    'params': [
      for (final p in params)
        if (p.name.trim().isNotEmpty) p.toJson(),
    ],
    'store': {
      'kind': kind,
      'states': [
        for (final s in states)
          if (s.name.trim().isNotEmpty) s.toJson(),
      ],
      'values': [
        for (final v in values)
          if (v.name.trim().isNotEmpty) v.toJson(),
      ],
    },
    'dependencies': dependencies,
    'useGenericPages': useGeneric,
    'layout': {'responsive': responsive, 'sizes': sizes.toList()},
  };
}

/// `PdvVisitaMaterial` → `pdv_visita_material` (same rule as the server).
String snakeCase(String s) => s
    .replaceAllMapped(RegExp('([a-z0-9])([A-Z])'), (m) => '${m[1]}_${m[2]}')
    .replaceAllMapped(RegExp('([A-Z])([A-Z][a-z])'), (m) => '${m[1]}_${m[2]}')
    .toLowerCase();
