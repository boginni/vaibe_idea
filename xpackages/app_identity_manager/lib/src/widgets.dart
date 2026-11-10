import 'package:flutter/material.dart';

import 'api.dart';
import 'app_state.dart';

const platformIcons = {
  'android': Icons.android,
  'ios': Icons.apple,
  'linux': Icons.computer,
};

String platformLabel(String p) => switch (p) {
      'ios' => 'iOS',
      'android' => 'Android',
      'linux' => 'Linux',
      _ => p,
    };

/// An icon file served by the companion server, on a checkerboard so
/// transparency is visible.
class ProjectImage extends StatelessWidget {
  const ProjectImage({super.key, required this.state, required this.path, this.size = 64});

  final AppState state;
  final String path;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: CheckerPainter(Theme.of(context).colorScheme.surfaceContainerHighest),
        child: Image.network(
          state.fileUrl(path).toString(),
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
        ),
      ),
    );
  }
}

class CheckerPainter extends CustomPainter {
  CheckerPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const cell = 8.0;
    final paint = Paint()..color = color;
    for (var y = 0.0; y < size.height; y += cell) {
      for (var x = 0.0; x < size.width; x += cell) {
        if (((x + y) / cell).round().isEven) {
          canvas.drawRect(Rect.fromLTWH(x, y, cell, cell), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(CheckerPainter old) => old.color != color;
}

/// Shows what a write endpoint changed, with an optional follow-up `git diff`.
Future<void> showReport(
  BuildContext context,
  AppState state,
  String title,
  Map<String, ChangeReport> reports,
) {
  final changed = [for (final r in reports.values) ...r.changed];
  return showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 560,
        child: ListView(shrinkWrap: true, children: [
          for (final MapEntry(key: platform, value: r) in reports.entries) ...[
            if (reports.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Text(platformLabel(platform), style: Theme.of(context).textTheme.titleSmall),
              ),
            for (final w in r.warnings)
              ListTile(
                dense: true,
                leading: const Icon(Icons.warning_amber, color: Colors.orange),
                title: SelectableText(w),
              ),
            if (r.changed.isEmpty)
              const ListTile(dense: true, title: Text('Nothing changed.')),
            for (final c in r.changed)
              ListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                leading: const Icon(Icons.edit_note, size: 18),
                title: Text(c, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
              ),
          ],
        ]),
      ),
      actions: [
        if (state.execAllowed && changed.isNotEmpty)
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              final r = await state.exec('git status --short && git diff --stat');
              if (r != null && context.mounted) showShellResult(context, r);
            },
            child: const Text('git status'),
          ),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK')),
      ],
    ),
  );
}

Future<void> showShellResult(BuildContext context, ShellResult r) => showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('\$ ${r.command}', style: const TextStyle(fontFamily: 'monospace', fontSize: 15)),
        content: SizedBox(width: 720, child: SingleChildScrollView(child: ShellOutput(result: r))),
        actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
      ),
    );

class ShellOutput extends StatelessWidget {
  const ShellOutput({super.key, required this.result});

  final ShellResult result;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.35);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (result.stdout.isNotEmpty) SelectableText(result.stdout, style: mono),
      if (result.stderr.isNotEmpty)
        SelectableText(result.stderr, style: mono.copyWith(color: scheme.error)),
      const SizedBox(height: 6),
      Text(
        'exit ${result.exitCode}${result.timedOut ? ' (timed out)' : ''} · ${result.duration.inMilliseconds} ms',
        style: TextStyle(
          fontSize: 11,
          color: result.exitCode == 0 ? scheme.primary : scheme.error,
        ),
      ),
    ]);
  }
}

class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.title, this.leading, this.trailing, required this.child});

  final String title;
  final IconData? leading;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (leading != null) ...[Icon(leading, size: 20), const SizedBox(width: 8)],
            Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
            ?trailing,
          ]),
          const SizedBox(height: 12),
          child,
        ]),
      ),
    );
  }
}
