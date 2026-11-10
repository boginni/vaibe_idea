import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/source/line_info.dart';

/// Syntax-only summary of a Dart file (no type resolution, so it's fast and
/// works on half-written code).
class FileOutline {
  FileOutline({
    required this.path,
    required this.imports,
    required this.declarations,
    required this.errors,
    required this.unit,
    required this.source,
  });

  final String path;
  final List<ImportInfo> imports;
  final List<TypeDecl> declarations;
  final List<String> errors;
  final CompilationUnit unit;
  final String source;

  bool get hasErrors => errors.isNotEmpty;
  bool get isGenerated => path.endsWith('.g.dart') || path.endsWith('.freezed.dart');

  TypeDecl? find(String name) {
    for (final d in declarations) {
      if (d.name == name) return d;
    }
    return null;
  }

  Map<String, Object?> toJson({bool full = false}) => {
        'path': path,
        'generated': isGenerated,
        'errors': errors,
        'declarations': [for (final d in declarations) d.toJson(full: full)],
        if (full) 'imports': [for (final i in imports) i.toJson()],
      };
}

class ImportInfo {
  ImportInfo(this.uri, this.source, this.offset, this.end);

  final String uri;
  final String source;
  final int offset;
  final int end;

  bool get isRelative => !uri.contains(':');

  Map<String, Object?> toJson() => {'uri': uri, 'source': source};
}

/// A class / mixin / enum / extension / typedef / top-level function.
class TypeDecl {
  TypeDecl({
    required this.kind,
    required this.name,
    required this.modifiers,
    required this.extendsType,
    required this.implementsTypes,
    required this.withTypes,
    required this.members,
    required this.line,
    this.bodyEnd,
    this.offset = 0,
    this.end = 0,
    this.nameOffset = 0,
  });

  /// class, mixin, enum, extension, extension type, typedef, function, variable.
  final String kind;
  final String name;
  final List<String> modifiers;
  final String? extendsType;
  final List<String> implementsTypes;
  final List<String> withTypes;
  final List<MemberInfo> members;
  final int line;

  /// Offset of the closing `}` for classes, used to append members.
  final int? bodyEnd;

  /// Source range of the whole declaration (doc comment included) and of its name.
  final int offset;
  final int end;
  final int nameOffset;

  bool get isInterface =>
      kind == 'class' && (modifiers.contains('interface') || modifiers.contains('abstract'));

  Iterable<MemberInfo> get constructors => members.where((m) => m.kind == 'constructor');
  Iterable<MemberInfo> get instanceApi =>
      members.where((m) => !m.isStatic && m.kind != 'constructor' && m.kind != 'field');

  Map<String, Object?> toJson({bool full = false}) => {
        'kind': kind,
        'name': name,
        'modifiers': modifiers,
        'extends': extendsType,
        'implements': implementsTypes,
        'with': withTypes,
        'line': line,
        if (full) 'members': [for (final m in members) m.toJson()] else 'memberCount': members.length,
      };
}

class ParamInfo {
  ParamInfo(this.name, this.type, {required this.named, required this.required});

  final String name;
  final String? type;
  final bool named;
  final bool required;

  /// How to forward this parameter in a call: `x` or `x: x`.
  String get forward => named ? '$name: $name' : name;

  Map<String, Object?> toJson() => {'name': name, 'type': type, 'named': named, 'required': required};
}

class MemberInfo {
  MemberInfo({
    required this.kind,
    required this.name,
    required this.returnType,
    required this.typeParameters,
    required this.parametersSource,
    required this.params,
    required this.isStatic,
    required this.signature,
    required this.line,
    this.offset = 0,
    this.end = 0,
    this.nameOffset = 0,
    this.returnTypeOffset,
    this.returnTypeEnd,
    this.parametersOffset,
    this.parametersEnd,
    this.bodyOffset,
  });

  /// method, getter, setter, field, constructor, operator.
  final String kind;
  final String name;
  final String? returnType;
  final String typeParameters;

  /// The full `(...)` text, defaults included.
  final String parametersSource;
  final List<ParamInfo> params;
  final bool isStatic;
  final String signature;
  final int line;

  /// Source range of the whole member (doc comment and annotations included).
  final int offset;
  final int end;
  final int nameOffset;

  /// Range of the declared return type, null when it has none.
  final int? returnTypeOffset;
  final int? returnTypeEnd;

  /// Range of the `(...)` parameter list, null for getters and fields.
  final int? parametersOffset;
  final int? parametersEnd;

