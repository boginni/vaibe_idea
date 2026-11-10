import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'assets_api.dart';
import 'assets_state.dart';
import 'dialogs.dart';

const mono = TextStyle(fontFamily: 'CodeMono', fontFamilyFallback: ['monospace']);

/// One package: status, folders, the asset grid and the generated code.
class PackageView extends StatelessWidget {
  const PackageView({super.key, required this.state});

  final AssetsState state;

  AssetPackage get pkg => state.package!;

  @override
  Widget build(BuildContext context) {
    if (!pkg.setUp) return _SetUp(state: state);
    return DefaultTabController(
      length: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(state: state),
          if (pkg.broken.isNotEmpty) _Broken(pkg: pkg),
          const TabBar(
            tabAlignment: TabAlignment.start,
            isScrollable: true,
            tabs: [
              Tab(text: 'Assets'),
              Tab(text: 'Generated code'),
            ],
          ),
          const Divider(height: 1),
          Expanded(
            child: TabBarView(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 230, child: _Folders(state: state)),
                    const VerticalDivider(width: 1),
                    Expanded(child: _Grid(state: state)),
                  ],
                ),
                _Code(pkg: pkg),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.state});

  final AssetsState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pkg = state.package!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(pkg.name, style: theme.textTheme.titleLarge),
          Tooltip(
            message: '${pkg.classFile}\nRewritten on every change; edit assets here, not the file.',
            child: Chip(
              avatar: const Icon(Icons.data_object, size: 16),
              label: Text(pkg.className, style: mono),
              visualDensity: VisualDensity.compact,
            ),
          ),
          if (pkg.inSync)
            Chip(
              avatar: const Icon(Icons.check_circle_outline, size: 16, color: Colors.green),
              label: const Text('Class and pubspec in sync'),
              visualDensity: VisualDensity.compact,
            )
          else ...[
            Tooltip(
              message: [
                if (!pkg.codeInSync) '${pkg.classFile} doesn\'t match the files (changed outside this app?)',
                if (!pkg.pubspecInSync) 'pubspec assets: ${pkg.pubspecEntries} → ${pkg.wantedEntries}',
              ].join('\n'),
              child: Chip(
                avatar: Icon(Icons.sync_problem, size: 16, color: theme.colorScheme.error),
                label: Text(
                  '${[if (!pkg.codeInSync) 'class', if (!pkg.pubspecInSync) 'pubspec'].join(' and ')} out of date',
                ),
                visualDensity: VisualDensity.compact,
              ),
            ),
            FilledButton.icon(
              onPressed: state.busy || !pkg.generatedOnly ? null : state.generate,
              icon: const Icon(Icons.auto_fix_high, size: 18),
              label: const Text('Generate'),
            ),
            if (!pkg.generatedOnly)
              Text(
                '${pkg.classFile} has other code; not overwriting it.',
                style: TextStyle(color: theme.colorScheme.error),
              ),
          ],
        ],
      ),
    );
  }
}

class _Broken extends StatelessWidget {
  const _Broken({required this.pkg});

  final AssetPackage pkg;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(8)),
      child: Row(
        children: [
          const Icon(Icons.link_off, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'The code uses constants whose files are gone: '
              '${pkg.broken.map((b) => '${pkg.className}.${b.$1} (${b.$2}×)').join(', ')}. '
              'Put the file back, or fix those usages.',
            ),
          ),
        ],
      ),
    );
  }
}

/// A package that has no generated class yet.
class _SetUp extends StatelessWidget {
  const _SetUp({required this.state});

  final AssetsState state;

  @override
  Widget build(BuildContext context) {
    final pkg = state.package!;
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.inventory_2_outlined, size: 48, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text(pkg.name, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Not managed yet. Setting it up creates ${pkg.dir}/assets/ (if missing), an empty '
              '${pkg.className} class in lib/src/${pkg.name}.dart exported from lib/${pkg.name}.dart, '
              'and keeps the pubspec\'s assets list in sync.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: state.busy
                  ? null
                  : () async {
                      final className = await showDialog<String>(
                        context: context,
                        builder: (_) => NameDialog(
                          title: 'Set up ${pkg.name}',
                          label: 'Class with the path constants',
                          initial: pkg.className,
                          action: 'Set up',
                          validator: validateClassName,
                        ),
                      );
                      if (className != null) await state.setUp(pkg.name, className: className);
                    },
              icon: const Icon(Icons.auto_fix_high),
              label: const Text('Set up assets'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Folders extends StatelessWidget {
  const _Folders({required this.state});

  final AssetsState state;

  @override
  Widget build(BuildContext context) {
    final pkg = state.package!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 6),
            children: [
              for (final f in pkg.folders)
                ListTile(
                  dense: true,
                  selected: state.filter.isEmpty && state.folder == f,
                  contentPadding: EdgeInsets.only(left: 12.0 + 14 * (f.split('/').length - 1), right: 0),
                  leading: Icon(state.folder == f ? Icons.folder_open : Icons.folder_outlined, size: 18),
                  minLeadingWidth: 18,
                  title: Text(f.split('/').last),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${state.countIn(f)}', style: TextStyle(color: Theme.of(context).colorScheme.outline)),
                      if (f != 'assets') _FolderMenu(state: state, folder: f) else const SizedBox(width: 40),
                    ],
                  ),
                  onTap: () {
                    state.setFilter('');
                    state.openFolder(f);
                  },
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: TextButton.icon(
            onPressed: state.busy
                ? null
                : () async {
                    final name = await showDialog<String>(
                      context: context,
                      builder: (_) =>
                          NameDialog(title: 'New folder in ${state.folder}', label: 'Name', action: 'Create'),
                    );
                    if (name != null) await state.createFolder(name);
                  },
            icon: const Icon(Icons.create_new_folder_outlined, size: 18),
            label: const Text('New folder'),
          ),
        ),
      ],
    );
  }
}

