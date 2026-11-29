import 'package:flutter_test/flutter_test.dart';
import 'package:vaibe_idea/main.dart';

void main() {
  testWidgets('shows the local_server panel', (tester) async {
    await tester.pumpWidget(const App());
    expect(find.text('local_server'), findsOneWidget);
  });
}
