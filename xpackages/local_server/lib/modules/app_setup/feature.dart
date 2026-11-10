import 'package:local_server/local_server.dart';
import 'package:path/path.dart' as p;

import 'project_scan.dart';

/// A generated file: what it will hold and whether it exists already.
class GeneratedFile {
  GeneratedFile(this.path, this.content, {this.modifies = false});

  /// Project-relative.
  final String path;
  final String content;

  /// An existing file edited in place (route registration, pubspec), as
  /// opposed to a file this feature owns.
  final bool modifies;

  Map<String, Object?> toJson(Project project) => {
    'path': path,
    'content': content,
    'action': modifies ? 'modify' : (project.exists(path) ? 'replace' : 'create'),
  };
}

final _identifier = RegExp(r'^[a-zA-Z_]\w*$');
final _typeName = RegExp(r'^[A-Za-z_][\w<>, ?]*$');
final _pascal = RegExp(r'^[A-Z][A-Za-z0-9]*$');

class Field {
  Field(this.name, this.type, {this.initial});

  factory Field.fromJson(Map<String, Object?> j, String where) {
    final name = (j['name'] as String? ?? '').trim();
    final type = (j['type'] as String? ?? '').trim();
    if (!_identifier.hasMatch(name)) throw BadRequest('$where: bad field name "$name"');
    if (!_typeName.hasMatch(type)) throw BadRequest('$where: bad type "$type" for $name');
    final initial = (j['initial'] as String?)?.trim();
    return Field(name, type, initial: initial == null || initial.isEmpty ? null : initial);
  }

  final String name;
  final String type;

  /// Dart expression for the starting value (values stores).
  final String? initial;

  bool get nullable => type.endsWith('?') || type == 'dynamic';

  /// A value the generated code can use when nothing better is known.
  String? get defaultValue {
    if (nullable) return 'null';
    final base = type.split('<').first;
    return switch (base) {
      'String' => "''",
      'int' || 'num' => '0',
      'double' => '0.0',
      'bool' => 'false',
      'List' || 'Iterable' => 'const []',
      'Map' || 'Set' => 'const {}',
      _ => null,
    };
  }
}

class StoreState {
  StoreState(this.name, this.fields);

  /// `success`, `empty`, ... (lowerCamel).
  final String name;
  final List<Field> fields;

  String get pascal => pascalCase(name);
}

/// A route parameter, passed as a query parameter.
class RouteParam {
  RouteParam(this.name, this.type, {required this.required});

  final String name;

  /// String, int, num, double or bool.
  final String type;
  final bool required;

  String get fieldType => required ? type : '$type?';

  String get parse {
    final raw = "params['$name']";
    return switch ((type, required)) {
      ('String', true) => '$raw!',
      ('String', false) => raw,
      ('bool', _) => "$raw == 'true'",
      (_, true) => '$type.parse($raw!)',
      _ => "$type.tryParse($raw ?? '')",
    };
  }

  String? get validation => switch (type) {
    'String' => "params['$name'] != null",
    'bool' => "['true', 'false'].contains(params['$name'])",
    _ => "$type.tryParse(params['$name'] ?? '') != null",
  };

  String get toQuery => type == 'String' ? name : '$name.toString()';
}

const layoutSizes = ['phone', 'tablet', 'desktop', 'wide', 'ultraWide'];
const storeKinds = ['states', 'values', 'both'];
const paramTypes = ['String', 'int', 'num', 'double', 'bool'];

/// What the user picked for one presenter feature.
class FeatureSpec {
  FeatureSpec.fromJson(Map<String, Object?> j, this.scan) {
    name = (j['name'] as String? ?? '').trim();
    if (!_pascal.hasMatch(name)) throw BadRequest('Name must be PascalCase, e.g. PdvVisitaMaterial.');
    snake = snakeCase(name);
    group = scan.group(j['group'] as String?);
    basePath = (j['basePath'] as String?)?.trim().isNotEmpty == true ? (j['basePath'] as String).trim() : snake;
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(basePath)) throw BadRequest('Bad path segment: $basePath');
    isGroup = j['isGroup'] == true;
    register = j['register'] != false;

