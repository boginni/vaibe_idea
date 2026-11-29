import 'package:dart_code_editor_experiment/src/ui/editor/controllers/editor_controller.dart';
import 'package:dart_code_editor_experiment/src/ui/editor/controllers/editor_document.dart';
import 'package:dart_code_editor_experiment/src/ui/editor/controllers/editor_store.dart';
import 'package:dart_code_editor_experiment/src/ui/editor/pages/editor_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('EditorDocument', () {
    test('converts between offsets and positions', () {
      final doc = EditorDocument.fromText('ab\ncde\n');
      expect(doc.lineCount, 3);
      expect(doc.positionOf(4), (line: 1, column: 1));
      expect(doc.offsetOf((line: 2, column: 0)), 7);
    });

    test('replace across lines', () {
      final doc = EditorDocument.fromText('hello\nworld').replace(3, 8, 'p\nW');
      expect(doc.text, 'help\nWrld');
      expect(doc.caret, (line: 1, column: 1));
    });
  });

  group('EditorController', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    EditorController controllerFor(String text) =>
        EditorController(store: EditorStore(text: text));

    test('backspace at line start merges lines', () {
      final controller = controllerFor('a\nb')
        ..moveCaretTo((line: 1, column: 0))
        ..backspace();
      expect(controller.document.text, 'ab');
      expect(controller.document.caret, (line: 0, column: 1));
    });

    test('newline keeps indentation', () {
      final controller = controllerFor('  foo')
        ..moveLineEnd()
        ..newline();
      expect(controller.document.text, '  foo\n  ');
      expect(controller.document.caret, (line: 1, column: 2));
    });

    test('vertical movement remembers preferred column', () {
      final controller = controllerFor('abcdef\nab\nabcdef')
        ..moveCaretTo((line: 0, column: 5))
        ..moveDown();
      expect(controller.document.caret, (line: 1, column: 2));
      controller.moveDown();
      expect(controller.document.caret, (line: 2, column: 5));
    });
  });

  testWidgets('EditorPage edits via keys, keyboard input and taps', (
    tester,
  ) async {
    final controller = EditorController(store: EditorStore(text: 'ab'));
    await tester.pumpWidget(
      MaterialApp(home: EditorPage(controller: controller)),
    );
    await tester.pump();
    expect(find.byType(TextField), findsNothing);
    expect(tester.testTextInput.isRegistered, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(controller.document.text, 'ab\n');

    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'ab\nx',
        selection: TextSelection.collapsed(offset: 4),
      ),
    );
    await tester.pump();
    expect(controller.document.text, 'ab\nx');

    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    expect(controller.document.text, 'ab\n');

    await tester.tapAt(
      tester.getTopLeft(find.byKey(controller.store.textAreaKey)) +
          const Offset(30, 10),
    );
    await tester.pump();
    expect(controller.document.caret.line, 0);

    await tester.pumpWidget(const SizedBox());
  });
}
