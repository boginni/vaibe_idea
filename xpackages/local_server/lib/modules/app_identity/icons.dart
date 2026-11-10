import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import 'package_id.dart' show ChangeReport;
import 'package:local_server/local_server.dart';

const _androidRes = 'android/app/src/main/res';
const _iosIconSet = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
const _linuxIcon = 'linux/runner/resources/app_icon.png';

const _androidDensities = {
  'mdpi': 1.0,
  'hdpi': 1.5,
  'xhdpi': 2.0,
  'xxhdpi': 3.0,
  'xxxhdpi': 4.0,
};

class IconOptions {
  IconOptions({
    required this.platforms,
    this.background = const [255, 255, 255],
    this.androidAdaptive = true,
    this.androidForegroundScale = 0.66,
  });

  factory IconOptions.fromJson(Map<String, Object?> json) => IconOptions(
        platforms: (json['platforms'] as List? ?? const []).cast<String>(),
        background: parseHexColor(json['background'] as String? ?? '#FFFFFF'),
        androidAdaptive: json['androidAdaptive'] as bool? ?? true,
        androidForegroundScale:
            (json['androidForegroundScale'] as num?)?.toDouble() ?? 0.66,
      );

  final List<String> platforms;

  /// RGB used to flatten iOS icons (no alpha allowed) and as the Android
  /// adaptive background layer.
  final List<int> background;
  final bool androidAdaptive;

  /// How much of the 108dp adaptive canvas the artwork covers. 0.66 keeps it
  /// inside the 66dp safe zone that every launcher mask shows.
  final double androidForegroundScale;
}

List<int> parseHexColor(String hex) {
  final h = hex.replaceFirst('#', '');
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(h)) {
    throw BadRequest('Background must be #RRGGBB, got "$hex".');
  }
  return [
    int.parse(h.substring(0, 2), radix: 16),
    int.parse(h.substring(2, 4), radix: 16),
    int.parse(h.substring(4, 6), radix: 16),
  ];
}

// ---------------------------------------------------------------------------
// Listing
// ---------------------------------------------------------------------------

Map<String, Object?> listIcons(Project project) {
  Map<String, Object?> entry(String rel, {String? label}) {
    final size = pngSize(project.file(rel));
    return {
      'path': rel,
      'label': label ?? p.basename(rel),
      'width': size?.width,
      'height': size?.height,
    };
  }

  final android = <Map<String, Object?>>[];
  if (project.exists(_androidRes)) {
    for (final density in _androidDensities.keys) {
      for (final name in [
        'ic_launcher',
        'ic_launcher_round',
        'ic_launcher_foreground',
        'ic_launcher_background',
        'ic_launcher_monochrome',
      ]) {
        final rel = '$_androidRes/mipmap-$density/$name.png';
        if (project.exists(rel)) android.add(entry(rel, label: '$density · $name'));
      }
    }
  }

  final ios = <Map<String, Object?>>[];
  final contents = '$_iosIconSet/Contents.json';
  if (project.exists(contents)) {
    final seen = <String>{};
    for (final image in _iosImages(project)) {
      final file = image['filename'] as String?;
      if (file == null || !seen.add(file)) continue;
      final rel = '$_iosIconSet/$file';
      if (project.exists(rel)) {
        ios.add(entry(rel, label: '${image['idiom']} ${image['size']} @${image['scale'] ?? '1x'}'));
      }
    }
  }

  final linux = <Map<String, Object?>>[];
  if (project.exists(_linuxIcon)) linux.add(entry(_linuxIcon));

  return {
    'android': android,
    'ios': ios,
    'linux': linux,
    'linuxWired': project.exists('linux') && _linuxIsWired(project),
  };
}

List<Map<String, Object?>> _iosImages(Project project) {
  final json = jsonDecode(project.file('$_iosIconSet/Contents.json').readAsStringSync())
      as Map<String, Object?>;
  return (json['images'] as List? ?? const []).cast<Map<String, Object?>>();
}

// ---------------------------------------------------------------------------
// Generation
// ---------------------------------------------------------------------------