    final params = j['params'] as List? ?? const [];
    this.params = [
      for (final x in params)
        () {
          final m = (x as Map).cast<String, Object?>();
          final n = (m['name'] as String? ?? '').trim();
          final t = m['type'] as String? ?? 'String';
          if (!_identifier.hasMatch(n)) throw BadRequest('Bad parameter name "$n"');
          if (!paramTypes.contains(t)) throw BadRequest('Parameter $n: type must be one of $paramTypes');
          return RouteParam(n, t, required: m['required'] != false);
        }(),
    ];

    final store = (j['store'] as Map? ?? const {}).cast<String, Object?>();
    kind = store['kind'] as String? ?? 'states';
    if (!storeKinds.contains(kind)) throw BadRequest('Store kind must be one of $storeKinds');
    states = hasStates
        ? [
            for (final x in store['states'] as List? ?? const [])
              () {
                final m = (x as Map).cast<String, Object?>();
                final n = lowerCamel((m['name'] as String? ?? '').trim());
                if (!_identifier.hasMatch(n)) throw BadRequest('Bad state name "${m['name']}"');
                return StoreState(n, [
                  for (final f in m['fields'] as List? ?? const [])
                    Field.fromJson((f as Map).cast(), 'State $n'),
                ]);
              }(),
          ]
        : const [];
    if (hasStates && states.isEmpty) throw BadRequest('Pick at least one state.');
    if (states.map((s) => s.name).toSet().length != states.length) throw BadRequest('State names repeat.');
    if (states.isNotEmpty && states.first.fields.isNotEmpty) {
      throw BadRequest('The first state (${states.first.name}) is the store\'s starting value; it can\'t have fields.');
    }
    values = hasValues
        ? [for (final f in store['values'] as List? ?? const []) Field.fromJson((f as Map).cast(), 'Store value')]
        : const [];
    for (final v in values) {
      if (v.initial == null && v.defaultValue == null) {
        throw BadRequest('Store value ${v.name}: give an initial value (or make ${v.type} nullable).');
      }
    }

    dependencies = [
      for (final d in j['dependencies'] as List? ?? const [])
        if ((d as String).trim().isNotEmpty) d.trim(),
    ];
    for (final d in dependencies) {
      if (!_pascal.hasMatch(d)) throw BadRequest('Dependency must be a class name: $d');
    }
    if (dependencies.isNotEmpty && scan.coreDependencies == null) {
      throw BadRequest('Dependencies are resolved with CoreDependencies.get(), which this project doesn\'t have.');
    }

    final layout = (j['layout'] as Map? ?? const {}).cast<String, Object?>();
    responsive = layout['responsive'] == true;
    sizes = responsive
        ? [for (final s in layoutSizes) if ((layout['sizes'] as List? ?? const ['phone']).contains(s)) s]
        : const [];
    if (responsive && !sizes.contains('phone')) sizes = ['phone', ...sizes];
    if (responsive && scan.responsiveBuilder == null) {
      throw BadRequest('Responsive layouts use ResponsiveBuilder, which this project doesn\'t have (run App setup).');
    }
    useGeneric = j['useGenericPages'] == true;
  }

  final ProjectScan scan;
  late final String name;
  late final String snake;
  late final RouteGroup group;
  late final String basePath;
  late final bool isGroup;
  late final bool register;
  late final List<RouteParam> params;
  late final String kind;
  late final List<StoreState> states;
  late final List<Field> values;
  late final List<String> dependencies;
  late final bool responsive;
  late List<String> sizes;
  late final bool useGeneric;

  bool get hasStates => kind != 'values';
  bool get hasValues => kind != 'states';

  String get dir => '${group.featuresDir}/$snake';
  String get routeFile => '$dir/${snake}_${isGroup ? 'routes' : 'route'}.dart';
  String get controllerFile => '$dir/controller/${snake}_controller.dart';
  String get storeFile => '$dir/controller/${snake}_store.dart';
  String get pageFile => '$dir/pages/${snake}_page.dart';

  String get title => snake.split('_').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');

  StoreState? state(String n) => states.where((s) => s.name == n).firstOrNull;
  bool get hasInitial => state('initial') != null;

  bool get genericLoading => useGeneric && scan.genericLoading != null && state('loading') != null;
  bool get genericFailure => useGeneric && scan.genericFailure != null && state('failure') != null;

  /// States that get a widget file (the others map to generic pages or nothing).
  List<StoreState> get pageStates => [
    for (final s in states)
      if (s.name != 'initial' && !(s.name == 'loading' && genericLoading) && !(s.name == 'failure' && genericFailure)) s,
  ];

  /// The state `load()` ends in.
  StoreState? get doneState =>
      state('success') ??
      states.where((s) => !const {'initial', 'loading', 'failure'}.contains(s.name)).firstOrNull;

  Iterable<String> _typeImports(Iterable<String> types) sync* {
    for (final t in types.expand(referencedTypes)) {
      if (scan.types[t] case final target?) yield target;
    }
  }

  List<String> _unresolved(Iterable<String> types) =>
      {for (final t in types.expand(referencedTypes)) if (scan.types[t] == null) t}.toList();

  /// Types that couldn't be found (left for the user to import).
  List<String> get unresolvedTypes => _unresolved([
    ...dependencies,
    ...values.map((v) => v.type),
    for (final s in states) ...s.fields.map((f) => f.type),
  ]);
}

