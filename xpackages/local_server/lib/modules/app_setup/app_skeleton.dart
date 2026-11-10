import 'package:local_server/local_server.dart';

import 'feature.dart';
import 'project_scan.dart';

/// Options for setting up the architecture in a (fresh) Flutter project.
class AppSpec {
  AppSpec.fromJson(Map<String, Object?> j) {
    title = (j['title'] as String? ?? '').trim();
    if (title.isEmpty) throw BadRequest('Give the app a title.');
    final color = (j['seedColor'] as String? ?? '#3F51B5').replaceFirst('#', '');
    if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(color)) throw BadRequest('Seed color must be #RRGGBB.');
    seedColor = color.toUpperCase();
    addDependencies = j['addDependencies'] != false;
    home = (j['home'] as Map?)?.cast<String, Object?>();
  }

  late final String title;
  late final String seedColor;
  late final bool addDependencies;

  /// The first feature (a feature spec), shown at start.
  late final Map<String, Object?>? home;
}

const _core = corePath;
const _domain = 'lib/src/domain';
const _data = 'lib/src/data';

/// Folders of the layers, kept with a `.gitkeep` until they get files.
const _layerDirs = [
  '$_domain/entities',
  '$_domain/enums',
  '$_domain/errors',
  '$_domain/repositories',
  '$_domain/use_cases',
  '$_data/datasource',
  '$_data/i_datasource',
  '$_data/models',
  '$_data/repositories',
  '$_core/components',
];

/// The core of the app (main, app widget, routes, DI, app store, theme,
/// environment, generic pages, responsive builder), the layer folders, and
/// the home feature registered as the first route.
List<GeneratedFile> generateApp(Project project, AppSpec app, ProjectScan scan) {
  // Feature generation sees the core as if it already existed.
  scan
    ..coreDependencies = '$_core/core_dependencies.dart'
    ..responsiveBuilder = '$_core/components/responsive_builder.dart'
    ..genericLoading = '$_core/generic_state_pages/generic_loading_state_page.dart'
    ..genericFailure = '$_core/generic_state_pages/generic_failure_state_page.dart';
  scan.groups
    ..clear()
    ..add(RouteGroup(id: 'core', label: 'App (top level)', file: '$_core/core_routes.dart', featuresDir: presenterRoot));

  final home = app.home == null ? null : FeatureSpec.fromJson({...app.home!, 'group': 'core', 'register': false}, scan);
  if (home != null && home.params.any((x) => x.required)) {
    throw BadRequest('The home route is the first one shown, so it can\'t have required parameters.');
  }

  final files = <GeneratedFile>[
    GeneratedFile('lib/main.dart', _main),
    GeneratedFile('$_core/app_widget.dart', _appWidget(app)),
    GeneratedFile('$_core/core_routes.dart', _coreRoutes(home)),
    GeneratedFile('$_core/core_dependencies.dart', _coreDependencies),
    GeneratedFile('$_core/controllers/app_controller.dart', _appController),
    GeneratedFile('$_core/controllers/app_store.dart', _appStore),
    GeneratedFile('$_core/material_theme.dart', _theme(app)),
    GeneratedFile('$_core/extensions/context_extensions.dart', _contextExtensions),
    GeneratedFile('$_core/components/responsive_builder.dart', _responsiveBuilder),
    GeneratedFile('$_core/generic_state_pages/generic_loading_state_page.dart', _genericLoading),
    GeneratedFile('$_core/generic_state_pages/generic_failure_state_page.dart', _genericFailure),
    GeneratedFile('$_domain/architecture/environment.dart', _environment),
    for (final d in _layerDirs) GeneratedFile('$d/.gitkeep', ''),
    if (home != null) ...generateFeature(project, home),
  ];
  // flutter create's counter test refers to the MyApp main.dart no longer has.
  final test = project.file('test/widget_test.dart');
  if (home != null && test.existsSync() && test.readAsStringSync().contains('Counter increments smoke test')) {
    files.add(GeneratedFile('test/widget_test.dart', _smokeTest(scan.packageName ?? 'app', home), modifies: true));
  }
  // Keep the multi-line style smartpad uses when `dart format` runs.
  final options = project.file('analysis_options.yaml');
  if (options.existsSync() && !options.readAsStringSync().contains('formatter:')) {
    final text = options.readAsStringSync();
    files.add(
      GeneratedFile(
        'analysis_options.yaml',
        '${text.trimRight()}\n\nformatter:\n  trailing_commas: preserve\n',
        modifies: true,
      ),
    );
  }
  if (app.addDependencies) {
    if (_pubspec(project) case final p?) files.add(p);
  }
  return files;
}

