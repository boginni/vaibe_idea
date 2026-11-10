import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'console_panel.dart';
import 'profile_editor.dart';
import 'profiles_panel.dart';
import 'runner_api.dart';
import 'runner_state.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.state});

  final RunnerState state;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  double _consoleHeight = 320;

  RunnerState get state => widget.state;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final live = state.liveRun;
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyS, control: true): state.save,
            const SingleActivator(LogicalKeyboardKey.f5): state.run,
            const SingleActivator(LogicalKeyboardKey.f5, shift: true): () {
              if (live != null) state.stop(live);
            },
            const SingleActivator(LogicalKeyboardKey.backslash, control: true): () {
              if (live != null && live.canReload) state.reload(live);
            },
            const SingleActivator(LogicalKeyboardKey.backslash, control: true, shift: true): () {
              if (live != null && live.canReload) state.reload(live, full: true);
            },
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Toolbar(state: state),
                  const Divider(height: 1),
                  if (state.error case final error?)
                    _Banner(text: error, error: true, onClose: state.clearError),
                  if (state.notice case final notice?)
                    _Banner(text: notice, onClose: () => state.say(null)),
                  Expanded(
                    child: !state.connected
                        ? Center(
                            child: state.error == null
                                ? const CircularProgressIndicator()
                                : const Text('Start local_server, then reload this page.'),
                          )
                        : Row(
                            children: [
                              SizedBox(width: 290, child: ProfilesPanel(state: state)),
                              const VerticalDivider(width: 1),
                              Expanded(
                                child: LayoutBuilder(
                                  builder: (context, box) {
                                    final console = _consoleHeight.clamp(120.0, box.maxHeight - 160);
                                    return Column(
                                      children: [
                                        Expanded(child: ProfileEditor(state: state)),
                                        MouseRegion(
                                          cursor: SystemMouseCursors.resizeRow,
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onVerticalDragUpdate: (d) =>
                                                setState(() => _consoleHeight = console - d.delta.dy),
                                            child: const SizedBox(height: 6, child: Center(child: Divider(height: 1))),
                                          ),
                                        ),
                                        SizedBox(height: console, child: ConsolePanel(state: state)),
                                      ],
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.onClose, this.error = false});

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

/// Run and build controls. Both use the selected env profile.
class _Toolbar extends StatelessWidget {
  const _Toolbar({required this.state});

  final RunnerState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = state.status;
    final live = state.liveRun;
    final project = state.projectRoot?.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty).lastOrNull;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(Icons.rocket_launch_outlined, color: theme.colorScheme.primary),
          Text('App Runner', style: theme.textTheme.titleMedium),
          if (project != null)
            Tooltip(
              message: '${state.projectRoot}\nflutter: ${status?.flutter ?? '?'}',
              child: Chip(label: Text(project), visualDensity: VisualDensity.compact),
            ),
          const SizedBox(width: 12),
          Tooltip(
            message: 'Runs and builds use this env profile (--dart-define-from-file)',
            child: Chip(
              avatar: const Icon(Icons.tune, size: 16),
              label: Text(state.selected == null ? 'no env' : 'env: ${state.selected}${state.dirty ? ' •' : ''}'),
              visualDensity: VisualDensity.compact,
            ),
          ),
          _DeviceMenu(state: state),
          _Choice(
            value: state.runMode,
            options: status?.modes ?? const ['debug', 'profile', 'release'],
            onChanged: (m) => state.setRunOptions(runMode: m),
          ),
          FilledButton.icon(
            onPressed: state.connected && state.device != null ? state.run : null,
            icon: const Icon(Icons.play_arrow),
            label: const Text('Run'),
          ),
          IconButton.filledTonal(
            tooltip: 'Hot reload (Ctrl+\\)',
            onPressed: live != null && live.canReload ? () => state.reload(live) : null,
            icon: const Icon(Icons.bolt),
          ),
          IconButton.filledTonal(
            tooltip: 'Hot restart (Ctrl+Shift+\\)',
            onPressed: live != null && live.canReload && live.supportsRestart
                ? () => state.reload(live, full: true)
                : null,
            icon: const Icon(Icons.restart_alt),
          ),
          IconButton.filledTonal(
            tooltip: 'Stop (Shift+F5)',
            onPressed: live != null && live.state != 'stopping' ? () => state.stop(live) : null,
            icon: const Icon(Icons.stop),
          ),
          const SizedBox(height: 32, child: VerticalDivider()),
          _Choice(
            value: state.buildPlatform,
            options: status?.buildPlatforms ?? const ['apk'],
            onChanged: (p) => state.setRunOptions(buildPlatform: p),
          ),
          _Choice(
            value: state.buildMode,
            options: status?.modes ?? const ['release'],
            onChanged: (m) => state.setRunOptions(buildMode: m),
          ),
          OutlinedButton.icon(
            onPressed: state.connected ? state.build : null,
            icon: const Icon(Icons.build_outlined, size: 18),
            label: const Text('Build'),
          ),
          SizedBox(
            width: 170,
            child: TextField(
              decoration: const InputDecoration(hintText: 'lib/main.dart', labelText: 'Entry point'),
              style: const TextStyle(fontSize: 13),
              onChanged: (t) => state.setRunOptions(target: t),
            ),
          ),
        ],
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.value, required this.options, required this.onChanged});

  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButton<String>(
    value: options.contains(value) ? value : null,
    isDense: true,
    underline: const SizedBox(),
    items: [for (final o in options) DropdownMenuItem(value: o, child: Text(o))],
    onChanged: (v) => v == null ? null : onChanged(v),
  );
}

class _DeviceMenu extends StatelessWidget {
  const _DeviceMenu({required this.state});

  final RunnerState state;

  @override
  Widget build(BuildContext context) {
    IconData icon(Device d) => switch (d.platform) {
      final p when p.startsWith('android') => Icons.phone_android,
      final p when p.startsWith('ios') => Icons.phone_iphone,
      final p when p.startsWith('web') => Icons.public,
      _ => Icons.computer,
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButton<String>(
          value: state.devices.any((d) => d.id == state.device) ? state.device : null,
          hint: Text(state.loadingDevices ? 'Looking for devices…' : 'No device'),
          isDense: true,
          underline: const SizedBox(),
          items: [
            for (final d in state.devices)
              DropdownMenuItem(
                value: d.id,
                enabled: d.supported,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon(d), size: 16),
                    const SizedBox(width: 6),
                    Text(d.name + (d.emulator ? ' (emulator)' : '')),
                  ],
                ),
              ),
          ],
          onChanged: (id) => state.setRunOptions(device: id),
        ),
        IconButton(
          tooltip: 'Refresh devices',
          onPressed: state.loadingDevices ? null : () => state.loadDevices(refresh: true),
          icon: state.loadingDevices
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.refresh, size: 18),
        ),
      ],
    );
  }
}
