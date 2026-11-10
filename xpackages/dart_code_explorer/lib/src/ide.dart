import 'package:flutter/material.dart';

import 'state.dart';

/// Small "open in Android Studio" button for a file (and line).
class IdeButton extends StatelessWidget {
  const IdeButton({super.key, required this.state, required this.path, this.line, this.size = 16});

  final ExplorerState state;
  final String path;
  final int? line;
  final double size;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Open in IDE: $path${line == null ? '' : ':$line'}',
        visualDensity: VisualDensity.compact,
        iconSize: size,
        icon: const Icon(Icons.open_in_new),
        onPressed: () => state.openInIde(path, line: line),
      );
}

/// Text that opens [path] in the IDE when tapped.
class IdeLink extends StatelessWidget {
  const IdeLink({super.key, required this.state, required this.path, this.line, required this.child});

  final ExplorerState state;
  final String path;
  final int? line;
  final Widget child;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Open in IDE: $path${line == null ? '' : ':$line'}',
        waitDuration: const Duration(milliseconds: 500),
        child: InkWell(onTap: () => state.openInIde(path, line: line), child: child),
      );
}