/// Adds go_router and get_it (and custom_go_router when the project has it
/// under packages/) to the dependencies.
GeneratedFile? _pubspec(Project project) {
  final text = project.file('pubspec.yaml').readAsStringSync();
  final lines = text.split('\n');
  final deps = lines.indexWhere((l) => l.trimRight() == 'dependencies:');
  if (deps < 0) return null;
  bool has(String name) => RegExp('^  $name:', multiLine: true).hasMatch(text);
  final add = [
    if (!has('custom_go_router') && project.exists('packages/custom_go_router/pubspec.yaml')) ...[
      '  custom_go_router:',
      '    path: packages/custom_go_router',
    ],
    if (!has('go_router')) '  go_router: any',
    if (!has('get_it')) '  get_it: ^9.2.1',
  ];
  if (add.isEmpty) return null;
  // After `flutter: sdk: flutter`, or right under `dependencies:`.
  var at = deps + 1;
  if (at + 1 < lines.length && lines[at].trim() == 'flutter:' && lines[at + 1].trim() == 'sdk: flutter') at += 2;
  lines.insertAll(at, add);
  return GeneratedFile('pubspec.yaml', lines.join('\n'), modifies: true);
}

String _smokeTest(String package, FeatureSpec home) => '''
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:$package/src/presenter/core/app_widget.dart';
import 'package:$package/src/presenter/core/controllers/app_controller.dart';
import 'package:$package/src/presenter/core/controllers/app_store.dart';
import 'package:$package/src/presenter/core/core_dependencies.dart';
import 'package:$package/src/presenter/core/core_routes.dart';
import 'package:$package/${home.pageFile.substring('lib/'.length)}';

void main() {
  testWidgets('starts on ${home.name}Page', (tester) async {
    CoreDependencies.init();

    await tester.pumpWidget(
      AppWidget(
        controller: AppController(
          CoreDependencies.get<AppStore>(),
          appRoutes: CoreRoutes(GlobalKey<NavigatorState>()),
        ),
      ),
    );
    // Let the page's first load finish.
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(${home.name}Page), findsOneWidget);
  });
}
''';

String _coreRoutes(FeatureSpec? home) {
  final file = '$_core/core_routes.dart';
  final n = home?.name;
  return '''
${importBlock(file, ['package:custom_go_router/custom_go_router.dart', 'package:flutter/material.dart', 'package:go_router/go_router.dart', ?home?.routeFile])}

class CoreRoutes {
  CoreRoutes(this.navigatorKey);

  GoRouter? _router;

  final GlobalKey<NavigatorState> navigatorKey;

  GoRouter get routes {
    return _router ??= GoRouter(
${n == null ? "      initialLocation: '/'," : '      initialLocation: ${n}Route().toPath(),'}
      navigatorKey: navigatorKey,
      routes: [${n == null ? '' : '''

        ${home!.isGroup ? '${n}Routes(),' : 'CustomGoRoute(\n          config: ${n}RouteConfig(),\n        ),'}
      '''}],
    );
  }
}
''';
}

const _main = '''
import 'package:flutter/material.dart';

import 'src/presenter/core/app_widget.dart';
import 'src/presenter/core/controllers/app_controller.dart';
import 'src/presenter/core/controllers/app_store.dart';
import 'src/presenter/core/core_dependencies.dart';
import 'src/presenter/core/core_routes.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  CoreDependencies.init();

  final key = GlobalKey<NavigatorState>();

  runApp(
    AppWidget(
      controller: AppController(
        CoreDependencies.get<AppStore>(),
        appRoutes: CoreRoutes(key),
      ),
    ),
  );
}
''';

