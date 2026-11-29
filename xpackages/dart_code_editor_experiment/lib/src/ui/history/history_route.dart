import 'package:custom_go_router/custom_go_router.dart';
import 'package:flutter/material.dart';

import '../app/app_dependencies.dart';
import '../home/controllers/shorten_history_store.dart';
import 'controllers/history_controller.dart';
import 'pages/history_page.dart';

class HistoryRouteConfig extends AppRouteConfig {
  static const basePath = 'history';

  @override
  final fullPath = '/$basePath';

  @override
  bool hasValidParams(Map<String, String> params, {Object? extra}) {
    return true;
  }

  @override
  AppRoute getRouteFromParams(Map<String, String> params) {
    return HistoryRoute();
  }
}

class HistoryRoute extends AppRoute {
  HistoryRoute();

  late final store = ShortenHistoryStore();

  @override
  String toPath() => Uri(
    path: '/${HistoryRouteConfig.basePath}',
  ).toString();

  @override
  Widget toScreen({Object? extra}) {
    return HistoryPage(
      controller: HistoryController(
        AppDependencies.get(),
        AppDependencies.get(),
        shortenHistoryStore: store,
      ),
    );
  }
}