  /// Where the body starts (`{`, `=>`, `async`), null for abstract members.
  final int? bodyOffset;

  /// Name used to compare APIs (setters live in their own namespace).
  String get key => kind == 'setter' ? '$name=' : name;

  String get typeArguments {
    if (typeParameters.isEmpty) return '';
    // `<T extends Object, R>` → `<T, R>`
    final names = typeParameters
        .substring(1, typeParameters.length - 1)
        .split(',')
        .map((t) => t.trim().split(RegExp(r'\s+')).first);
    return '<${names.join(', ')}>';
  }

  String get forwardArgs => params.map((p) => p.forward).join(', ');

  Map<String, Object?> toJson() => {
        'kind': kind,
        'name': name,
        'returnType': returnType,
        'params': [for (final p in params) p.toJson()],
        'static': isStatic,
        'signature': signature,
        'line': line,
      };
}

final _cache = <String, (DateTime, FileOutline)>{};

/// Parses [file], cached by modification time.
FileOutline outlineFile(File file, String relPath) {
  final stamp = file.lastModifiedSync();
  final cached = _cache[file.path];
  if (cached != null && cached.$1 == stamp) return cached.$2;
  final outline = outlineSource(file.readAsStringSync(), relPath);
  _cache[file.path] = (stamp, outline);
  return outline;
}

FileOutline outlineSource(String source, String relPath) {
  final result = parseString(content: source, throwIfDiagnostics: false, path: relPath);
  final unit = result.unit;
  final lines = result.lineInfo;
  int line(AstNode n) => lines.getLocation(n.offset).lineNumber;

  final imports = [
    for (final d in unit.directives.whereType<ImportDirective>())
      ImportInfo(d.uri.stringValue ?? '', d.toSource(), d.offset, d.end),
  ];

  final decls = <TypeDecl>[];
  for (final member in unit.declarations) {
    switch (member) {
      case ClassDeclaration c:
        decls.add(TypeDecl(
          kind: 'class',
          name: c.namePart.typeName.lexeme,
          modifiers: [
            for (final k in [c.abstractKeyword, c.sealedKeyword, c.baseKeyword, c.interfaceKeyword, c.finalKeyword, c.mixinKeyword])
              ?k?.lexeme,
          ],
          extendsType: c.extendsClause?.superclass.toSource(),
          implementsTypes: _types(c.implementsClause?.interfaces),
          withTypes: _types(c.withClause?.mixinTypes),
          members: _members(c.body, lines),
          line: line(c),
          bodyEnd: switch (c.body) {
            BlockClassBody b => b.rightBracket.offset,
            _ => null,
          },
          offset: c.offset,
          end: c.end,
          nameOffset: c.namePart.typeName.offset,
        ));
      case MixinDeclaration m:
        decls.add(TypeDecl(
          kind: 'mixin',
          name: m.name.lexeme,
          modifiers: [?m.baseKeyword?.lexeme],
          extendsType: null,
          implementsTypes: _types(m.implementsClause?.interfaces),
          withTypes: const [],
          members: _members(m.body, lines),
          line: line(m),
          offset: m.offset,
          end: m.end,
          nameOffset: m.name.offset,
        ));
      case EnumDeclaration e:
        decls.add(TypeDecl(
          kind: 'enum',
          name: e.namePart.typeName.lexeme,
          modifiers: const [],
          extendsType: null,
          implementsTypes: _types(e.implementsClause?.interfaces),
          withTypes: _types(e.withClause?.mixinTypes),
          members: const [],
          line: line(e),
        ));
      case ExtensionTypeDeclaration e:
        decls.add(TypeDecl(
          kind: 'extension type',
          name: e.namePart.typeName.lexeme,
          modifiers: const [],
          extendsType: null,
          implementsTypes: _types(e.implementsClause?.interfaces),
          withTypes: const [],
          members: _members(e.body, lines),
          line: line(e),
        ));
      case ExtensionDeclaration e:
        decls.add(TypeDecl(
          kind: 'extension',
          name: e.name?.lexeme ?? '(unnamed)',
          modifiers: const [],
          extendsType: e.onClause?.extendedType.toSource(),
          implementsTypes: const [],
          withTypes: const [],
          members: _members(e.body, lines),
          line: line(e),
        ));
      case FunctionDeclaration f:
        decls.add(TypeDecl(
          kind: 'function',
          name: f.name.lexeme,
          modifiers: const [],
          extendsType: null,
          implementsTypes: const [],
          withTypes: const [],
          members: const [],
          line: line(f),
        ));
      case TypeAlias t:
        decls.add(TypeDecl(
          kind: 'typedef',
          name: t.name.lexeme,
          modifiers: const [],
          extendsType: null,
          implementsTypes: const [],
          withTypes: const [],
          members: const [],
          line: line(t),
        ));
      case TopLevelVariableDeclaration v:
        for (final variable in v.variables.variables) {
          decls.add(TypeDecl(
            kind: 'variable',
            name: variable.name.lexeme,
            modifiers: const [],
            extendsType: null,
            implementsTypes: const [],
            withTypes: const [],
            members: const [],
            line: line(variable),
          ));
        }
      default:
        break;
    }
  }

  return FileOutline(
    path: relPath,
    imports: imports,
    declarations: decls,
    errors: [
      for (final e in result.errors)
        'line ${lines.getLocation(e.offset).lineNumber}: ${e.message}',
    ],
    unit: unit,
    source: source,
  );
}