// --- generation -------------------------------------------------------------------

/// Every file the feature creates or edits.
List<GeneratedFile> generateFeature(Project project, FeatureSpec f) => [
  GeneratedFile(f.routeFile, _route(f)),
  GeneratedFile(f.controllerFile, _controller(f)),
  GeneratedFile(f.storeFile, _store(f)),
  GeneratedFile(f.pageFile, _page(f)),
  ..._statePages(f),
  if (f.register) ?_registration(project, f),
];

String _file(String path, Iterable<String> imports, String body) {
  final block = importBlock(path, imports);
  return '${block.isEmpty ? '' : '$block\n\n'}${body.trim()}\n';
}

String _indent(String text, int spaces) =>
    text.split('\n').map((l) => l.isEmpty ? l : '${' ' * spaces}$l').join('\n');

// --- route --------------------------------------------------------------------------

String _route(FeatureSpec f) {
  final n = f.name;
  final ps = f.params;
  final chain = f.group.chain;
  final path = [for (final c in chain) '\${${c.configClass}.basePath}', '\${${n}RouteConfig.basePath}'].join('/');
  final validation = [for (final x in ps) if (x.required) x.validation!];

  final routeFields = [for (final x in ps) 'final ${x.fieldType} ${x.name};'];
  final ctorArgs = ps.isEmpty ? '' : '{${[for (final x in ps) x.required ? 'required this.${x.name}' : 'this.${x.name}'].join(', ')}}';
  final fromParams = ps.isEmpty
      ? '$n()'
      : '$n(\n${[for (final x in ps) '  ${x.name}: ${x.parse},'].join('\n')}\n)';
  final query = ps.isEmpty
      ? ''
      : '\n  queryParameters: {\n${[for (final x in ps) x.required ? "    '${x.name}': ${x.toQuery}," : "    '${x.name}': ?${x.name}${x.type == 'String' ? '' : '?.toString()'},"].join('\n')}\n  },';

  final routeName = '${n}Route';
  final groupPart = f.isGroup
      ? '''
class ${n}Routes extends CustomGoRoute {
  ${n}Routes() : super(config: ${n}RouteConfig());

  @override
  List<RouteBase> get routes => [];
}

'''
      : '';

  final body = '''
${groupPart}class ${n}RouteConfig extends AppRouteConfig {
  static const basePath = '${f.basePath}';

  @override
  final fullPath = '/\$basePath';

  @override
  bool hasValidParams(Map<String, String> params, {Object? extra}) {
    return ${validation.isEmpty ? 'true' : validation.join(' &&\n        ')};
  }

  @override
  AppRoute getRouteFromParams(Map<String, String> params) {
    return ${_indent(fromParams.replaceFirst(n, routeName), 4).trimLeft()};
  }
}

class $routeName extends AppRoute {
  $routeName($ctorArgs);

  late final store = ${n}Store();
${routeFields.isEmpty ? '' : '\n${routeFields.map((l) => '  $l').join('\n')}\n'}
  @override
  String toPath() => Uri(
    path: '/$path',$query
  ).toString();

  @override
  Widget toScreen({Object? extra}) {
    return ${n}Page(
${[for (final x in ps) '      ${x.name}: ${x.name},'].join('\n')}${ps.isEmpty ? '' : '\n'}      controller: ${n}Controller(
${[for (final _ in f.dependencies) '        CoreDependencies.get(),'].join('\n')}${f.dependencies.isEmpty ? '' : '\n'}        store: store,
      ),
    );
  }
}
''';
  return _file(f.routeFile, [
    'package:custom_go_router/custom_go_router.dart',
    'package:flutter/material.dart',
    if (f.isGroup) 'package:go_router/go_router.dart',
    if (f.dependencies.isNotEmpty) f.scan.coreDependencies!,
    for (final c in chain) c.file,
    f.controllerFile,
    f.storeFile,
    f.pageFile,
  ], body);
}

