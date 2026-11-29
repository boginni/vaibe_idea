import 'package:flutter/foundation.dart';

import '../../editor/controllers/editor_controller.dart';

class ShellStore extends ChangeNotifier implements ValueListenable<ShellState> {
  ShellState _state = const ShellLoadingState();

  ShellState get state => _state;

  set state(ShellState newState) {
    _state = newState;
    notifyListeners();
  }

  /// One entry per tab, each with its own EditorStore.
  List<EditorController> _tabs = [];

  @override
  ShellState get value => _state;

  int _selectedIndex = 0;

  int get selectedIndex => _selectedIndex;

  set selectedIndex(int value) {
    _selectedIndex = value;
    notifyListeners();
  }

  List<EditorController> get tabs => _tabs;

  /// The tab being shown, or `null` when there are no tabs.
  EditorController? get selectedTab {
    return _tabs.elementAtOrNull(_selectedIndex);
  }

  set tabs(List<EditorController> value) {
    _tabs = value;
    notifyListeners();
  }
}

sealed class ShellState {
  const ShellState();
}

class ShellLoadingState extends ShellState {
  const ShellLoadingState();
}

class ShellSuccessState extends ShellState {
  const ShellSuccessState();
}

class ShellErrorState extends ShellState {
  const ShellErrorState();
}
