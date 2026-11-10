import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'src/home_page.dart';
import 'src/state.dart';

const _defaultServer = 'http://localhost:8787';

void main() {
  // When local_server hosts the web build, talk to the same origin.
  // `?server=http://localhost:8799` points the web build elsewhere.
  final base = Uri.base;
  final serverUrl = base.queryParameters['server'] ??
      (kIsWeb && base.scheme.startsWith('http') && base.port == 8787 ? base.origin : _defaultServer);
  final state = ExplorerState(serverUrl: serverUrl);
  runApp(DartCodeExplorer(state: state));
  state.connect(serverUrl);
}

class DartCodeExplorer extends StatelessWidget {
  const DartCodeExplorer({super.key, required this.state});

  final ExplorerState state;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo, brightness: b),
          inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder(), isDense: true),
        );
    return MaterialApp(
      title: 'Dart Code Explorer',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: HomePage(state: state),
    );
  }
}