ChangeReport applyIcon(Project project, Uint8List sourceBytes, IconOptions options) {
  final decoded = img.decodeImage(sourceBytes);
  if (decoded == null) throw BadRequest('Could not decode the uploaded image.');
  final report = ChangeReport();
  if (decoded.width != decoded.height) {
    report.warnings.add('Source is ${decoded.width}x${decoded.height}; it was center-cropped to a square.');
  }
  if (decoded.width < 1024 || decoded.height < 1024) {
    report.warnings.add('Source is smaller than 1024x1024; large icons will be upscaled and blurry.');
  }
  final source = _squareRgba(decoded);

  for (final platform in options.platforms) {
    switch (platform) {
      case 'android':
        _applyAndroid(project, source, options, report);
      case 'ios':
        _applyIos(project, source, options, report);
      case 'linux':
        _applyLinux(project, source, report);
      default:
        throw BadRequest('Unknown platform "$platform".');
    }
  }
  return report;
}

img.Image _squareRgba(img.Image src) {
  var image = src.numChannels == 4 ? src : src.convert(numChannels: 4);
  if (image.width != image.height) {
    final side = image.width < image.height ? image.width : image.height;
    image = img.copyCrop(image,
        x: (image.width - side) ~/ 2, y: (image.height - side) ~/ 2, width: side, height: side);
  }
  return image;
}

img.Image _resize(img.Image src, int size) {
  if (src.width == size) return src.clone();
  return img.copyResize(
    src,
    width: size,
    height: size,
    interpolation: size < src.width ? img.Interpolation.average : img.Interpolation.cubic,
  );
}

img.Image _flatten(img.Image src, List<int> rgb) {
  final canvas = img.Image(width: src.width, height: src.height, numChannels: 3);
  img.fill(canvas, color: img.ColorRgb8(rgb[0], rgb[1], rgb[2]));
  return img.compositeImage(canvas, src);
}

void _write(Project project, String rel, img.Image image, ChangeReport report) {
  final file = project.file(rel);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(img.encodePng(image));
  report.changed.add(rel);
}

void _applyAndroid(Project project, img.Image src, IconOptions o, ChangeReport report) {
  if (!project.exists(_androidRes)) throw BadRequest('No $_androidRes folder.');

  for (final MapEntry(key: density, value: scale) in _androidDensities.entries) {
    final dir = '$_androidRes/mipmap-$density';
    final legacy = _resize(src, (48 * scale).round());
    _write(project, '$dir/ic_launcher.png', legacy, report);
    if (project.exists('$dir/ic_launcher_round.png')) {
      _write(project, '$dir/ic_launcher_round.png', _circleMask(legacy), report);
    }

    if (!o.androidAdaptive) continue;
    final canvasSize = (108 * scale).round();
    final art = _resize(src, (canvasSize * o.androidForegroundScale).round());
    final fg = img.Image(width: canvasSize, height: canvasSize, numChannels: 4);
    final offset = (canvasSize - art.width) ~/ 2;
    img.compositeImage(fg, art, dstX: offset, dstY: offset);
    _write(project, '$dir/ic_launcher_foreground.png', fg, report);

    final bg = img.Image(width: canvasSize, height: canvasSize, numChannels: 3);
    img.fill(bg, color: img.ColorRgb8(o.background[0], o.background[1], o.background[2]));
    _write(project, '$dir/ic_launcher_background.png', bg, report);

    _write(project, '$dir/ic_launcher_monochrome.png', _monochrome(fg), report);
  }

  if (o.androidAdaptive) {
    const xml = '''
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
  <background android:drawable="@mipmap/ic_launcher_background"/>
  <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
  <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>
</adaptive-icon>
''';
    for (final name in ['ic_launcher', if (project.exists('$_androidRes/mipmap-anydpi-v26/ic_launcher_round.xml')) 'ic_launcher_round']) {
      final rel = '$_androidRes/mipmap-anydpi-v26/$name.xml';
      final f = project.file(rel);
      if (f.existsSync() && f.readAsStringSync() == xml) continue;
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(xml);
      report.changed.add(rel);
    }
  }
}

/// White silhouette from the alpha channel, used for Android 13 themed icons.
img.Image _monochrome(img.Image fg) {
  final out = img.Image(width: fg.width, height: fg.height, numChannels: 4);
  for (final px in fg) {
    out.setPixelRgba(px.x, px.y, 255, 255, 255, px.a);
  }
  return out;
}

img.Image _circleMask(img.Image src) {
  final out = src.clone();
  final r = src.width / 2;
  for (final px in out) {
    final dx = px.x + 0.5 - r, dy = px.y + 0.5 - r;
    if (dx * dx + dy * dy > r * r) px.a = 0;
  }
  return out;
}

