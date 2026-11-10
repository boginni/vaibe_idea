import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'src/home_page.dart';
import 'src/runner_state.dart';

const _defaultServer = 'http://localhost:8787';

Future<void> main() async {
  // When local_server hosts the web build, talk to the same origin;
  // `?server=http://localhost:8799` points the web build elsewhere.
  final query = Uri.base.queryParameters;
  final serverUrl =
      query['server'] ??
      (kIsWeb && Uri.base.scheme.startsWith('http') && Uri.base.port == 8787 ? Uri.base.origin : _defaultServer);
  final state = RunnerState(serverUrl);
  runApp(AppRunner(state: state));
  await state.connect(serverUrl, project: query['project']);
}

class AppRunner extends StatelessWidget {
  const AppRunner({super.key, required this.state});

  final RunnerState state;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple, brightness: b),
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder(), isDense: true),
    );
    return MaterialApp(
      title: 'App Runner',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: ThemeMode.dark,
      home: HomePage(state: state),
    );
  }
}
