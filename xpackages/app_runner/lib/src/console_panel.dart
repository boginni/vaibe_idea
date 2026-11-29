import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'profile_editor.dart' show mono;
import 'runner_api.dart';
import 'runner_state.dart';

/// Runs and builds as tabs, with the shown one's output.
class ConsolePanel extends StatefulWidget {
  const ConsolePanel({super.key, required this.state});

  final RunnerState state;

  @override
  State<ConsolePanel> createState() => _ConsolePanelState();
}

class _ConsolePanelState extends State<ConsolePanel> {
  final _scroll = ScrollController();
  String _filter = '';

  /// Follow new output unless the user scrolled up.
  bool _follow = true;
  String? _shown;
  int _lineCount = 0;

  RunnerState get state => widget.state;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (!_scroll.hasClients) return;
      final p = _scroll.position;
      _follow = p.pixels >= p.maxScrollExtent - 24;
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Color _stateColor(Session s, ColorScheme scheme) => switch (s.state) {
    'running' || 'done' => Colors.green,
    'starting' || 'building' || 'reloading' || 'stopping' => Colors.amber,
    'failed' => scheme.error,
    _ => scheme.outline,
  };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final session = state.current;
        final all = session == null ? const <LogLine>[] : state.logs[session.id] ?? const <LogLine>[];
        final filter = _filter.toLowerCase();
        final lines = filter.isEmpty ? all : all.where((l) => l.text.toLowerCase().contains(filter)).toList();
        if (session?.id != _shown) {
          _shown = session?.id;
          _follow = true;
        }
        if (_follow && lines.length != _lineCount) _scrollToEnd();
        _lineCount = lines.length;

        return Container(
          color: scheme.surfaceContainerLowest,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            if (state.sessions.isEmpty)
                              Padding(
                                padding: const EdgeInsets.all(8),
                                child: Text(
                                  'Console: runs and builds show up here. F5 runs, Ctrl+\\ hot reloads.',
                                  style: TextStyle(color: scheme.outline),
                                ),
                              ),
                            for (final s in state.sessions)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ChoiceChip(
                                  selected: s.id == session?.id,
                                  showCheckmark: false,
                                  visualDensity: VisualDensity.compact,
                                  avatar: Icon(Icons.circle, size: 10, color: _stateColor(s, scheme)),
                                  label: Text('${s.title} · ${s.mode}${s.profile == null ? '' : ' · ${s.profile}'}'),
                                  onSelected: (_) => state.show(s.id),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 180,
                      child: TextField(
                        style: const TextStyle(fontSize: 13),
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.filter_list, size: 18),
                          hintText: 'Filter',
                        ),
                        onChanged: (f) => setState(() => _filter = f),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy output',
                      onPressed: lines.isEmpty
                          ? null
                          : () => Clipboard.setData(ClipboardData(text: lines.map((l) => l.text).join('\n'))),
                      icon: const Icon(Icons.copy_all, size: 18),
                    ),
                    IconButton(
                      tooltip: 'Remove finished',
                      onPressed: state.sessions.any((s) => !s.alive) ? state.clearFinished : null,
                      icon: const Icon(Icons.clear_all, size: 18),
                    ),
                  ],
                ),
              ),
              if (session != null) _SessionInfo(session: session, state: state, color: _stateColor(session, scheme)),
              const Divider(height: 1),
              Expanded(
                child: SelectionArea(
                  child: ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                    itemCount: lines.length,
                    itemExtent: 19,
                    itemBuilder: (context, i) {
                      final l = lines[i];
                      final color = switch (l.kind) {
                        'err' => scheme.error,
                        'app' => scheme.onSurface,
                        'progress' => scheme.outline,
                        'system' => scheme.primary,
                        _ => scheme.onSurfaceVariant,
                      };
                      return Text(
                        l.text,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        softWrap: false,
                        style: mono.copyWith(
                          fontSize: 12.5,
                          color: color,
                          fontStyle: l.kind == 'progress' ? FontStyle.italic : null,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SessionInfo extends StatelessWidget {
  const _SessionInfo({required this.session, required this.state, required this.color});

  final Session session;
  final RunnerState state;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = session;
    Widget copy(String label, String value) => TextButton.icon(
      onPressed: () {
        Clipboard.setData(ClipboardData(text: value));
        state.say('Copied $label: $value');
      },
      icon: const Icon(Icons.copy, size: 14),
      label: Text(label),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 8, 4),
      child: Row(
        children: [
          if (s.alive && s.state != 'running')
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          Text(
            s.state,
            style: TextStyle(color: color, fontWeight: FontWeight.w600),
          ),
          if (s.progress case final progress?) ...[
            const SizedBox(width: 8),
            Text(progress, style: TextStyle(color: theme.colorScheme.outline)),
          ],
          const SizedBox(width: 12),
          Expanded(
            child: Tooltip(
              message: s.command,
              child: Text(
                s.command,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: mono.copyWith(fontSize: 12, color: theme.colorScheme.outline),
              ),
            ),
          ),
          if (s.artifact case final a?) copy('Built: $a', a),
          if (s.webUrl case final u?) copy('Web URL', u),
          if (s.devToolsUri case final u? when s.alive) copy('DevTools', u),
          if (s.isRun && s.alive && s.profileChanged)
            TextButton.icon(
              onPressed: () => state.rerun(s),
              icon: const Icon(Icons.sync_problem, size: 16),
              label: const Text('Profile changed: run again'),
            ),
          if (s.alive)
            TextButton.icon(
              onPressed: s.state == 'stopping' ? null : () => state.stop(s),
              icon: const Icon(Icons.stop, size: 16),
              label: const Text('Stop'),
            ),
        ],
      ),
    );
  }
}