class _FolderMenu extends StatelessWidget {
  const _FolderMenu({required this.state, required this.folder});

  final AssetsState state;
  final String folder;

  @override
  Widget build(BuildContext context) {
    final pkg = state.package!;
    final inside = [
      for (final a in pkg.assets)
        if (a.path.startsWith('$folder/')) a,
    ];
    final used = inside.fold(0, (n, a) => n + a.usages);
    final parent = folder.substring(0, folder.lastIndexOf('/'));
    return PopupMenuButton<String>(
      iconSize: 18,
      tooltip: 'Folder actions',
      onSelected: (action) async {
        switch (action) {
          case 'rename':
            final name = await showDialog<String>(
              context: context,
              builder: (_) => NameDialog(
                title: 'Rename folder',
                label: 'Name',
                initial: folder.split('/').last,
                action: 'Rename',
                preview: (_) => inside.isEmpty
                    ? ''
                    : 'Renames the ${inside.length} constants inside and updates their $used use${used == 1 ? '' : 's'} in the code.',
              ),
            );
            if (name != null) await state.rename(folder, '$parent/$name');
          case 'move':
            final to = await pickFolder(
              context,
              [
                for (final f in pkg.folders)
                  if (f != folder && !f.startsWith('$folder/')) f,
              ],
              title: 'Move ${folder.split('/').last} to…',
              current: parent,
            );
            if (to != null) await state.rename(folder, '$to/${folder.split('/').last}');
          case 'delete':
            if (!context.mounted) return;
            final ok = await confirm(
              context,
              'Delete $folder?',
              inside.isEmpty
                  ? 'The folder is empty.'
                  : '${inside.length} file${inside.length == 1 ? '' : 's'} will be deleted.'
                        '${used > 0 ? '\n\nThe code uses them $used time${used == 1 ? '' : 's'}; those lines will stop compiling.' : ''}',
              action: 'Delete',
              danger: true,
            );
            if (ok) await state.delete([folder]);
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'rename', child: Text('Rename…')),
        PopupMenuItem(value: 'move', child: Text('Move to…')),
        PopupMenuItem(value: 'delete', child: Text('Delete…')),
      ],
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid({required this.state});

  final AssetsState state;

  Future<void> _upload(BuildContext context) async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true, withData: true);
    final files = [
      for (final f in result?.files ?? const <PlatformFile>[])
        if (f.bytes != null) (f.name, f.bytes!),
    ];
    if (files.isEmpty) return;
    final names = {
      for (final a in state.package!.assets)
        if (a.folder == state.folder) a.name,
    };
    final clashes = [
      for (final (n, _) in files)
        if (names.contains(n)) n,
    ];
    var overwrite = false;
    if (clashes.isNotEmpty) {
      if (!context.mounted) return;
      overwrite = await confirm(
        context,
        'Replace files?',
        '${clashes.join(', ')} already exist${clashes.length == 1 ? 's' : ''} in ${state.folder}. '
            'Replacing keeps the constant names.',
        action: 'Replace',
      );
      if (!overwrite) return;
    }
    await state.upload(files, overwrite: overwrite);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final assets = state.visible;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  state.filter.isEmpty ? state.folder : 'Matching "${state.filter}"',
                  style: theme.textTheme.titleSmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              SizedBox(
                width: 220,
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search, size: 18),
                    hintText: 'Find in package',
                  ),
                  onChanged: state.setFilter,
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: state.busy ? null : () => _upload(context),
                icon: const Icon(Icons.upload_file, size: 18),
                label: Text('Add to ${state.folder.split('/').last}'),
              ),
            ],
          ),
        ),
        Expanded(
          child: assets.isEmpty
              ? Center(
                  child: Text(
                    state.filter.isEmpty ? 'No files here. Add some, or pick another folder.' : 'Nothing matches.',
                    style: TextStyle(color: theme.colorScheme.outline),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 230,
                    mainAxisExtent: 238,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                  ),
                  itemCount: assets.length,
                  itemBuilder: (context, i) => _AssetCard(state: state, asset: assets[i]),
                ),
        ),
      ],
    );
  }
}

class _AssetCard extends StatelessWidget {
  const _AssetCard({required this.state, required this.asset});

  final AssetsState state;
  final Asset asset;

  void _copy(String what, String text) {
    Clipboard.setData(ClipboardData(text: text));
    state.say('Copied $what: $text');
  }