// --- controller ----------------------------------------------------------------------

String _controller(FeatureSpec f) {
  final n = f.name;
  final deps = [for (final d in f.dependencies) (type: d, name: lowerCamel(d))];
  final loadParams = f.params.isEmpty
      ? ''
      : '{${[for (final x in f.params) x.required ? 'required ${x.fieldType} ${x.name}' : '${x.fieldType} ${x.name}'].join(', ')}}';

  String stateCall(StoreState s) {
    final args = s.fields.map((x) => (x, x.defaultValue));
    if (args.any((a) => a.$2 == null)) return '';
    return '${n}StoreState.${s.name}(${[for (final (x, v) in args) '${x.name}: $v'].join(', ')})';
  }

  /// `store.state = ...;`, commented out when a field has no obvious value.
  String setState(StoreState s) {
    final call = stateCall(s);
    return call.isEmpty ? '// store.state = ${n}StoreState.${s.name}(...);' : 'store.state = $call;';
  }

  final b = StringBuffer();
  if (f.hasStates) {
    if (f.state('loading') case final s?) b.writeln('${setState(s)}\n');
    final failure = f.state('failure');
    final failureCall = failure == null ? null : stateCall(failure);
    b.writeln('''
// final result = await repository.get();
//
// if (result.isFailure) {${failureCall == null || failureCall.isEmpty ? '' : '\n//   store.state = $failureCall;'}
//   result.failure.throwError();
// }
''');
    b.writeln('await Future.delayed(const Duration(milliseconds: 500));\n');
    if (f.doneState case final done?) {
      b.writeln(setState(done));
    }
  }
  if (f.hasValues) {
    if (f.hasStates) b.writeln();
    for (final v in f.values) {
      b.writeln('// store.${v.name} = ...;');
    }
  }

  final body = '''
class ${n}Controller {
${[for (final d in deps) '  final ${d.type} ${d.name};'].join('\n')}${deps.isEmpty ? '' : '\n'}  final ${n}Store store;

  const ${n}Controller(${deps.isEmpty ? '{' : '\n${[for (final d in deps) '    this.${d.name},'].join('\n').replaceFirst(RegExp(r',$'), ', {')}'}
    required this.store,
  });

  Future<void> load($loadParams) async {
${_indent(b.toString().trimRight(), 4)}
  }
}
''';
  return _file(f.controllerFile, [..._resolvedImports(f, f.dependencies), f.storeFile], body);
}

Iterable<String> _resolvedImports(FeatureSpec f, Iterable<String> types) => f._typeImports(types);

// --- store ---------------------------------------------------------------------------

