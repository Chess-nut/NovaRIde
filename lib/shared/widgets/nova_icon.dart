/// The v2 redesign's icon set, drawn from the SVG files exported from
/// Figma ("Kit · Icons") in `assets/icons/`.
///
/// They are 24 px Lucide-style stroke icons whose colour changes per use,
/// so each file is read once, its paths parsed, and the strokes painted in
/// whatever colour the caller asks for. No package is needed: the files
/// only use moveto, lineto, horizontal, vertical, cubic and close
/// commands, which [parseSvgPathData] understands (plus the relative forms
/// and quadratics, for any icon added later).
library;

import 'package:flutter/material.dart';

import 'package:novaride/core/utils/app_logger.dart';

/// Every icon in the Figma kit, by its file name in `assets/icons/`.
enum NovaGlyph {
  arrowLeft('arrow-left'),
  checkCircle('check-circle'),
  bell('bell'),
  activity('activity'),
  droplets('droplets'),
  mapPin('map-pin'),
  calendar('calendar'),
  phone('phone'),
  pencil('pencil'),
  trash('trash'),
  shield('shield'),
  plus('plus'),
  clock('clock'),
  navigation('navigation'),
  satellite('satellite'),
  trendingUp('trending-up'),
  userCircle('user-circle'),
  alertCircle('alert-circle'),
  house('house'),
  chevronRight('chevron-right'),
  x('x'),
  moreVertical('more-vertical'),
  copy('copy'),
  share('share'),
  triangleAlert('triangle-alert'),
  history('history'),
  shieldCheck('shield-check'),
  map('map'),
  externalLink('external-link'),
  loader('loader'),
  circle('circle'),
  userPlus('user-plus'),
  gauge('gauge'),
  check('check'),
  user('user');

  const NovaGlyph(this.file);

  final String file;

  String get asset => 'assets/icons/$file.svg';
}

/// One icon from the kit, [size] square, stroked in [color].
///
/// Decorative unless [semanticLabel] is given: every place the kit uses an
/// icon also has words next to it.
class NovaIcon extends StatefulWidget {
  const NovaIcon(
    this.glyph, {
    super.key,
    this.size = 24,
    this.color,
    this.semanticLabel,
  });

  final NovaGlyph glyph;
  final double size;

  /// Defaults to the ambient [IconTheme]'s colour.
  final Color? color;
  final String? semanticLabel;

  @override
  State<NovaIcon> createState() => _NovaIconState();
}

class _NovaIconState extends State<NovaIcon> {
  NovaGlyphData? _data;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(NovaIcon old) {
    super.didUpdateWidget(old);
    if (old.glyph != widget.glyph) _resolve();
  }

  void _resolve() {
    final glyph = widget.glyph;
    final ready = NovaGlyphCache.peek(glyph);
    if (ready != null) {
      _data = ready;
      return;
    }
    _data = null;
    NovaGlyphCache.load(DefaultAssetBundle.of(context), glyph).then((data) {
      if (mounted && widget.glyph == glyph) setState(() => _data = data);
    });
  }

  @override
  Widget build(BuildContext context) {
    final color =
        widget.color ?? IconTheme.of(context).color ?? Colors.white;
    final icon = SizedBox.square(
      dimension: widget.size,
      child: _data == null
          ? null
          : CustomPaint(painter: _GlyphPainter(_data!, color)),
    );
    final label = widget.semanticLabel;
    return label == null
        ? ExcludeSemantics(child: icon)
        : Semantics(label: label, image: true, child: icon);
  }
}

/// Parsed icons, kept for the life of the app: there are 35 of them and
/// each is a handful of paths.
abstract final class NovaGlyphCache {
  static final _ready = <NovaGlyph, NovaGlyphData>{};
  static final _loading = <NovaGlyph, Future<NovaGlyphData>>{};

  static NovaGlyphData? peek(NovaGlyph glyph) => _ready[glyph];

  static Future<NovaGlyphData> load(AssetBundle bundle, NovaGlyph glyph) {
    return _loading[glyph] ??= bundle
        .loadString(glyph.asset)
        .then((source) {
          final data = NovaGlyphData.parse(source);
          _ready[glyph] = data;
          return data;
        })
        .catchError((Object e, StackTrace s) {
          // A missing asset is a build problem; draw nothing rather than
          // throw from a frame, and try again next time it is asked for.
          AppLogger.w('Icon ${glyph.asset} failed to load', error: e, stackTrace: s);
          _loading.remove(glyph);
          return const NovaGlyphData(viewBox: 24, strokes: []);
        });
  }

  /// Warms the cache, so the first screen draws its icons in its first
  /// frame. Optional: icons load on demand without it.
  static Future<void> preload(AssetBundle bundle) =>
      Future.wait([for (final g in NovaGlyph.values) load(bundle, g)]);
}

/// One stroked path from an icon file.
@immutable
class NovaGlyphStroke {
  const NovaGlyphStroke({
    required this.path,
    required this.width,
    required this.cap,
    required this.join,
  });

  final Path path;
  final double width;
  final StrokeCap cap;
  final StrokeJoin join;
}

/// An icon file's strokes, in its own viewBox units.
@immutable
class NovaGlyphData {
  const NovaGlyphData({required this.viewBox, required this.strokes});

