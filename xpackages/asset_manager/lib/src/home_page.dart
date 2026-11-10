import 'package:flutter/material.dart';

import 'assets_api.dart';
import 'assets_state.dart';
import 'dialogs.dart';
import 'package_view.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.state});

  final AssetsState state;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final theme = Theme.of(context);
        final project = state.projectRoot?.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty).lastOrNull;
        return Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    Icon(Icons.perm_media_outlined, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Text('Asset Manager', style: theme.textTheme.titleMedium),
                    const SizedBox(width: 12),
                    if (project != null)
                      Tooltip(
                        message: state.projectRoot!,
                        child: Chip(label: Text(project), visualDensity: VisualDensity.compact),
                      ),
                    const Spacer(),
                    if (state.busy)
                      const Padding(
                        padding: EdgeInsets.only(right: 12),
                        child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      ),
                    IconButton(
                      tooltip: 'Reload from disk',
                      onPressed: state.connected ? state.refresh : null,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              if (state.error case final error?) NoticeBar(text: error, error: true, onClose: state.clearError),
              if (state.notice case final notice?) NoticeBar(text: notice, onClose: () => state.say(null)),
              Expanded(
                child: !state.connected
                    ? Center(
                        child: state.error == null
                            ? const CircularProgressIndicator()
                            : const Text('Start local_server, then reload this page.'),
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(width: 270, child: _PackageList(state: state)),
                          const VerticalDivider(width: 1),
                          Expanded(
                            child: state.package == null
                                ? const Center(child: Text('Pick a package.'))
                                : PackageView(state: state),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class NoticeBar extends StatelessWidget {
  const NoticeBar({super.key, required this.text, required this.onClose, this.error = false});

  final String text;
  final VoidCallback onClose;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: error ? scheme.errorContainer : scheme.secondaryContainer,
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      child: Row(
        children: [
          Icon(error ? Icons.error_outline : Icons.info_outline, size: 18),
          const SizedBox(width: 10),
          Expanded(child: Text(text, maxLines: 4, overflow: TextOverflow.ellipsis)),
          IconButton(icon: const Icon(Icons.close, size: 18), onPressed: onClose),
        ],
      ),
    );
  }
}

/// Packages with managed assets first, then the others (which can be set up).
class _PackageList extends StatelessWidget {
  const _PackageList({required this.state});

  final AssetsState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final managed = [
      for (final p in state.packages)
        if (p.setUp) p,
    ];
    final others = [
      for (final p in state.packages)
        if (!p.setUp) p,
    ];

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(text, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.outline)),
    );

    Widget tile(PackageSummary p) {
      final selected = state.package?.name == p.name;
      return ListTile(
        dense: true,
        selected: selected,
        leading: Icon(p.setUp ? Icons.folder_special_outlined : Icons.inventory_2_outlined, size: 20),
        title: Text(p.name),
        subtitle: p.setUp
            ? Text('${p.className} · ${p.assetCount} asset${p.assetCount == 1 ? '' : 's'}')
            : Text(p.hasAssets ? 'assets/ but no generated class' : 'no assets'),
        trailing: !p.setUp
            ? null
            : p.inSync
            ? null
            : Tooltip(
                message: 'Generated class or pubspec out of date',
                child: Icon(Icons.sync_problem, size: 18, color: theme.colorScheme.error),
              ),
        onTap: () => state.open(p.name),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            children: [
              header('ASSET PACKAGES'),
              if (managed.isEmpty)
                const Padding(padding: EdgeInsets.all(16), child: Text('None yet. Set one up below or create one.')),
              for (final p in managed) tile(p),
              if (others.isNotEmpty) header('OTHER PACKAGES'),
              for (final p in others) tile(p),
            ],
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(12),
          child: OutlinedButton.icon(
            onPressed: state.busy
                ? null
                : () async {
                    final r = await showDialog<NewPackageResult>(
                      context: context,
                      builder: (_) => const NewPackageDialog(),
                    );
                    if (r != null) {
                      await state.createPackage(r.name, className: r.className, description: r.description);
                    }
                  },
            icon: const Icon(Icons.add),
            label: const Text('New asset package'),
          ),
        ),
      ],
    );
  }
}
