import 'dart:io';

import 'package:fl_clash/widgets/middle_ellipsis_text.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _roboto = 'MiddleEllipsisRoboto';
const _url = 'https://rules.example.com/lists/streaming/video/all.yaml';

void main() {
  setUpAll(() {
    final fonts =
        '${Platform.environment['FLUTTER_ROOT']}'
        '/bin/cache/artifacts/material_fonts';
    final loader = FontLoader(_roboto);
    // The black stands in for the bold, which is hardly wider.
    for (final weight in ['Regular', 'Black']) {
      final bytes = File('$fonts/Roboto-$weight.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    return loader.load();
  });

  testWidgets('a shortened text keeps its end, in bold too', (tester) async {
    for (final bold in [false, true]) {
      for (var width = 120.0; width <= 320; width += 20) {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(boldText: bold),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Center(
                child: SizedBox(
                  width: width,
                  child: const MiddleEllipsisText(
                    _url,
                    style: TextStyle(fontFamily: _roboto, fontSize: 14),
                  ),
                ),
              ),
            ),
          ),
        );
        final line = tester.renderObject<RenderParagraph>(
          find.byType(RichText),
        );
        expect(line.text.toPlainText(), contains('…'));
        expect(line.didExceedMaxLines, isFalse, reason: '$width, bold: $bold');
      }
    }
  });
}
