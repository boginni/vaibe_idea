import 'package:custom_go_router/custom_go_router.dart';
import 'package:flutter/material.dart';

import '../app/app_dependencies.dart';
import '../editor/controllers/editor_controller.dart';
import '../editor/controllers/editor_settings_controller.dart';
import '../editor/controllers/editor_settings_store.dart';
import '../editor/controllers/editor_store.dart';
import '../home/controllers/home_controller.dart';
import '../home/controllers/home_store.dart';
import '../home/controllers/shorten_history_store.dart';
import 'controller/shell_controller.dart';
import 'controller/shell_store.dart';
import 'shell_page.dart';

class ShellRouteConfig extends AppRouteConfig {
  static const basePath = 'shell';

  @override
  final fullPath = '/$basePath';

  @override
  bool hasValidParams(Map<String, String> params, {Object? extra}) {
    return true;
  }

  @override
  AppRoute getRouteFromParams(Map<String, String> params) {
    return ShellRoute();
  }
}

class ShellRoute extends AppRoute {
  ShellRoute();

  late final store = ShellStore();
  late final homeStore = HomeStore();
  late final shortenHistoryStore = ShortenHistoryStore();
  late final editorStore = EditorStore(text: _sampleCode);
  late final editorSettingsStore = EditorSettingsStore();

  late final shellController = ShellController(
    appController: AppDependencies.get(),
    store: store,
    homeController: HomeController(
      AppDependencies.get(),
      AppDependencies.get(),
      store: homeStore,
      shortenHistoryStore: shortenHistoryStore,
    ),
    editorController: EditorController(
      store: editorStore,
      settingsController: EditorSettingsController(
        AppDependencies.get(),
        store: editorSettingsStore,
      ),
    ),
  );

  @override
  String toPath() => Uri(
    path: '/${ShellRouteConfig.basePath}',
  ).toString();

  @override
  Widget toScreen({Object? extra}) {
    return ShellPage(
      controller: shellController,
    );
  }
}

const _sampleCode = '''
void main() {
  final greeting = 'Hello from a TextField-free editor!';
  print(greeting);
}
''';
