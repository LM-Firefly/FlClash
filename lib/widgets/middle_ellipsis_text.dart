import 'package:flutter/widgets.dart';
import 'package:prism_ui/typography.dart';

/// Text that leaves out its middle past [maxLines], as both ends of a URL
/// tell it apart. A screen reader is told all of it.
class MiddleEllipsisText extends StatelessWidget {
  const MiddleEllipsisText(
    this.text, {
    super.key,
    required this.style,
    this.maxLines = 1,
  });

  final String text;
  final TextStyle style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final drawnStyle = drawnTextStyle(
      DefaultTextStyle.of(context).style.merge(style),
      boldText: MediaQuery.boldTextOf(context),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
          maxLines: maxLines,
        );
        try {
          return Text(
            _shownIn(painter, drawnStyle, constraints.maxWidth),
            style: style,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            semanticsLabel: text,
          );
        } finally {
          painter.dispose();
        }
      },
    );
  }

  String _shownIn(TextPainter painter, TextStyle? style, double width) {
    bool fits(String value) {
      painter
        ..text = TextSpan(text: value, style: style)
        ..layout(maxWidth: width);
      return !painter.didExceedMaxLines;
    }

    if (fits(text)) {
      return text;
    }
    final characters = text.characters.toList();
    String cut(int kept) {
      final tail = kept ~/ 2;
      return [
        ...characters.take(kept - tail),
        '…',
        ...characters.skip(characters.length - tail),
      ].join();
    }

    var low = 0;
    var high = characters.length - 1;
    while (low < high) {
      final middle = (low + high + 1) ~/ 2;
      if (fits(cut(middle))) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return cut(low);
  }
}