String _store(FeatureSpec f) {
  final n = f.name;
  final valueParts = [
    for (final v in f.values)
      () {
        final init = v.initial ?? (v.nullable ? null : v.defaultValue);
        return '''
  ${v.type} _${v.name}${init == null ? '' : ' = $init'};

  ${v.type} get ${v.name} => _${v.name};

  set ${v.name}(${v.type} value) {
    _${v.name} = value;
    notifyListeners();
  }''';
      }(),
  ];

  final String storeClass;
  if (!f.hasStates) {
    storeClass = '''
class ${n}Store extends ChangeNotifier implements ValueListenable<${n}Store> {
  ${n}Store();

  @override
  ${n}Store get value => this;
${valueParts.isEmpty ? '' : '\n${valueParts.join('\n\n')}\n'}}''';
  } else {
    final first = f.states.first;
    storeClass = '''
class ${n}Store extends ChangeNotifier
    implements ValueListenable<${n}StoreState> {${valueParts.isEmpty ? '' : '\n${valueParts.join('\n\n')}\n'}
  ${n}StoreState _state = ${n}StoreState.${first.name}();

  ${n}StoreState get state => _state;

  set state(${n}StoreState value) {
    _state = value;
    notifyListeners();
  }

  @override
  ${n}StoreState get value => _state;
}''';
  }

  final stateClasses = !f.hasStates
      ? ''
      : '''

sealed class ${n}StoreState {
  const ${n}StoreState();
${[for (final s in f.states) '\n  factory ${n}StoreState.${s.name}(${_namedParams(s.fields, 'required ')}) = ${n}Store${s.pascal}State;'].join('\n')}
}
${[for (final s in f.states) '''

class ${n}Store${s.pascal}State extends ${n}StoreState {
  const ${n}Store${s.pascal}State(${_namedParams(s.fields, 'required this.', typed: false)});${s.fields.isEmpty ? '' : '\n\n${s.fields.map((x) => '  final ${x.type} ${x.name};').join('\n')}'}
}'''].join()}''';

  return _file(f.storeFile, [
    'package:flutter/foundation.dart',
    ...f._typeImports([...f.values.map((v) => v.type), for (final s in f.states) ...s.fields.map((x) => x.type)]),
  ], '$storeClass$stateClasses');
}

String _namedParams(List<Field> fields, String prefix, {bool typed = true}) => fields.isEmpty
    ? ''
    : '{${[for (final x in fields) typed ? '$prefix${x.type} ${x.name}' : '$prefix${x.name}'].join(', ')}}';

// --- pages ---------------------------------------------------------------------------

/// The `switch` mapping each state to its widget. [prefix] names the widgets
/// (`XPage` or `XPhonePage`), [refresh] is the reload callback.
String _stateSwitch(FeatureSpec f, String prefix, String refresh) {
  final n = f.name;
  final loading = f.state('loading');
  String arm(StoreState s) {
    final cls = '${n}Store${s.pascal}State()';
    final storeArg = f.hasValues ? '\n  store: store,' : '';
    final widget = switch (s.name) {
      'initial' when loading == null => 'const SizedBox.shrink()',
      'initial' || 'loading' when f.genericLoading => 'const GenericLoadingStatePage()',
      'initial' => 'const ${prefix}LoadingState()',
      'loading' => 'const ${prefix}LoadingState()',
      'failure' when f.genericFailure => 'GenericFailureStatePage(\n  onTryAgain: $refresh,\n)',
      _ => '$prefix${s.pascal}State(\n  value,$storeArg\n  onRefresh: $refresh,\n)',
    };
    return '$cls => ${widget.replaceAll('\n', '\n  ')},';
  }

  return 'switch (value) {\n${f.states.map((s) => _indent(arm(s), 2)).join('\n')}\n}';
}

/// Imports of the generic pages when they're used.
List<String> _genericImports(FeatureSpec f) => [
  if (f.genericLoading) f.scan.genericLoading!,
  if (f.genericFailure) f.scan.genericFailure!,
];