void _applyIos(Project project, img.Image src, IconOptions o, ChangeReport report) {
  final contentsRel = '$_iosIconSet/Contents.json';
  if (!project.exists(contentsRel)) throw BadRequest('No $contentsRel found.');
  final json = jsonDecode(project.file(contentsRel).readAsStringSync()) as Map<String, Object?>;
  final images = (json['images'] as List).cast<Map<String, Object?>>();
  final flat = _flatten(src, o.background);
  final written = <String, int>{};
  var contentsChanged = false;

  for (final image in images) {
    final size = double.parse((image['size'] as String).split('x').first);
    final scale = int.parse(((image['scale'] as String?) ?? '1x').replaceAll('x', ''));
    final px = (size * scale).round();
    var filename = image['filename'] as String?;
    if (filename == null) {
      filename = 'AppIcon-${image['size']}@${scale}x-${image['idiom']}.png';
      image['filename'] = filename;
      contentsChanged = true;
    }
    final previous = written[filename];
    if (previous != null) {
      if (previous != px) {
        report.warnings.add('$filename is used for both ${previous}px and ${px}px slots.');
      }
      continue;
    }
    written[filename] = px;
    _write(project, '$_iosIconSet/$filename', _resize(flat, px), report);
  }

  if (contentsChanged) {
    project.file(contentsRel).writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(json)}\n');
    report.changed.add(contentsRel);
  }
  if (_hasTransparency(src)) {
    report.warnings.add('iOS icons cannot be transparent; they were flattened onto the background color.');
  }
}

bool _hasTransparency(img.Image src) {
  for (final px in src) {
    if (px.a < 255) return true;
  }
  return false;
}

// --- Linux -----------------------------------------------------------------
// The Flutter linux runner has no icon support out of the box, so we ship the
// PNG next to the binary (bundle/data/app_icon.png) and set it on the window.

const _marker = 'app_identity_manager:';

const _cmakeSnippet = '''
# $_marker install the window icon next to the binary.
install(FILES "\${CMAKE_CURRENT_SOURCE_DIR}/runner/resources/app_icon.png"
  DESTINATION "\${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)''';

const _ccSnippet = '''
  // $_marker window icon installed by linux/CMakeLists.txt.
  {
    g_autofree gchar* exe = g_file_read_link("/proc/self/exe", nullptr);
    if (exe != nullptr) {
      g_autofree gchar* dir = g_path_get_dirname(exe);
      g_autofree gchar* icon =
          g_build_filename(dir, "data", "app_icon.png", nullptr);
      gtk_window_set_icon_from_file(window, icon, nullptr);
    }
  }''';

String? _linuxRunnerCc(Project project) => project.firstExisting([
      'linux/runner/my_application.cc',
      'linux/my_application.cc',
    ]);

bool _linuxIsWired(Project project) {
  final cc = _linuxRunnerCc(project);
  return project.exists(_linuxCmake) &&
      cc != null &&
      project.file(_linuxCmake).readAsStringSync().contains(_marker) &&
      project.file(cc).readAsStringSync().contains(_marker);
}

const _linuxCmake = 'linux/CMakeLists.txt';

void _applyLinux(Project project, img.Image src, ChangeReport report) {
  if (!project.exists('linux')) throw BadRequest('No linux/ folder.');
  _write(project, _linuxIcon, _resize(src, 512), report);

  final cmake = project.file(_linuxCmake);
  var text = cmake.readAsStringSync();
  if (!text.contains(_marker)) {
    const anchor = 'install(FILES "\${FLUTTER_ICU_DATA_FILE}"';
    final at = text.indexOf(anchor);
    if (at < 0) {
      report.warnings.add('Could not find the ICU install rule in $_linuxCmake; add the icon install rule by hand.');
    } else {
      final end = text.indexOf(')', at) + 1;
      text = text.replaceRange(end, end, '\n\n$_cmakeSnippet');
      cmake.writeAsStringSync(text);
      report.changed.add(_linuxCmake);
    }
  }

  final ccRel = _linuxRunnerCc(project);
  if (ccRel == null) {
    report.warnings.add('my_application.cc not found; window icon not wired.');
    return;
  }
  final cc = project.file(ccRel);
  var code = cc.readAsStringSync();
  if (!code.contains(_marker)) {
    final m = RegExp(r'gtk_window_set_default_size\([^;]*;').firstMatch(code);
    if (m == null) {
      report.warnings.add('gtk_window_set_default_size not found in $ccRel; window icon not wired.');
    } else {
      code = code.replaceRange(m.end, m.end, '\n\n$_ccSnippet');
      cc.writeAsStringSync(code);
      report.changed.add(ccRel);
    }
  }
}
