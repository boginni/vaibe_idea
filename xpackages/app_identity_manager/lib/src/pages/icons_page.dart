import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../widgets.dart';

class IconsPage extends StatefulWidget {
  const IconsPage({super.key, required this.state});

  final AppState state;

  @override
  State<IconsPage> createState() => _IconsPageState();
}

class _IconsPageState extends State<IconsPage> {
  Uint8List? _source;
  String? _sourceName;
  final Set<String> _platforms = {};
  final _background = TextEditingController(text: '#FFFFFF');
  bool _adaptive = true;
  double _fgScale = 0.66;

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    _platforms.addAll(platforms.where(state.hasPlatform));
  }

  @override
  void dispose() {
    _background.dispose();
    super.dispose();
  }

  Color? get _bgColor {
    final hex = _background.text.replaceFirst('#', '');
    if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
    return Color(int.parse('FF$hex', radix: 16));
  }

  Future<void> _pick() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
      withData: true,
    );
    final file = result?.files.singleOrNull;
    if (file?.bytes == null) return;
    setState(() {
      _source = file!.bytes;
      _sourceName = file.name;
    });
  }

  Future<void> _apply() async {
    final report = await state.setIcon(
      image: _source!,
      platforms: _platforms.toList(),
      background: _background.text.startsWith('#') ? _background.text : '#${_background.text}',
      androidAdaptive: _adaptive,
      androidForegroundScale: _fgScale,
    );
    if (report != null && mounted) {
      await showReport(context, state, 'Icons generated', {'icons': report});
    }
  }

  @override
  Widget build(BuildContext context) {
    final bg = _bgColor;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionCard(
          title: 'New icon',
          leading: Icons.upload_file,
          trailing: FilledButton.tonalIcon(
            onPressed: _pick,
            icon: const Icon(Icons.folder_open),
            label: Text(_source == null ? 'Choose image' : 'Replace'),
          ),
          child: _source == null
              ? const Text('Pick a square PNG, ideally 1024×1024 or larger. '
                  'Transparent PNGs work best for Android adaptive icons.')
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_sourceName ?? '', style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 12),
                  Wrap(spacing: 20, runSpacing: 16, children: [
                    _Preview(label: 'Source', child: _checker(Image.memory(_source!))),
                    _Preview(
                      label: 'Android (circle)',
                      child: ClipOval(child: _adaptiveLayer(bg)),
                    ),
                    _Preview(
                      label: 'Android (squircle)',
                      child: ClipRRect(borderRadius: BorderRadius.circular(28), child: _adaptiveLayer(bg)),
                    ),
                    _Preview(
                      label: 'iOS',
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: ColoredBox(color: bg ?? Colors.white, child: Image.memory(_source!)),
                      ),
                    ),
                    _Preview(label: 'Linux', child: Image.memory(_source!)),
                  ]),
                ]),
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Options',
          leading: Icons.tune,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, children: [
              for (final p in platforms)
                FilterChip(
                  avatar: Icon(platformIcons[p], size: 18),
                  label: Text(platformLabel(p)),
                  selected: _platforms.contains(p),
                  onSelected: state.hasPlatform(p)
                      ? (v) => setState(() => v ? _platforms.add(p) : _platforms.remove(p))
                      : null,
                ),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              SizedBox(
                width: 180,
                child: TextField(
                  controller: _background,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[#0-9a-fA-F]'))],
                  decoration: InputDecoration(
                    labelText: 'Background',
                    errorText: bg == null ? '#RRGGBB' : null,
                    prefixIcon: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: Theme.of(context).dividerColor),
                        ),
                      ),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('Used to flatten iOS icons (no transparency allowed) '
                    'and as the Android adaptive background layer.'),
              ),
            ]),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _adaptive,
              onChanged: (v) => setState(() => _adaptive = v),
              title: const Text('Android adaptive icon'),
              subtitle: const Text('Writes foreground / background / monochrome layers and mipmap-anydpi-v26 XML.'),
            ),
            if (_adaptive)
              Row(children: [
                const Text('Foreground size'),
                Expanded(
                  child: Slider(
                    value: _fgScale,
                    min: 0.4,
                    max: 1.0,
                    divisions: 60,
                    label: '${(_fgScale * 100).round()}%',
                    onChanged: (v) => setState(() => _fgScale = v),
                  ),
                ),
                SizedBox(width: 48, child: Text('${(_fgScale * 100).round()}%')),
              ]),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _source == null || _platforms.isEmpty || bg == null || state.busy ? null : _apply,
                icon: const Icon(Icons.auto_fix_high),
                label: const Text('Generate & write icons'),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        for (final p in platforms)
          if (state.iconsFor(p).isNotEmpty) ...[
            SectionCard(
              title: 'Current ${platformLabel(p)} icons',
              leading: platformIcons[p],
              child: Wrap(spacing: 12, runSpacing: 12, children: [
                for (final icon in state.iconsFor(p))
                  Tooltip(
                    message: icon['path'] as String,
                    child: SizedBox(
                      width: 96,
                      child: Column(children: [
                        ProjectImage(state: state, path: icon['path'] as String, size: 64),
                        const SizedBox(height: 4),
                        Text(
                          '${icon['label']}\n${icon['width']}×${icon['height']}',
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ]),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 12),
          ],
      ],
    );
  }

  Widget _checker(Widget child) => CustomPaint(
        painter: CheckerPainter(Theme.of(context).colorScheme.surfaceContainerHighest),
        child: child,
      );

  /// Approximates the launcher: 108dp canvas, artwork scaled to [_fgScale],
  /// and the outer 18dp cropped by the mask (so we show the inner 72dp).
  Widget _adaptiveLayer(Color? bg) {
    return ColoredBox(
      color: bg ?? Colors.white,
      child: OverflowBox(
        maxWidth: 96 * 108 / 72,
        maxHeight: 96 * 108 / 72,
        child: Center(
          child: FractionallySizedBox(
            widthFactor: _fgScale,
            heightFactor: _fgScale,
            child: Image.memory(_source!),
          ),
        ),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      SizedBox.square(dimension: 96, child: child),
      const SizedBox(height: 6),
      Text(label, style: Theme.of(context).textTheme.labelSmall),
    ]);
  }
}
