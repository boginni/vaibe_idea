import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'src/editor_page.dart';
import 'src/workspace.dart';

const _defaultServer = 'http://localhost:8787';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Our own right-click menu (Go to definition, Format) instead of the browser's.
  if (kIsWeb) await BrowserContextMenu.disableContextMenu();

  // When local_server hosts the web build, talk to the same origin.
  // `?server=http://localhost:8799` points the web build elsewhere,
  // `?file=lib/main.dart&line=10` opens a file.
  final query = Uri.base.queryParameters;
  final serverUrl =
      query['server'] ??
      (kIsWeb && Uri.base.scheme.startsWith('http') && Uri.base.port == 8787 ? Uri.base.origin : _defaultServer);
  final workspace = Workspace(serverUrl);
  runApp(DartCodeEditor(workspace: workspace));
  await workspace.connect(serverUrl, project: query['project']);
  if (query['file'] case final file?) {
    final line = int.tryParse(query['line'] ?? '');
    await workspace.open(file, line: line == null ? null : line - 1);
  }
}

class DartCodeEditor extends StatelessWidget {
  const DartCodeEditor({super.key, required this.workspace});

  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo, brightness: b),
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder(), isDense: true),
    );
    return MaterialApp(
      title: 'Dart Code Editor',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: ThemeMode.dark,
      home: EditorPage(workspace: workspace),
    );
  }
}
