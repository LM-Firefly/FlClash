import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/animation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

const flagRevealDuration = Duration(milliseconds: 480);

const _spin = math.pi / 3;
const _depth = 0.26;
const _overreach = 1.01;
const _soft = Cubic(0.25, 0.18, 0.3, 1);
const _smooth = Cubic(0.4, 0, 0.2, 1);

/// How far petals opening over [from] to [to] reach at [t], and how deep they
/// are cut.
(double, double) _petals(double t, double from, double to) => (
  _overreach * Interval(from, to, curve: _soft).transform(t),
  _depth * (1 - Interval(from + 0.3, to + 0.06, curve: _smooth).transform(t)),
);

class FlagFace {
  FlagFace({
    required this.code,
    required this.pixels,
    ui.Image? image,
    ui.FragmentShader? shader,
  }) : _image = image,
       _shader = shader;

  static const _supersampling = 2;

  final String code;
  final int pixels;
  final ui.Image? _image;
  final ui.FragmentShader? _shader;

  /// False for a country that has no flag.
  bool get drawable => _image != null;

  /// Whether it can open over another flag, which takes the shader.
  bool get opens => drawable && _shader != null;

  static Future<FlagFace> load({
    required AssetBundle bundle,
    required String code,
    required int pixels,
  }) async {
    final (image, program) = await (
      _orNull(() => _texture(bundle, code, pixels * _supersampling)),
      _orNull(() => ui.FragmentProgram.fromAsset('shaders/flag_petals.frag')),
    ).wait;
    return FlagFace(
      code: code,
      pixels: pixels,
      image: image,
      shader: program?.fragmentShader(),
    );
  }

  static Future<T?> _orNull<T>(Future<T> Function() load) async {
    try {
      return await load();
    } catch (_) {
      return null;
    }
  }

  static Future<ui.Image> _texture(
    AssetBundle bundle,
    String code,
    int pixels,
  ) async {
    final svg = await bundle.loadString(
      'packages/circle_flags/assets/svg/$code.svg',
      cache: false,
    );
    // Unmasked: the shader cuts the rim, where the mask is half clear.
    final info = await vg.loadPicture(
      SvgStringLoader(
        svg
            .replaceFirst(RegExp('<mask .*?</mask>'), '')
            .replaceFirst(' mask="url(#a)"', ''),
      ),
      null,
    );
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..scale(pixels / info.size.width, pixels / info.size.height)
      ..drawPicture(info.picture);
    final picture = recorder.endRecording();
    final ui.Image rendered;
    try {
      rendered = await picture.toImage(pixels, pixels);
    } finally {
      picture.dispose();
      info.picture.dispose();
    }
    // Uploaded from pixels: Impeller's OpenGL ES backend hands a shader a
    // rendered image upside down.
    final ByteData? bytes;
    try {
      bytes = await rendered.toByteData();
    } finally {
      rendered.dispose();
    }
    return _upload(bytes!.buffer.asUint8List(), pixels);
  }

  static Future<ui.Image> _upload(Uint8List rgba, int side) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
    try {
      final descriptor = ui.ImageDescriptor.raw(
        buffer,
        width: side,
        height: side,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      try {
        final codec = await descriptor.instantiateCodec();
        try {
          return (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  void dispose() {
    _image?.dispose();
    _shader?.dispose();
  }
}

class FlagPetalsPainter extends CustomPainter {
  FlagPetalsPainter({
    required this.from,
    required this.to,
    required this.progress,
    required this.color,
    required this.shadows,
    required this.devicePixelRatio,
  }) : super(repaint: progress);

  final FlagFace from;
  final FlagFace to;
  final Animation<double> progress;
  final Color color;
  final List<BoxShadow> shadows;
  final double devicePixelRatio;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final center = size.center(Offset.zero);
    for (final shadow in shadows) {
      canvas.drawCircle(center + shadow.offset, side / 2, shadow.toPaint());
    }

    final shader = from._shader;
    if (shader == null) {
      final image = from._image!;
      final fit = side / image.width;
      final flag = ui.ImageShader(
        image,
        TileMode.clamp,
        TileMode.clamp,
        Matrix4.diagonal3Values(fit, fit, 1).storage,
        filterQuality: FilterQuality.medium,
      );
      canvas.drawCircle(center, side / 2, Paint()..shader = flag);
      flag.dispose();
      return;
    }
    final t = progress.value;
    final (coverRadius, coverDepth) = _petals(t, 0, 0.82);
    final (revealRadius, revealDepth) = _petals(t, 0.12, 0.94);
    shader
      ..setFloat(0, side)
      ..setFloat(1, side * devicePixelRatio)
      ..setFloat(2, (_soft.transform(t) - 1) * _spin)
      ..setFloat(3, coverRadius)
      ..setFloat(4, coverDepth)
      ..setFloat(5, revealRadius)
      ..setFloat(6, revealDepth)
      ..setFloat(7, color.r)
      ..setFloat(8, color.g)
      ..setFloat(9, color.b)
      ..setImageSampler(0, from._image!, filterQuality: FilterQuality.medium)
      ..setImageSampler(1, to._image!, filterQuality: FilterQuality.medium);
    canvas.drawRect((Offset.zero & size).inflate(1), Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(FlagPetalsPainter oldDelegate) =>
      from != oldDelegate.from ||
      to != oldDelegate.to ||
      color != oldDelegate.color ||
      shadows != oldDelegate.shadows ||
      devicePixelRatio != oldDelegate.devicePixelRatio;
}
