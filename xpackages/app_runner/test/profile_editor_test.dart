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
    'config': {
      'kind': 'build',
      'mode': 'release',
      'flavor': 'qa',
      'defineFiles': ['.env'],
    },
  });
  return RunnerState('http://localhost:1')
    ..selected = 'qa'
    ..loaded = profile
    ..config = profile.config;
}

Future<void> _pump(WidgetTester tester, RunnerState state) async {
  tester.view.physicalSize = const Size(1500, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: ProfileEditor(state: state))));
}

void main() {
  testWidgets('shows the configuration above the files it includes', (tester) async {
    await _pump(tester, _state());
    final config = tester.getTopLeft(find.text('CONFIGURATION'));
    final files = tester.getTopLeft(find.text('FILES INCLUDED'));
    expect(config.dy, lessThan(files.dy));
    expect(find.text('lib/firebase_options.dart'), findsOneWidget);
    expect(
      find.textContaining('flutter build apk --release --flavor qa --dart-define-from-file=.env'),
      findsOneWidget,
    );
  });

  testWidgets('ticking a file passes it with --dart-define-from-file', (tester) async {
    final state = _state();
    await _pump(tester, state);
    // Checkboxes: .env (ticked), firebase_options.dart; none for the binary file.
    expect(find.byType(Checkbox), findsNWidgets(2));
    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pump();
    expect(state.config.defineFiles, ['.env', 'lib/firebase_options.dart']);
    expect(state.configDirty, isTrue);
    expect(find.textContaining('--dart-define-from-file=lib/firebase_options.dart'), findsOneWidget);
  });

  testWidgets('switching to run changes the configuration', (tester) async {
    final state = _state();
    await _pump(tester, state);
    await tester.tap(find.descendant(of: find.byType(SegmentedButton<String>).first, matching: find.text('Run')));
    await tester.pump();
    expect(state.config.kind, 'run');
  });

  testWidgets('env file opens as a table; edits make the profile dirty', (tester) async {
    final state = _state()
      ..openPath = '.env'
      ..fileText = 'A=1\n'
      ..draft = 'A=1\n';
    await _pump(tester, state);
    expect(find.text('Add variable'), findsOneWidget);
    await tester.tap(find.text('Add variable'));
    await tester.pump();
    await tester.enterText(
      find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'NAME' && w.controller!.text.isEmpty),
      'B',
    );
    await tester.pump();
    expect(state.draft, contains('B='));
    expect(state.fileDirty, isTrue);
  });

  testWidgets('binary files are not opened as text', (tester) async {
    await _pump(tester, _state()..openPath = 'android/app/key.jks');
    expect(find.textContaining('is a binary file'), findsOneWidget);
  });
}
