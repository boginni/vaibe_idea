import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'server_controller.dart';

const _mono = TextStyle(fontFamily: 'LogMono', fontFamilyFallback: ['monospace'], fontSize: 12.5);

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.controller});

  final ServerController controller;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final _port = TextEditingController(text: '${c.port}');
  final _scroll = ScrollController();
  int _shownLines = 0;

  ServerController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    c.checkPort();
  }

  @override
  void dispose() {
    _port.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _pickProject() async {
    final path = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Flutter project folder',
      initialDirectory: c.project,
    );
    if (path == null) return;
    final problem = ServerController.checkProject(path);
    if (problem != null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$path: $problem')));
      }
      return;
    }
    c.setProject(path);
  }

  void _followLog() {
    if (c.log.length == _shownLines) return;
    _shownLines = c.log.length;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients && _scroll.position.pixels >= _scroll.position.maxScrollExtent - 40) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        _followLog();
        final theme = Theme.of(context);
        return Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _StatusBar(controller: c),
              if (c.error case final error?)
                Container(
                  color: theme.colorScheme.errorContainer,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Text(error),
                ),
              if (c.localServerDir == null)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'local_server not found. Run this app from inside xpackages/ '
                    '(e.g. `cd xpackages/server_manager && flutter run -d linux`).',
                  ),
                )
              else
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: 400, child: _settings(theme)),
                      const VerticalDivider(width: 1),
                      Expanded(child: _log(theme)),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _settings(ThemeData theme) {
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(text, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
    );
    final project = c.project;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        label('PROJECT'),
        Card.outlined(
          child: ListTile(
            leading: const Icon(Icons.folder_outlined),
            title: Text(project == null ? 'No project' : project.split('/').last),
            subtitle: project == null ? const Text('Pick the Flutter app the tools work on') : Text(project),
            trailing: FilledButton.tonal(onPressed: _pickProject, child: const Text('Choose…')),
          ),
        ),
        if (c.recent.where((r) => r != project).isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Recent', style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.outline)),
          for (final r in c.recent.where((r) => r != project))
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.only(left: 4),
              leading: const Icon(Icons.history, size: 18),
              title: Text(r.split('/').last),
              subtitle: Text(r, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: ServerController.checkProject(r) == null ? () => c.setProject(r) : null,
              trailing: IconButton(
                tooltip: 'Forget',
                icon: const Icon(Icons.close, size: 16),
                onPressed: () => c.forget(r),
              ),
            ),
        ],
        label('SERVER'),
        Row(
          children: [
            SizedBox(
              width: 110,
              child: TextField(
                controller: _port,
                decoration: const InputDecoration(labelText: 'Port'),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (v) {
                  final port = int.tryParse(v);
                  if (port != null && port > 0 && port < 65536) {
                    c.setOptions(port: port);
                    c.checkPort();
                  }
                },
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: SwitchListTile(
                dense: true,
                value: c.allowExec,
                title: const Text('Allow shell commands'),
                subtitle: const Text('/api/exec'),
                onChanged: (v) => c.setOptions(allowExec: v),
              ),
            ),
          ],
        ),
        label('TOOL SERVED AT /'),
        RadioGroup<String?>(
          groupValue: c.webTool,
          onChanged: (v) => c.setOptions(webTool: v, clearWebTool: v == null),
          child: Column(
            children: [
              const RadioListTile<String?>(dense: true, value: null, title: Text('None (API only)')),
              for (final t in c.tools)
                RadioListTile<String?>(
                  dense: true,
                  value: t.name,
                  enabled: t.built,
                  title: Text(t.name),
                  subtitle: t.built ? null : Text('not built: cd xpackages/${t.name} && flutter build web'),
                ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: c.rescanTools,
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('Look for builds again'),
          ),
        ),
        label('USING'),
        SelectableText('local_server: ${c.localServerDir}\ndart: ${c.dart}', style: _mono.copyWith(fontSize: 11.5)),
      ],
    );
  }

  Widget _log(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
          child: Row(
            children: [
              Text('Log', style: theme.textTheme.titleSmall),
              const Spacer(),
              IconButton(
                tooltip: 'Copy',
                onPressed: c.log.isEmpty
                    ? null
                    : () => Clipboard.setData(ClipboardData(text: c.log.map((l) => l.text).join('\n'))),
                icon: const Icon(Icons.copy_all, size: 18),
              ),
              IconButton(
                tooltip: 'Clear',
                onPressed: c.log.isEmpty ? null : c.clearLog,
                icon: const Icon(Icons.clear_all, size: 18),
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
            child: c.log.isEmpty
                ? Center(
                    child: Text('Server output shows up here.', style: TextStyle(color: theme.colorScheme.outline)),
                  )
                : SelectionArea(
                    child: ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.all(10),
                      itemCount: c.log.length,
                      itemBuilder: (context, i) {
                        final l = c.log[i];
                        return Text(
                          l.text,
                          style: _mono.copyWith(
                            color: l.error ? theme.colorScheme.error : theme.colorScheme.onSurfaceVariant,
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

/// State, address and the start/stop buttons.
class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.controller});

  final ServerController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final theme = Theme.of(context);
    final (color, text) = switch (c.status) {
      ServerStatus.running => (Colors.green, 'Running on ${c.url}'),
      ServerStatus.starting => (Colors.amber, 'Starting… (compiling the server takes a few seconds)'),
      ServerStatus.stopping => (Colors.amber, 'Stopping…'),
      ServerStatus.failed => (theme.colorScheme.error, 'Stopped with an error'),
      ServerStatus.stopped => (theme.colorScheme.outline, 'Stopped'),
    };
    final foreign = c.foreign;
    final busy = c.status == ServerStatus.starting || c.status == ServerStatus.stopping;
    return Container(
      color: theme.colorScheme.surfaceContainer,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          Icon(Icons.dns_outlined, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Text('Server Manager', style: theme.textTheme.titleMedium),
          const SizedBox(width: 24),
          Icon(Icons.circle, size: 12, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, overflow: TextOverflow.ellipsis),
                if (c.info case final info? when c.alive)
                  Text(
                    'project ${info.defaultProject} · modules: ${info.modules.join(', ')}',
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
                  )
                else if (foreign != null && !c.alive)
                  Text(
                    'Port ${c.port} is used by a server not started here (project ${foreign.defaultProject})',
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: Colors.amber),
                  ),
              ],
            ),
          ),
          if (c.needsRestart) ...[
            Text('Settings changed', style: TextStyle(color: Colors.amber.shade300)),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              onPressed: busy ? null : c.restart,
              icon: const Icon(Icons.restart_alt, size: 18),
              label: const Text('Restart'),
            ),
            const SizedBox(width: 8),
          ],
          if (c.status == ServerStatus.running) ...[
            OutlinedButton.icon(
              onPressed: () => c.openInBrowser(),
              icon: const Icon(Icons.open_in_browser, size: 18),
              label: Text(c.webTool == null ? 'Open API info' : 'Open ${c.webTool}'),
            ),
            const SizedBox(width: 8),
          ],
          if (c.alive)
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: theme.colorScheme.error),
              onPressed: busy ? null : c.stop,
              icon: const Icon(Icons.stop, size: 18),
              label: const Text('Stop'),
            )
          else
            FilledButton.icon(
              onPressed: c.project == null || busy ? null : c.start,
              icon: const Icon(Icons.play_arrow, size: 18),
              label: const Text('Start'),
            ),
        ],
      ),
    );
  }
}