  Future<void> _action(BuildContext context, String action) async {
    final a = asset;
    final uses = a.usages == 0 ? '' : ' The code uses it ${a.usages} time${a.usages == 1 ? '' : 's'}';
    switch (action) {
      case 'ref':
        _copy('reference', a.reference);
      case 'path':
        _copy('asset path', a.value);
      case 'rename':
        final name = await showDialog<String>(
          context: context,
          builder: (_) => NameDialog(
            title: 'Rename ${a.name}',
            label: 'File name',
            initial: a.name,
            action: 'Rename',
            selectBaseName: true,
            preview: (n) =>
                '${a.className}.${constantNameFor('${a.folder}/$n')}'
                '${a.usages == 0 ? '' : '\n$uses; those references will be updated.'}',
          ),
        );
        if (name != null) await state.rename(a.path, '${a.folder}/$name');
      case 'move':
        final to = await pickFolder(context, state.package!.folders, title: 'Move ${a.name} to…', current: a.folder);
        if (to != null) await state.rename(a.path, '$to/${a.name}');
      case 'delete':
        if (!context.mounted) return;
        final ok = await confirm(
          context,
          'Delete ${a.name}?',
          '${a.reference} will be removed.${a.usages == 0 ? '' : '\n\n$uses; those lines will stop compiling.'}',
          action: 'Delete',
          danger: true,
        );
        if (ok) await state.delete([a.path]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final a = asset;
    return Card.outlined(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _copy('reference', a.reference),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Container(
                color: scheme.surfaceContainerHighest,
                padding: const EdgeInsets.all(8),
                child: Tooltip(
                  message: 'Click to copy ${a.reference}',
                  child: _Preview(state: state, asset: a),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 0, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
                        Text(
                          a.constant,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: mono.copyWith(fontSize: 11.5, color: scheme.primary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${_size(a.size)} · ${a.usages == 0 ? 'unused' : '${a.usages} use${a.usages == 1 ? '' : 's'}'}',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: a.usages == 0 ? scheme.outline : scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    iconSize: 18,
                    tooltip: 'Actions',
                    onSelected: (v) => _action(context, v),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'ref', child: Text('Copy reference')),
                      PopupMenuItem(value: 'path', child: Text('Copy asset path')),
                      PopupMenuDivider(),
                      PopupMenuItem(value: 'rename', child: Text('Rename…')),
                      PopupMenuItem(value: 'move', child: Text('Move to…')),
                      PopupMenuItem(value: 'delete', child: Text('Delete…')),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _size(int bytes) => bytes < 1024
      ? '$bytes B'
      : bytes < 1024 * 1024
      ? '${(bytes / 1024).toStringAsFixed(1)} KB'
      : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}

class _Preview extends StatelessWidget {
  const _Preview({required this.state, required this.asset});

  final AssetsState state;
  final Asset asset;

  @override
  Widget build(BuildContext context) {
    final url = state.api.client.fileUrl(asset.projectPath, revision: state.revision).toString();
    Widget fallback(IconData icon) => Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40, color: Theme.of(context).colorScheme.outline),
          Text(asset.extension.toUpperCase(), style: TextStyle(color: Theme.of(context).colorScheme.outline)),
        ],
      ),
    );
    if (asset.isRaster) {
      return Image.network(url, fit: BoxFit.contain, errorBuilder: (_, _, _) => fallback(Icons.broken_image_outlined));
    }
    if (asset.isSvg) {
      return SvgPicture.network(url, fit: BoxFit.contain, placeholderBuilder: (_) => fallback(Icons.image_outlined));
    }
    return fallback(switch (asset.extension) {
      'json' => Icons.data_object,
      'ttf' || 'otf' => Icons.font_download_outlined,
      'mp3' || 'wav' || 'ogg' => Icons.audiotrack_outlined,
      'mp4' || 'webm' => Icons.movie_outlined,
      _ => Icons.insert_drive_file_outlined,
    });
  }
}

/// What the class file holds and what it will hold; plus the pubspec list.
class _Code extends StatelessWidget {
  const _Code({required this.pkg});

  final AssetPackage pkg;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget block(String title, String text) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(title, style: theme.textTheme.titleSmall),
        ),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: SelectableText(text, style: mono.copyWith(fontSize: 12.5)),
        ),
        const SizedBox(height: 16),
      ],
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (pkg.codeInSync)
          block('${pkg.classFile}', pkg.nextCode)
        else ...[
          block('${pkg.classFile} (now)', pkg.currentCode ?? ''),
          block('${pkg.classFile} (after Generate)', pkg.nextCode),
        ],
        block(
          'pubspec.yaml  flutter: assets:${pkg.pubspecInSync ? '' : '  (out of date)'}',
          [
            for (final e in pkg.pubspecInSync ? pkg.wantedEntries : (pkg.pubspecEntries ?? const [])) '- $e',
            if (!pkg.pubspecInSync) '\nafter Generate:\n${pkg.wantedEntries.map((e) => '- $e').join('\n')}',
          ].join('\n'),
        ),
      ],
    );
  }
}