String _page(FeatureSpec f) {
  final n = f.name;
  final ps = f.params;
  final loadArgs = ps.map((x) => '${x.name}: widget.${x.name}').join(', ');
  final store = f.hasStates ? '${n}StoreState' : '${n}Store';

  String body;
  final imports = <String>[
    'package:flutter/material.dart',
    f.controllerFile,
    // The responsive page only names the store's type in the initial check.
    if (!f.responsive || f.hasInitial) f.storeFile,
  ];
  if (f.responsive) {
    imports.add(f.scan.responsiveBuilder!);
    final arms = [
      for (final s in f.sizes)
        () {
          final cls = '$n${pascalCase(s)}Page';
          imports.add(_layoutPageFile(f, s));
          return '$s: (context) => $cls(\n  store: controller.store,\n  onRefresh: init,\n),';
        }(),
    ];
    body = 'ResponsiveBuilder(\n${arms.map((a) => _indent(a, 2)).join('\n')}\n)';
  } else if (f.hasStates) {
    imports.addAll([for (final s in f.pageStates) _statePageFile(f, null, s)]);
    imports.addAll(_genericImports(f));
    final storeLine = f.hasValues ? '\n  final store = controller.store;\n' : '';
    body = f.hasValues
        ? 'ValueListenableBuilder(\n  valueListenable: controller.store,\n  builder: (context, $store value, child) {$storeLine\n    return ${_indent(_stateSwitch(f, '${n}Page', 'init'), 4).trimLeft()};\n  },\n)'
        : 'ValueListenableBuilder(\n  valueListenable: controller.store,\n  builder: (context, $store value, child) => ${_indent(_stateSwitch(f, '${n}Page', 'init'), 2).trimLeft()},\n)';
  } else {
    imports.add('${f.dir}/pages/${f.snake}_page_content.dart');
    body = 'ValueListenableBuilder(\n  valueListenable: controller.store,\n  builder: (context, $store store, child) => ${n}PageContent(\n    store: store,\n    onRefresh: init,\n  ),\n)';
  }

  final initCheck = f.hasInitial
      ? '''
        if (controller.store.value is ${n}StoreInitialState) {
          init();
        }'''
      : '        init();';

  return _file(f.pageFile, imports, '''
class ${n}Page extends StatefulWidget {
  const ${n}Page({
    super.key,
${[for (final x in ps) x.required ? '    required this.${x.name},' : '    this.${x.name},'].join('\n')}${ps.isEmpty ? '' : '\n'}    required this.controller,
  });

${[for (final x in ps) '  final ${x.fieldType} ${x.name};'].join('\n')}${ps.isEmpty ? '' : '\n'}  final ${n}Controller controller;

  @override
  State<${n}Page> createState() => _${n}PageState();
}

class _${n}PageState extends State<${n}Page> {
  ${n}Controller get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (timeStamp) {
$initCheck
      },
    );
  }

  Future<void> init() async {
    await controller.load($loadArgs);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ${_indent(body, 6).trimLeft()},
    );
  }
}
''');
}

String _layoutPageFile(FeatureSpec f, String size) => '${f.dir}/pages/${snakeCase(size)}/${f.snake}_${snakeCase(size)}_page.dart';

String _statePageFile(FeatureSpec f, String? size, StoreState s) => size == null
    ? '${f.dir}/pages/${f.snake}_page_${snakeCase(s.name)}_state.dart'
    : '${f.dir}/pages/${snakeCase(size)}/${f.snake}_${snakeCase(size)}_page_${snakeCase(s.name)}_state.dart';

List<GeneratedFile> _statePages(FeatureSpec f) {
  final n = f.name;
  final out = <GeneratedFile>[];
  for (final size in f.responsive ? f.sizes : <String?>[null]) {
    final prefix = size == null ? '${n}Page' : '$n${pascalCase(size)}Page';
    final label = size == null ? f.title : '${f.title} (${size == 'ultraWide' ? 'ultra wide' : size})';

    if (size != null) {
      // The layout page: picks the state widget for this size.
      final file = _layoutPageFile(f, size);
      final store = f.hasStates ? '${n}StoreState' : '${n}Store';
      final content = f.hasStates
          ? '''
ValueListenableBuilder(
  valueListenable: store,
  builder: (context, $store value, child) => ${_indent(_stateSwitch(f, prefix, 'onRefresh'), 2).trimLeft()},
)'''
          : '''
ValueListenableBuilder(
  valueListenable: store,
  builder: (context, $store store, child) => Scaffold(
    appBar: AppBar(
      title: const Text('$label'),
    ),
    body: const Center(
      child: Text('$label'),
    ),
  ),
)''';
      out.add(
        GeneratedFile(
          file,
          _file(
            file,
            [
              'package:flutter/material.dart',
              f.storeFile,
              if (f.hasStates) ...[for (final s in f.pageStates) _statePageFile(f, size, s), ..._genericImports(f)],
            ],
            '''
class $prefix extends StatelessWidget {
  const $prefix({
    super.key,
    required this.store,
    required this.onRefresh,
  });

  final ${n}Store store;
  final RefreshCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return ${_indent(content, 4).trimLeft()};
  }
}
''',
          ),
        ),
      );
    }

    if (!f.hasStates) {
      if (size == null) {
        final file = '${f.dir}/pages/${f.snake}_page_content.dart';
        out.add(
          GeneratedFile(file, _file(file, ['package:flutter/material.dart', f.storeFile], '''
class ${n}PageContent extends StatelessWidget {
  const ${n}PageContent({
    super.key,
    required this.store,
    required this.onRefresh,
  });

  final ${n}Store store;
  final RefreshCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('$label'),
      ),
      body: const Center(
        child: Text('$label'),
      ),
    );
  }
}
''')),
        );
      }
      continue;
    }

    for (final s in f.pageStates) {
      final file = _statePageFile(f, size, s);
      final cls = '$prefix${s.pascal}State';
      final text = '$label ${s.pascal} State';
      final String body;
      if (s.name == 'loading') {
        body = '''
class $cls extends StatelessWidget {
  const $cls({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: const Center(
        child: CircularProgressIndicator(),
      ),
    );
  }
}
''';
      } else {
        body = '''
class $cls extends StatelessWidget {
  const $cls(
    this.state, {
    super.key,${f.hasValues ? '\n    required this.store,' : ''}
    required this.onRefresh,
  });

  final ${n}Store${s.pascal}State state;${f.hasValues ? '\n  final ${n}Store store;' : ''}
  final RefreshCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: const Center(
        child: Text('$text'),
      ),
    );
  }
}
''';
      }
      out.add(
        GeneratedFile(file, _file(file, ['package:flutter/material.dart', if (s.name != 'loading') f.storeFile], body)),
      );
    }
  }
  return out;
}

