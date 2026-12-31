import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/glyph_finders.dart';
import '../helpers/remote_icons.dart';
import '../helpers/test_app.dart';

Future<void> _pump(WidgetTester tester, Widget icon) {
  return tester.pumpWidget(
    TestApp(
      child: Center(
        child: IconTheme(data: const IconThemeData(size: 32), child: icon),
      ),
    ),
  );
}

void main() {
  testWidgets('a group without an icon shows the first letter of its name, '
      'past a leading emoji', (tester) async {
    for (final (name, mark) in [
      ('🚀 节点选择', '节'),
      ('proxy', 'P'),
      ('♻️ 9 Auto', '9'),
      ('🇭🇰', '🇭🇰'),
    ]) {
      await _pump(
        tester,
        CommonTargetIcon(src: '', fallback: GroupMonogram(name)),
      );

      expect(find.text(mark), findsOne, reason: name);
    }
  });

  testWidgets('a missing image shows a placeholder, as does an empty name', (
    tester,
  ) async {
    await _pump(tester, const CommonTargetIcon(src: ''));

    expect(find.byGlyph(AppGlyphs.photos), findsOne);

    await _pump(tester, const GroupMonogram(''));

    expect(find.byGlyph(AppGlyphs.photos), findsOne);
  });

  testWidgets('the placeholder glyph is opaque, so a grid of icons that '
      'cannot load paints no offscreen layer per tile', (tester) async {
    await _pump(tester, const CommonTargetIcon(src: ''));

    final glyph = tester.widget<GlyphIcon>(find.byGlyph(AppGlyphs.photos));
    expect(glyph.color!.a, 1);
  });

  group('an icon that cannot be read', () {
    withoutRemoteIcons();

    testWidgets('is decoded once, until others take its place', (tester) async {
      var decodes = 0;
      final print = debugPrint;
      debugPrint = (message, {wrapWidth}) {
        if (message!.contains('invalid base64 data')) decodes++;
      };
      final body = '!' * (3 << 20);
      Future<int> decodesOf(int icon) async {
        final before = decodes;
        await _pump(
          tester,
          CommonTargetIcon(src: 'data:image/png;base64,$body$icon'),
        );
        await _pump(tester, const SizedBox());
        return decodes - before;
      }

      try {
        expect(await decodesOf(0), 1);
        expect(await decodesOf(0), 0);
        for (var icon = 1; icon <= 6; icon++) {
          await decodesOf(icon);
        }
        expect(await decodesOf(0), 1);
      } finally {
        debugPrint = print;
      }
    });
  });

  group('a well', () {
    const extent = 40;
    const image = Color(0xFF2196F3);

    // Twice as wide as tall: its middle square is [image] over a clear half,
    // and its sides are another color.
    Future<String> wideIcon() async {
      final png = await _png(64, 32, (canvas) {
        canvas.drawColor(const Color(0xFFFF0000), BlendMode.src);
        canvas.drawRect(
          const Rect.fromLTWH(16, 0, 32, 32),
          Paint()..blendMode = BlendMode.clear,
        );
        canvas.drawRect(
          const Rect.fromLTWH(16, 0, 32, 16),
          Paint()..color = image,
        );
      });
      return 'data:image/png;base64,${base64Encode(png)}';
    }

    Future<Color Function(int x, int y)> paint(
      WidgetTester tester, {
      required String src,
      required bool covers,
    }) async {
      final key = GlobalKey();
      await _pump(
        tester,
        RepaintBoundary(
          key: key,
          child: MarkWell(
            src: src,
            name: 'module',
            size: extent.toDouble(),
            covers: covers,
          ),
        ),
      );
      final pixels = (await tester.runAsync(() async {
        for (final element in find.byType(Image).evaluate()) {
          await precacheImage((element.widget as Image).image, element);
        }
        await tester.pump();
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final painted = await boundary.toImage();
        final data = await painted.toByteData();
        painted.dispose();
        return data!;
      }))!;
      return (x, y) {
        final rgba = pixels.getUint32((y * extent + x) * 4);
        return Color(rgba >> 8 | (rgba & 0xFF) << 24);
      };
    }

    testWidgets('that its image covers shows it to the edges, cropped and '
        'round, with its own fill behind', (tester) async {
      final src = (await tester.runAsync(wideIcon))!;
      final bare = await paint(tester, src: '', covers: true);
      final fill = bare(20, 1);
      expect(fill.a, 1);
      expect(fill, isNot(image));

      final covered = await paint(tester, src: src, covers: true);
      expect(covered(20, 1), image);
      expect(covered(4, 14), image);
      expect(covered(35, 14), image);
      expect(covered(20, 38), fill);
      expect(covered(0, 0).a, 0);
    });

    testWidgets('keeps its image inside the padding unless told otherwise', (
      tester,
    ) async {
      final src = (await tester.runAsync(wideIcon))!;
      final fill = (await paint(tester, src: '', covers: false))(20, 1);
      final inset = await paint(tester, src: src, covers: false);
      expect(inset(20, 1), fill);
      expect(inset(1, 20), fill);
      expect(inset(20, 18), image);
    });

    testWidgets('without an image shows the same letter either way', (
      tester,
    ) async {
      final sizes = <Size>[];
      for (final covers in [false, true]) {
        await paint(tester, src: '', covers: covers);
        sizes.add(tester.getSize(find.text('M')));
      }
      expect(sizes.first, sizes.last);
    });
  });

  group('a remote icon', () {
    late List<String> reads;

    setUp(() {
      reads = [];
      readRemoteIcon = (src) {
        reads.add(src);
        return Stream.value(_onePixelPng);
      };
    });

    tearDown(() => readRemoteIcon = null);

    testWidgets('loads at once on a page that sits still', (tester) async {
      const src = 'https://example.com/still.png';
      await _pump(tester, const CommonTargetIcon(src: src));
      await tester.pump();

      expect(reads, [src]);
      expect(find.byType(Image), findsOne);
    });

    testWidgets('loads while the route bringing it in arrives', (tester) async {
      const src = 'https://example.com/pushed.png';
      await tester.pumpWidget(
        TestApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                HostPageRoute<void>(
                  builder: (_) => const Center(
                    child: IconTheme(
                      data: IconThemeData(size: 32),
                      child: CommonTargetIcon(src: src),
                    ),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(reads, [src]);
      expect(find.byGlyph(AppGlyphs.photos), findsNothing);
      expect(find.byType(Image), findsOne);
      await tester.pumpAndSettle();
    });

    testWidgets('a page pushed again shows a whole set it loaded before '
        'from its first frame', (tester) async {
      readRemoteIcon = (src) {
        reads.add(src);
        return Stream.value(Uint8List.fromList(_onePixelPng));
      };
      final icons = Wrap(
        children: [
          for (var i = 0; i < 340; i++)
            CommonTargetIcon(src: 'https://example.com/set/$i.png'),
        ],
      );
      await _pump(tester, icons);
      await tester.pump();
      await tester.pumpWidget(
        TestApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                HostPageRoute<void>(
                  builder: (_) => IconTheme(
                    data: const IconThemeData(size: 32),
                    child: icons,
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(Image), findsNWidgets(340));
    });

    testWidgets('an oversized icon decodes at icon size, into the one cache '
        'entry its precache filled', (tester) async {
      final png = (await tester.runAsync(() => _squarePng(512)))!;
      readRemoteIcon = (_) => Stream.value(png);
      const src = 'https://example.com/large.png';
      imageCache.clear();
      await tester.runAsync(() async {
        await precacheTargetIcons([src]);
        await precacheTargetIcons(['https://example.com/another.png']);
      });

      expect(imageCache.currentSize, 1);

      await _pump(tester, const CommonTargetIcon(src: src));
      await tester.pump();

      final image = tester.widget<RawImage>(find.byType(RawImage)).image!;
      expect(image.width, (48 * tester.view.devicePixelRatio).ceil());
      expect(imageCache.currentSize, 1);

      final witness = image.clone();
      addTearDown(witness.dispose);
      imageCache.clear();
      await tester.pumpWidget(const SizedBox.shrink());
      expect(witness.debugGetOpenHandleStackTraces(), hasLength(1));
    });

    for (final (kind, src, bytes) in [
      ('a raster icon', 'https://example.com/small.png', _onePixelPng),
      ('an svg icon', 'https://example.com/star.svg', _svg),
      ('an unreadable icon', 'https://example.com/broken.png', _broken),
    ]) {
      testWidgets('$kind keeps the icon size from loading to loaded', (
        tester,
      ) async {
        final load = StreamController<Uint8List>();
        readRemoteIcon = (_) => load.stream;
        await _pump(
          tester,
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CommonTargetIcon(src: src, fallback: const GroupMonogram('p')),
              const Text('name'),
            ],
          ),
        );
        final name = tester.getTopLeft(find.text('name'));
        void expectSteady(String phase) {
          expect(
            tester.getSize(find.byType(CommonTargetIcon)),
            const Size.square(32),
            reason: phase,
          );
          expect(tester.getTopLeft(find.text('name')), name, reason: phase);
        }

        expectSteady('loading');
        load.add(Uint8List.fromList(bytes));
        await tester.pump();
        expectSteady('read, not decoded');
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
        expectSteady('decoded');
        await load.close();
        await tester.pump();
        expectSteady('loaded');
      });
    }

    testWidgets('shows the fallback once a load ends without an image', (
      tester,
    ) async {
      readRemoteIcon = (_) => const Stream.empty();
      await _pump(
        tester,
        const CommonTargetIcon(
          src: 'https://example.com/missing.png',
          fallback: GroupMonogram('proxy'),
        ),
      );

      expect(find.text('P'), findsNothing);

      await tester.pump();

      expect(find.text('P'), findsOne);
    });
  });
}

Future<Uint8List> _squarePng(int size) => _png(
  size,
  size,
  (canvas) => canvas.drawColor(const Color(0xFF2196F3), BlendMode.src),
);

Future<Uint8List> _png(
  int width,
  int height,
  void Function(Canvas canvas) paint,
) async {
  final recorder = ui.PictureRecorder();
  paint(Canvas(recorder));
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

final _svg = utf8.encode(
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">'
  '<rect width="24" height="24"/></svg>',
);

final _broken = Uint8List.fromList([1, 2, 3]);

final _onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);