String _appWidget(AppSpec app) => '''
import 'package:flutter/material.dart';

import 'components/responsive_builder.dart';
import 'controllers/app_controller.dart';
import 'controllers/app_store.dart';
import 'core_dependencies.dart';
import 'material_theme.dart';

class AppWidget extends StatefulWidget {
  const AppWidget({super.key, required this.controller});

  final AppController controller;

  @override
  State<AppWidget> createState() => _AppWidgetState();
}

class _AppWidgetState extends State<AppWidget> {
  AppController get controller => widget.controller;

  AppStore get store => controller.store;

  final theme = const MaterialTheme();

  @override
  void initState() {
    super.initState();
    CoreDependencies.registerSingleton(controller);
  }

  ThemeData get lightTheme => theme.getTheme(Brightness.light);

  ThemeData get darkTheme => theme.getTheme(Brightness.dark);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: store,
      builder: (context, value, child) {
        return MaterialApp.router(
          title: '${app.title.replaceAll("'", r"\'")}',
          debugShowCheckedModeBanner: false,
          locale: value.locale,
          theme: lightTheme,
          darkTheme: darkTheme,
          themeMode: value.themeMode,
          routerConfig: controller.appRoutes.routes,
          builder: (context, child) {
            return Visibility(
              visible:
                  ResponsiveBuilder.getDisplaySize(context) !=
                  ResponsiveDisplaySizeEnum.unsupported,
              replacement: const Placeholder(),
              child: child ?? const Offstage(),
            );
          },
        );
      },
    );
  }
}
''';

const _coreDependencies = '''
import 'package:get_it/get_it.dart';

import 'controllers/app_store.dart';

class CoreDependencies {
  static final GetIt _app = GetIt.asNewInstance();

  static void init() {
    _init(_app);
  }

  static void _init(GetIt i) {
    i.registerSingleton(AppStore());

    // Datasources, repositories and services, e.g.:
    // i.registerLazySingleton<ExampleRepository>(
    //   () => ExampleRepositoryImpl(i.get()),
    // );
  }

  static void restart() {
    _app.reset();
  }

  static T get<T extends Object>({
    dynamic param1,
    dynamic param2,
    String? instanceName,
    Type? type,
  }) => _app.get();

  static void registerSingleton<T extends Object>(T instance) {
    _app.registerSingleton(instance);
  }
}
''';

const _appController = '''
import 'package:flutter/material.dart';

import '../core_routes.dart';
import 'app_store.dart';

class AppController {
  final AppStore store;
  final CoreRoutes appRoutes;

  const AppController(
    this.store, {
    required this.appRoutes,
  });

  void setThemeMode(ThemeMode? themeMode) {
    store.themeMode = themeMode;
  }

  void setLocale(Locale? locale) {
    store.locale = locale;
  }
}
''';

const _appStore = '''
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class AppStore extends ChangeNotifier implements ValueListenable<AppStore> {
  AppStore();

  @override
  AppStore get value => this;

  ThemeMode? _themeMode;

  Locale? _locale;

  ThemeMode? get themeMode => _themeMode;

  Locale? get locale => _locale;

  set themeMode(ThemeMode? value) {
    _themeMode = value;
    notifyListeners();
  }

  set locale(Locale? value) {
    _locale = value;
    notifyListeners();
  }
}
''';

String _theme(AppSpec app) => '''
import 'package:flutter/material.dart';

class MaterialTheme {
  const MaterialTheme();

  static const seedColor = Color(0xFF${app.seedColor});

  ThemeData getTheme(Brightness brightness) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: seedColor,
        brightness: brightness,
      ),
    );

    return base.copyWith(
      appBarTheme: const AppBarTheme(
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: base.colorScheme.surfaceContainerHighest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12.0),
        ),
      ),
    );
  }
}
''';

const _contextExtensions = '''
import 'package:flutter/material.dart';

extension ContextExtension on BuildContext {
  ThemeData get theme => Theme.of(this);

  TextTheme get textTheme => Theme.of(this).textTheme;

  ColorScheme get colorScheme => Theme.of(this).colorScheme;

  double get width => MediaQuery.of(this).size.width;

  double get height => MediaQuery.of(this).size.height;

  bool get isDarkMode => theme.brightness == Brightness.dark;

  void runIfMounted(VoidCallback fn) {
    if (mounted) {
      fn();
    }
  }
}
''';

const _genericLoading = '''
import 'package:flutter/material.dart';

import '../extensions/context_extensions.dart';

class GenericLoadingStatePage extends StatelessWidget {
  const GenericLoadingStatePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.colorScheme.surface,
      child: const Center(
        child: CircularProgressIndicator(),
      ),
    );
  }
}
''';

