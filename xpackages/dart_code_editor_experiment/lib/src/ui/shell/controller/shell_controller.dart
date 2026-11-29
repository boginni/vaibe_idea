import 'package:flutter/material.dart';

import '../../app/controllers/app_controller.dart';
import '../../editor/controllers/editor_settings_controller.dart';
import '../../editor/controllers/editor_store.dart';
import '../../home/controllers/home_controller.dart';
import 'shell_store.dart';

class ShellController {
  final ShellStore store;
  final AppController appController;
  final HomeController homeController;
  final EditorStore editorStore;
  final EditorSettingsController editorSettingsController;

  const ShellController({
    required this.store,
    required this.appController,
    required this.homeController,
    required this.editorStore,
    required this.editorSettingsController,
  });

  Future<void> setThemeMode(ThemeMode? themeMode) async {
    await appController.setThemeMode(themeMode);
  }

  Future<void> setLocale(Locale locale) async {
    await appController.setLocale(locale);

    await Future.wait([
      homeController.init(),
    ]);
  }
}
