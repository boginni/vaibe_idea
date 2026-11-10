import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'src/home_page.dart';

const _defaultServer = 'http://localhost:8787';

void main() {
  // When local_server hosts the web build, talk to the same origin;
  // `?server=http://localhost:8799` points the web build elsewhere.
  final query = Uri.base.queryParameters;
  final serverUrl =
      query['server'] ??
      (kIsWeb && Uri.base.scheme.startsWith('http') && Uri.base.port == 8787 ? Uri.base.origin : _defaultServer);
  runApp(AppSetup(serverUrl: serverUrl, project: query['project']));
}

class AppSetup extends StatelessWidget {
  const AppSetup({super.key, required this.serverUrl, this.project});

  final String serverUrl;
  final String? project;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo, brightness: b),
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder(), isDense: true),
    );
    return MaterialApp(
      title: 'App Setup',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: ThemeMode.dark,
      home: HomePage(serverUrl: serverUrl, project: project),
    );
  }
}
