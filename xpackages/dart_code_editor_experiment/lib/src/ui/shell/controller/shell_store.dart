import 'package:flutter/foundation.dart';

import '../../editor/controllers/editor_session_controller.dart';

class ShellStore extends ChangeNotifier implements ValueListenable<ShellState> {
  ShellState _state = const ShellLoadingState();

  ShellState get state => _state;

  set state(ShellState newState) {
    _state = newState;
    notifyListeners();
  }

  /// One entry per tab. Each owns that tab's editor store and session store.
  List<EditorSessionController> _tabs = [];

  @override
  ShellState get value => _state;

  int _selectedIndex = 0;

  int get selectedIndex => _selectedIndex;

  set selectedIndex(int value) {
    _selectedIndex = value;
    notifyListeners();
  }

  List<EditorSessionController> get tabs => _tabs;

  /// The tab being shown, or `null` when there are no tabs.
  EditorSessionController? get selectedTab {
    return _tabs.elementAtOrNull(_selectedIndex);
  }

  set tabs(List<EditorSessionController> value) {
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
