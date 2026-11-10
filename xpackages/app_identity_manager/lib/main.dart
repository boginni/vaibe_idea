import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'src/app_state.dart';
import 'src/home_page.dart';

const _defaultServer = 'http://localhost:8787';

void main() {
  // When the server hosts the web build, talk to the same origin.
  final base = Uri.base;
  final serverUrl = kIsWeb && base.port == 8787 ? base.origin : _defaultServer;
  final state = AppState(serverUrl: serverUrl);
  runApp(AppIdentityManager(state: state));
  state.connect(serverUrl);
}

class AppIdentityManager extends StatelessWidget {
  const AppIdentityManager({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal, brightness: b),
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(),
            isDense: true,
          ),
        );
    return MaterialApp(
      title: 'App Identity Manager',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: HomePage(state: state),
    );
  }
}