  /// The side of the square viewBox (24 for every kit icon).
  final double viewBox;
  final List<NovaGlyphStroke> strokes;

  static final _viewBox = RegExp(r'viewBox="\s*[-\d.]+\s+[-\d.]+\s+([\d.]+)');
  static final _pathTag = RegExp(r'<path\b[^>]*>');

  static String? _attr(String tag, String name) =>
      RegExp('\\s$name="([^"]*)"').firstMatch(tag)?.group(1);

  /// Reads the `<path>` elements of an SVG file exported from Figma.
  factory NovaGlyphData.parse(String svg) {
    final box = double.tryParse(_viewBox.firstMatch(svg)?.group(1) ?? '') ?? 24;
    final strokes = <NovaGlyphStroke>[];
    for (final match in _pathTag.allMatches(svg)) {
      final tag = match.group(0)!;
      final d = _attr(tag, 'd');
      if (d == null || d.isEmpty) continue;
      strokes.add(
        NovaGlyphStroke(
          path: parseSvgPathData(d),
          width: double.tryParse(_attr(tag, 'stroke-width') ?? '') ?? 2,
          cap: switch (_attr(tag, 'stroke-linecap')) {
            'butt' => StrokeCap.butt,
            'square' => StrokeCap.square,
            _ => StrokeCap.round,
          },
          join: switch (_attr(tag, 'stroke-linejoin')) {
            'miter' => StrokeJoin.miter,
            'bevel' => StrokeJoin.bevel,
            _ => StrokeJoin.round,
          },
        ),
      );
    }
    return NovaGlyphData(viewBox: box, strokes: strokes);
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.data, this.color);

  final NovaGlyphData data;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / data.viewBox;
    canvas.save();
    canvas.scale(scale);
    for (final stroke in data.strokes) {
      canvas.drawPath(
        stroke.path,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = color
          ..strokeWidth = stroke.width
          ..strokeCap = stroke.cap
          ..strokeJoin = stroke.join
          ..isAntiAlias = true,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.data != data || old.color != color;
}

/// SVG path data (the `d` attribute) as a [Path].
///
/// Supports M L H V C S Q T Z in absolute and relative form. Elliptical
/// arcs (A) are drawn as a straight line to their end point; no kit icon
/// uses one.
@visibleForTesting
Path parseSvgPathData(String d) {
  final tokens = RegExp(
    r'[MmLlHhVvCcSsQqTtAaZz]|[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?',
  ).allMatches(d).map((m) => m.group(0)!).toList();

  final path = Path();
  var i = 0;
  var cmd = '';
  var x = 0.0, y = 0.0; // current point
  var sx = 0.0, sy = 0.0; // start of the subpath
  var cx = 0.0, cy = 0.0; // last control point, for S and T
  var lastCurve = '';

  bool isCommand(String t) => RegExp(r'^[A-Za-z]$').hasMatch(t);
  double next() => double.parse(tokens[i++]);

  while (i < tokens.length) {
    if (isCommand(tokens[i])) {
      cmd = tokens[i++];
    } else if (cmd.isEmpty) {
      break; // numbers before any command: malformed
    }
    final rel = cmd == cmd.toLowerCase();
    final ox = rel ? x : 0.0, oy = rel ? y : 0.0;
    switch (cmd.toUpperCase()) {
      case 'M':
        x = ox + next();
        y = oy + next();
        path.moveTo(x, y);
        sx = x;
        sy = y;
        // Further pairs after a moveto are linetos.
        cmd = rel ? 'l' : 'L';
        lastCurve = '';
      case 'L':
        x = ox + next();
        y = oy + next();
        path.lineTo(x, y);
        lastCurve = '';
      case 'H':
        x = ox + next();
        path.lineTo(x, y);
        lastCurve = '';
      case 'V':
        y = oy + next();
        path.lineTo(x, y);
        lastCurve = '';
      case 'C':
        final x1 = ox + next(), y1 = oy + next();
        cx = ox + next();
        cy = oy + next();
        x = ox + next();
        y = oy + next();
        path.cubicTo(x1, y1, cx, cy, x, y);
        lastCurve = 'C';
      case 'S':
        final x1 = lastCurve == 'C' ? 2 * x - cx : x;
        final y1 = lastCurve == 'C' ? 2 * y - cy : y;
        cx = ox + next();
        cy = oy + next();
        x = ox + next();
        y = oy + next();
        path.cubicTo(x1, y1, cx, cy, x, y);
        lastCurve = 'C';
      case 'Q':
        cx = ox + next();
        cy = oy + next();
        x = ox + next();
        y = oy + next();
        path.quadraticBezierTo(cx, cy, x, y);
        lastCurve = 'Q';
      case 'T':
        cx = lastCurve == 'Q' ? 2 * x - cx : x;
        cy = lastCurve == 'Q' ? 2 * y - cy : y;
        x = ox + next();
        y = oy + next();
        path.quadraticBezierTo(cx, cy, x, y);
        lastCurve = 'Q';
      case 'A':
        i += 5; // rx ry rotation large-arc sweep
        x = ox + next();
        y = oy + next();
        path.lineTo(x, y);
        lastCurve = '';
      case 'Z':
        path.close();
        x = sx;
        y = sy;
        lastCurve = '';
        // Z takes no numbers; anything after it needs a new command.
        cmd = '';
      default:
        i++;
    }
  }
  return path;
}