List<String> _types(NodeList<NamedType>? types) =>
    types == null ? const [] : [for (final t in types) t.toSource()];

List<MemberInfo> _members(ClassBody body, LineInfo lines) {
  final out = <MemberInfo>[];
  int line(AstNode n) => lines.getLocation(n.offset).lineNumber;
  for (final m in body.members) {
    switch (m) {
      case MethodDeclaration md:
        final kind = md.isGetter
            ? 'getter'
            : md.isSetter
                ? 'setter'
                : md.isOperator
                    ? 'operator'
                    : 'method';
        out.add(MemberInfo(
          kind: kind,
          name: md.name.lexeme,
          returnType: md.returnType?.toSource(),
          typeParameters: md.typeParameters?.toSource() ?? '',
          parametersSource: md.parameters?.toSource() ?? '',
          params: _params(md.parameters),
          isStatic: md.isStatic,
          signature: _signature(md),
          line: line(md),
          offset: md.offset,
          end: md.end,
          nameOffset: md.name.offset,
          returnTypeOffset: md.returnType?.offset,
          returnTypeEnd: md.returnType?.end,
          parametersOffset: md.parameters?.offset,
          parametersEnd: md.parameters?.end,
          bodyOffset: md.body is EmptyFunctionBody ? null : md.body.offset,
        ));
      case ConstructorDeclaration c:
        out.add(MemberInfo(
          kind: 'constructor',
          name: c.name?.lexeme ?? '',
          returnType: null,
          typeParameters: '',
          parametersSource: c.parameters.toSource(),
          params: _params(c.parameters),
          isStatic: false,
          signature: '${c.factoryKeyword != null ? 'factory ' : ''}'
              '${c.constKeyword != null ? 'const ' : ''}'
              '${c.typeName?.name ?? ''}${c.name != null ? '.${c.name!.lexeme}' : ''}'
              '${c.parameters.toSource()}',
          line: line(c),
          offset: c.offset,
          end: c.end,
          nameOffset: c.name?.offset ?? c.typeName?.offset ?? c.offset,
        ));
      case FieldDeclaration f:
        for (final v in f.fields.variables) {
          out.add(MemberInfo(
            kind: 'field',
            name: v.name.lexeme,
            returnType: f.fields.type?.toSource(),
            typeParameters: '',
            parametersSource: '',
            params: const [],
            isStatic: f.isStatic,
            signature: '${f.isStatic ? 'static ' : ''}${f.fields.keyword?.lexeme ?? ''} '
                    '${f.fields.type?.toSource() ?? ''} ${v.name.lexeme}'
                .trim()
                .replaceAll(RegExp(r'\s+'), ' '),
            line: line(f),
            offset: f.offset,
            end: f.end,
            nameOffset: v.name.offset,
          ));
        }
      default:
        break;
    }
  }
  return out;
}

List<ParamInfo> _params(FormalParameterList? list) => [
      if (list != null)
        for (final p in list.parameters)
          ParamInfo(
            p.name?.lexeme ?? '_',
            p.type?.toSource(),
            named: p.isNamed,
            required: p.isRequired,
          ),
    ];

String _signature(MethodDeclaration md) {
  final b = StringBuffer();
  if (md.isStatic) b.write('static ');
  if (md.returnType != null) b.write('${md.returnType!.toSource()} ');
  if (md.isGetter) b.write('get ');
  if (md.isSetter) b.write('set ');
  if (md.isOperator) b.write('operator ');
  b.write(md.name.lexeme);
  b.write(md.typeParameters?.toSource() ?? '');
  b.write(md.parameters?.toSource() ?? '');
  return b.toString();
}
