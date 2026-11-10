import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'src/assets_state.dart';
import 'src/home_page.dart';

const _defaultServer = 'http://localhost:8787';

Future<void> main() async {
  // When local_server hosts the web build, talk to the same origin;
  // `?server=http://localhost:8799` points the web build elsewhere.
  final query = Uri.base.queryParameters;
  final serverUrl =
      query['server'] ??
      (kIsWeb && Uri.base.scheme.startsWith('http') && Uri.base.port == 8787 ? Uri.base.origin : _defaultServer);
  final state = AssetsState(serverUrl);
  runApp(AssetManager(state: state));
  await state.connect(serverUrl, project: query['project']);
}

class AssetManager extends StatelessWidget {
  const AssetManager({super.key, required this.state});

  final AssetsState state;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal, brightness: b),
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder(), isDense: true),
    );
    return MaterialApp(
      title: 'Asset Manager',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: ThemeMode.dark,
      home: HomePage(state: state),
    );
  }
}