// --- registration ----------------------------------------------------------------------

/// Adds the route to its group's list (and the import), or null when it's
/// already there or the list can't be found.
GeneratedFile? _registration(Project project, FeatureSpec f) {
  final g = f.group;
  if (!project.exists(g.file)) return null;
  final text = project.file(g.file).readAsStringSync();
  final config = '${f.name}RouteConfig()';
  if (text.contains(config) || text.contains('${f.name}Routes()')) return null;
  final entry = f.isGroup ? '${f.name}Routes(),' : 'CustomGoRoute(\n  config: $config,\n),';
  final anchor = g.isRoot ? RegExp(r'routes:\s*\[') : RegExp(r'get\s+routes\s*=>\s*\[');
  var out = insertIntoList(text, anchor, entry);
  if (out == null) return null;
  out = addImport(out, importFor(g.file, f.routeFile));
  return GeneratedFile(g.file, out, modifies: true);
}

/// Inserts [entry] as the last element of the list literal right after
/// [anchor] (which ends with its `[`), indented like the list's closing line + 2.
String? insertIntoList(String text, RegExp anchor, String entry) {
  final m = anchor.firstMatch(text);
  if (m == null) return null;
  var depth = 0;
  var close = -1;
  for (var i = m.end - 1; i < text.length; i++) {
    final c = text[i];
    if (c == '[' || c == '(' || c == '{') depth++;
    if (c == ']' || c == ')' || c == '}') {
      depth--;
      if (depth == 0) {
        close = i;
        break;
      }
    }
  }
  if (close < 0) return null;
  final lineStart = text.lastIndexOf('\n', close) + 1;
  final closingIndent = RegExp(r'^\s*').firstMatch(text.substring(lineStart, close))![0]!;
  final itemIndent = '$closingIndent  ';
  var before = text.substring(0, close).trimRight();
  if (!before.endsWith('[') && !before.endsWith(',')) before += ',';
  final item = entry.split('\n').map((l) => '$itemIndent$l').join('\n');
  return '$before\n$item\n$closingIndent${text.substring(close)}';
}

/// Adds [directive] after the last import (or at the top).
String addImport(String text, String directive) {
  if (text.contains(directive)) return text;
  final imports = RegExp(r'^import .*;$', multiLine: true).allMatches(text).toList();
  if (imports.isEmpty) return '$directive\n\n$text';
  final relative = !directive.contains("'package:") && !directive.contains("'dart:");
  // Keep relative imports in the relative group, sorted.
  final same = imports.where((m) {
    final isRelative = !m[0]!.contains("'package:") && !m[0]!.contains("'dart:");
    return isRelative == relative;
  }).toList();
  final after = same.where((m) => m[0]!.compareTo(directive) < 0).lastOrNull;
  if (after != null) return text.replaceRange(after.end, after.end, '\n$directive');
  if (same.isNotEmpty) return text.replaceRange(same.first.start, same.first.start, '$directive\n');
  final last = imports.last;
  return text.replaceRange(last.end, last.end, '\n\n$directive');
}

String featureDir(FeatureSpec f) => p.posix.normalize(f.dir);
