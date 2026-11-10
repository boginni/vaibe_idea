import 'package:flutter/material.dart';

import '../app_state.dart';
import '../widgets.dart';

class OverviewPage extends StatelessWidget {
  const OverviewPage({super.key, required this.state});

  final AppState state;

  /// The biggest icon per platform is the most representative preview.
  String? _heroIcon(String platform) {
    final icons = state.iconsFor(platform)
        .where((i) => !(i['path'] as String).contains(RegExp(r'_(background|foreground|monochrome)')))
        .toList()
      ..sort((a, b) => ((b['width'] as int?) ?? 0).compareTo((a['width'] as int?) ?? 0));
    return icons.isEmpty ? null : icons.first['path'] as String;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(state.projectRoot ?? '', style: t.bodySmall),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final platform in platforms)
              SizedBox(
                width: 340,
                child: SectionCard(
                  title: platformLabel(platform),
                  leading: platformIcons[platform],
                  child: state.hasPlatform(platform)
                      ? _PlatformSummary(state: state, platform: platform, hero: _heroIcon(platform))
                      : Text('No $platform/ folder in this project.', style: t.bodyMedium),
                ),
              ),
          ],
        ),
        if (state.execAllowed) ...[
          const SizedBox(height: 16),
          SectionCard(
            title: 'Working tree',
            leading: Icons.commit,
            trailing: TextButton.icon(
              onPressed: () async {
                final r = await state.exec('git status --short -- android ios linux');
                if (r != null && context.mounted) showShellResult(context, r);
              },
              icon: const Icon(Icons.play_arrow),
              label: const Text('git status'),
            ),
            child: Text(
              'Every change is written straight to disk. Commit before experimenting '
              'so you can roll back with git.',
              style: t.bodyMedium,
            ),
          ),
        ],
      ],
    );
  }
}

class _PlatformSummary extends StatelessWidget {
  const _PlatformSummary({required this.state, required this.platform, required this.hero});

  final AppState state;
  final String platform;
  final String? hero;

  @override
  Widget build(BuildContext context) {
    final ids = state.idsFor(platform);
    final t = Theme.of(context).textTheme;
    final icons = state.iconsFor(platform);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: hero == null
            ? Container(
                width: 72,
                height: 72,
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: const Icon(Icons.hide_image_outlined),
              )
            : ProjectImage(state: state, path: hero!, size: 72),
      ),
      const SizedBox(width: 16),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Package ID', style: t.labelSmall),
          SelectableText('${ids['id'] ?? '—'}', style: t.titleSmall?.copyWith(fontFamily: 'monospace')),
          if (platform == 'android' && ids['namespace'] != ids['id'])
            Text('namespace: ${ids['namespace']}', style: t.bodySmall),
          const SizedBox(height: 8),
          Text('${icons.length} icon file${icons.length == 1 ? '' : 's'}', style: t.bodySmall),
          if (platform == 'linux' && (state.project?['icons'] as Map?)?['linuxWired'] != true)
            Text('Window icon not wired yet', style: t.bodySmall?.copyWith(color: Colors.orange)),
          Text('${ids['file'] ?? ''}', style: t.bodySmall),
        ]),
      ),
    ]);
  }
}
