import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/controllers/app_controller.dart';
import '../../../domain/repositories/editor_settings_repository.dart';
import '../../editor/controllers/editor_session_controller.dart';
import '../../editor/controllers/editor_session_store.dart';
import '../../editor/controllers/editor_store.dart';
import '../../home/controllers/home_controller.dart';
import 'shell_store.dart';

class ShellController {
  final ShellStore store;
  final AppController appController;
  final HomeController homeController;
  final EditorSettingsRepository editorSettingsRepository;

  const ShellController(
    this.editorSettingsRepository, {
    required this.store,
    required this.appController,
    required this.homeController,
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

  // ---------------------------------------------------------------------------
  // Tabs
  // ---------------------------------------------------------------------------

  /// A tab with its own document and its own (not yet loaded) session.
  EditorSessionController createTab({required String text}) {
    return EditorSessionController(
      editorSettingsRepository,
      editorStore: EditorStore(text: text),
      store: EditorSessionStore(),
    );
  }

  /// Opens a new empty tab and switches to it.
  void addTab() {
    final tabs = [...store.tabs, createTab(text: '')];

    store.tabs = tabs;
    store.selectedIndex = tabs.length - 1;
  }

  /// Switches tabs. The tab's page loads its session if it's the first time.
  void selectTab(int index) {
    store.selectedIndex = index;
  }

  /// Closes the tab at [index]. The selection stays on the same tab when
  /// possible, otherwise moves to its neighbour.
  void removeTab(int index) {
    final removed = store.tabs[index];
    final tabs = [...store.tabs];
    tabs.removeAt(index);

    var selected = store.selectedIndex;
    final removedBeforeSelected = index < selected;
    final selectedIsPastTheEnd = selected >= tabs.length;

    if (removedBeforeSelected || selectedIsPastTheEnd) {
      selected = selected - 1;
    }

    store.tabs = tabs;
    store.selectedIndex = math.max(0, selected);

    // Its editor is still on screen until the next frame rebuilds the shell,
    // so only dispose its stores after that.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      removed.dispose();
    });
  }
}
