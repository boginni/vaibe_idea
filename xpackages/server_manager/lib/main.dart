import 'dart:ui';

import 'package:flutter/material.dart';

import 'src/home_page.dart';
import 'src/server_controller.dart';

void main() {
  runApp(ServerManager(controller: ServerController()));
}

class ServerManager extends StatefulWidget {
  const ServerManager({super.key, required this.controller});

  final ServerController controller;

  @override
  State<ServerManager> createState() => _ServerManagerState();
}

class _ServerManagerState extends State<ServerManager> {
  // The server (and the apps it runs) must not outlive this window.
  late final _lifecycle = AppLifecycleListener(
    onExitRequested: () async {
      await widget.controller.stop();
      return AppExitResponse.exit;
    },
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.blueGrey, brightness: b),
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder(), isDense: true),
    );
    return MaterialApp(
      title: 'Server Manager',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: ThemeMode.dark,
      home: HomePage(controller: widget.controller),
    );
  }
}