const _genericFailure = '''
import 'package:flutter/material.dart';

class GenericFailureStatePage extends StatelessWidget {
  const GenericFailureStatePage({
    super.key,
    required this.onTryAgain,
  });

  final VoidCallback onTryAgain;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SelectableText(
              'An error occurred. Please try again later.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onTryAgain,
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
''';

const _environment = '''
import 'package:flutter/foundation.dart';

/// Values passed with `--dart-define` / `--dart-define-from-file=.env`.
final class Environment {
  const Environment._();

  static const bool isProduction = bool.fromEnvironment('IS_PRODUCTION');

  static const bool isDevelopment = !isProduction;

  static const String apiUrl = String.fromEnvironment('API_URL');

  static bool isMobilePlatform() {
    return [
      TargetPlatform.android,
      TargetPlatform.iOS,
    ].contains(defaultTargetPlatform);
  }
}
''';

/// Same breakpoints as smartpad's.
const _responsiveBuilder = r'''
import 'package:flutter/material.dart';

enum ResponsiveDisplaySizeEnum {
  unsupported,
  phone,
  tablet,
  desktop,
  wide,
  ultraWide;

  const ResponsiveDisplaySizeEnum();

  static ResponsiveDisplaySizeEnum? fromString(String value) {
    return values.where((element) => element.name == value).firstOrNull;
  }
}

class ResponsiveBuilder extends StatelessWidget {
  final WidgetBuilder? unsupported;
  final WidgetBuilder? phone;
  final WidgetBuilder? tablet;
  final WidgetBuilder? desktop;
  final WidgetBuilder? wide;
  final WidgetBuilder? ultraWide;

  final ResponsiveDisplaySizeEnum? forceDisplaySize;

  static ResponsiveDisplaySizeEnum getDisplaySize(BuildContext context) {
    final width = MediaQuery.of(context).size.width;

    return switch (width) {
      >= 1920 => ResponsiveDisplaySizeEnum.ultraWide,
      >= 1440 => ResponsiveDisplaySizeEnum.wide,
      >= 1024 => ResponsiveDisplaySizeEnum.desktop,
      >= 720 => ResponsiveDisplaySizeEnum.tablet,
      >= 300 => ResponsiveDisplaySizeEnum.phone,
      _ => ResponsiveDisplaySizeEnum.unsupported,
    };
  }

  static T resolveSize<T>(
    BuildContext context, {
    T Function()? unsupported,
    T Function()? phone,
    T Function()? tablet,
    T Function()? desktop,
    T Function()? wide,
    T Function()? ultraWide,
  }) {
    final displaySize = getDisplaySize(context);

    final result = switch (displaySize) {
      ResponsiveDisplaySizeEnum.phone => phone,
      ResponsiveDisplaySizeEnum.tablet => tablet ?? phone,
      ResponsiveDisplaySizeEnum.desktop => desktop ?? tablet ?? phone,
      ResponsiveDisplaySizeEnum.wide => wide ?? desktop ?? tablet ?? phone,
      ResponsiveDisplaySizeEnum.ultraWide =>
        ultraWide ?? wide ?? desktop ?? tablet ?? phone,
      _ => unsupported,
    };

    if (result == null) {
      throw Exception('All resolutions are null');
    }

    return result();
  }

  const ResponsiveBuilder({
    super.key,
    this.phone,
    this.tablet,
    this.desktop,
    this.wide,
    this.ultraWide,
    this.forceDisplaySize,
    this.unsupported,
  });

  @override
  Widget build(BuildContext context) {
    final builder = () {
      final displaySize = forceDisplaySize ?? getDisplaySize(context);

      return switch (displaySize) {
        ResponsiveDisplaySizeEnum.phone => phone,
        ResponsiveDisplaySizeEnum.tablet => tablet ?? phone,
        ResponsiveDisplaySizeEnum.desktop => desktop ?? tablet ?? phone,
        ResponsiveDisplaySizeEnum.wide => wide ?? desktop ?? tablet ?? phone,
        ResponsiveDisplaySizeEnum.ultraWide =>
          ultraWide ?? wide ?? desktop ?? tablet ?? phone,
        _ => unsupported,
      };
    }();

    return builder?.call(context) ?? const Offstage();
  }
}
''';
