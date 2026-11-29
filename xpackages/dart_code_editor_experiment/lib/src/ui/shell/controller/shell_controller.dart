import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/controllers/app_controller.dart';
import '../../../domain/repositories/editor_document_repository.dart';
import '../../../domain/repositories/editor_settings_repository.dart';
import '../../editor/controllers/editor_controller.dart';
import '../../editor/controllers/editor_store.dart';
import '../../home/controllers/home_controller.dart';
import 'shell_store.dart';

class ShellController {
  final ShellStore store;
  final AppController appController;
  final HomeController homeController;
  final EditorSettingsRepository editorSettingsRepository;
  final EditorDocumentRepository editorDocumentRepository;

  const ShellController(
    this.editorSettingsRepository,
    this.editorDocumentRepository, {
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

  /// A tab with its own store. Its settings and document load when it's
  /// first opened.
  EditorController createTab() {
    return EditorController(
      editorSettingsRepository,
      editorDocumentRepository,
      store: EditorStore(),
    );
  }

  /// Opens a new empty tab and switches to it.
  void addTab() {
    final tabs = [...store.tabs, createTab()];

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
    // so only dispose its store after that.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      removed.store.dispose();
    });
  }
}
