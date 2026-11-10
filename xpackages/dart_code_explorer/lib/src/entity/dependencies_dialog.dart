import 'package:flutter/material.dart';

import '../ide.dart';
import '../state.dart';

/// Everything the repository's layer files use from elsewhere, grouped by
/// origin (this project, workspace packages, pub, SDK).
Future<void> showDependencies(BuildContext context, ExplorerState state, String repository) async {
  final res = await state.run(() => state.api.get('/dependencies', {'name': repository}));
  if (res == null || !context.mounted) return;
  final groups = (res['groups'] as List).cast<Map<String, Object?>>();
  final layerFiles = (res['layerFiles'] as List).cast<String>();
  await showDialog<void>(
    context: context,
    builder: (context) {
      final t = Theme.of(context).textTheme;
      const mono = TextStyle(fontFamily: 'monospace', fontSize: 11.5);
      return Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: SizedBox(
          width: 820,
          height: MediaQuery.sizeOf(context).height * 0.8,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 4),
              child: Text('What $repository depends on', style: t.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text('Used by its layer files: ${layerFiles.map((f) => f.split('/').last).join(', ')}',
                  style: t.bodySmall),
            ),
            Expanded(
              child: ListView(padding: const EdgeInsets.all(16), children: [
                for (final g in groups)
                  ExpansionTile(
                    initiallyExpanded: g['origin'] != 'dart sdk',
                    title: Text('${g['origin']}  (${(g['items'] as List).length})', style: t.titleSmall),
                    children: [
                      for (final item in (g['items'] as List).cast<Map<String, Object?>>())
                        ListTile(
                          dense: true,
                          title: Text('${item['name']}', style: mono.copyWith(fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            '${item['where']}\nused ${item['count']}× in '
                            '${(item['usedIn'] as List).map((f) => '$f'.split('/').last).join(', ')}',
                            style: mono,
                          ),
                          isThreeLine: true,
                          trailing: '${item['where']}'.contains(':')
                              ? null
                              : IdeButton(state: state, path: item['where'] as String),
                        ),
                    ],
                  ),
              ]),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
              ),
            ),
          ]),
        ),
      );
    },
  );
}
