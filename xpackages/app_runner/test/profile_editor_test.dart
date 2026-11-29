import 'package:app_runner/src/profile_editor.dart';
import 'package:app_runner/src/runner_api.dart';
import 'package:app_runner/src/runner_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A state with a profile loaded, without a server.
RunnerState _state() {
  final profile = Profile({
    'name': 'qa',
    'dir': '.envs/qa',
    'category': 'test',
    'files': [
      {'path': '.env', 'size': 5, 'inProject': true},
      {'path': 'lib/firebase_options.dart', 'size': 40},
      {'path': 'android/app/key.jks', 'size': 2048, 'binary': true},
    ],
    'configs': [
      {'id': 'a', 'name': 'Debug', 'defineFiles': ['.env']},
      {'id': 'b', 'name': 'APK', 'kind': 'build', 'mode': 'release', 'flavor': 'qa'},
    ],
  });
  return RunnerState('http://localhost:1')
    ..selected = 'qa'
    ..loaded = profile
    ..configs = profile.configs;
}

Future<void> _pump(WidgetTester tester, RunnerState state) async {
  tester.view.physicalSize = const Size(1500, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: ProfileEditor(state: state))));
}

void main() {
  testWidgets('lists files and run configurations', (tester) async {
    await _pump(tester, _state());
    expect(find.text('lib/firebase_options.dart'), findsOneWidget);
    expect(find.text('Debug'), findsOneWidget);
    expect(find.text('APK'), findsOneWidget);
  });

  testWidgets('env file opens as a table; edits make the profile dirty', (tester) async {
    final state = _state()
      ..open = const OpenFile('.env')
      ..fileText = 'A=1\n'
      ..draft = 'A=1\n';
    await _pump(tester, state);
    expect(find.text('Table'), findsOneWidget);
    expect(find.text('Add variable'), findsOneWidget);
    await tester.tap(find.text('Add variable'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(3), 'B');
    await tester.pump();
    expect(state.draft, contains('B='));
    expect(state.dirty, isTrue);
  });

  testWidgets('a run configuration edits the draft and shows its command', (tester) async {
    final state = _state()..open = const OpenConfig('b');
    await _pump(tester, state);
    expect(find.textContaining('flutter build apk --release --flavor qa'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, '.env'));
    await tester.pump();
    expect(state.configs.last.defineFiles, ['.env']);
    expect(state.configsDirty, isTrue);
    expect(find.textContaining('--dart-define-from-file=.env'), findsOneWidget);
  });

  testWidgets('binary files are not opened as text', (tester) async {
    await _pump(tester, _state()..open = const OpenFile('android/app/key.jks'));
    expect(find.textContaining('is a binary file'), findsOneWidget);
  });
}
