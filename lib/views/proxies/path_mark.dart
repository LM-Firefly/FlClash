import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

import 'landing_dialog.dart';

extension PathStatusExt on PathStatus {
  Color colorOf(ColorScheme colorScheme) =>
      this == PathStatus.whole ? colorScheme.primary : colorScheme.error;

  String labelOf(String name, AppLocalizations appLocalizations) => [
    appLocalizations.landingViewPath,
    name,
    ?switch (this) {
      PathStatus.whole => null,
      PathStatus.cut => appLocalizations.disconnected,
      PathStatus.unread => appLocalizations.readFailed,
    },
  ].join(', ');
}

/// The plane that opens a path, at the foot of the card of what it runs from.
class PathMark extends StatefulWidget {
  const PathMark(
    this.name, {
    super.key,
    required this.isGroup,
    required this.status,
    this.testUrl,
  });

  static const size = Size(48, 36);

  final String name;
  final bool isGroup;
  final PathStatus status;
  final String? testUrl;

  @override
  State<PathMark> createState() => _PathMarkState();
}

class _PathMarkState extends State<PathMark> {
  var _isHeld = false;

  void _hold(bool isHeld) => setState(() => _isHeld = isHeld);

  @override
  Widget build(BuildContext context) {
    final label = widget.status.labelOf(widget.name, context.appLocalizations);
    return Semantics(
      button: true,
      label: label,
      child: HoverTooltip(
        message: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _hold(true),
          onTapUp: (_) => _hold(false),
          onTapCancel: () => _hold(false),
          onTap: () => showLandingDialog(
            widget.name,
            isGroup: widget.isGroup,
            testUrl: widget.testUrl,
          ),
          child: Container(
            width: PathMark.size.width,
            height: PathMark.size.height,
            padding: const EdgeInsets.only(left: 12),
            alignment: Alignment.centerLeft,
            child: Opacity(
              opacity: _isHeld ? 0.4 : 1,
              child: GlyphIcon(
                AppGlyphs.send,
                size: 18,
                fill: 1,
                color: widget.status.colorOf(context.colorScheme),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
