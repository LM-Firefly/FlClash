import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/prism_ui.dart';

import 'live_status.dart';

const liveStatusCardHeight = 300.0;
const _cardInset = 8.0;
const liveStatusHeroHeight = 156.0;
const liveStatusTallHeroHeight = 200.0;
const liveStatusHeroCorner = AppCorner.alert - _cardInset;
const _actionHeight = 44.0;
const _textTop = 12.0;
const _listTop = 8.0;
const _actionBottom = 4.0;

/// How much larger a picture that grows by up to [growth] is drawn in a hero
/// [heroHeight] tall.
double liveStatusFigureScale(double heroHeight, double growth) {
  const spare = liveStatusTallHeroHeight - liveStatusHeroHeight;
  return 1 +
      growth * ((heroHeight - liveStatusHeroHeight) / spare).clamp(0.0, 1.0);
}

const _bottomHeight =
    liveStatusCardHeight - _cardInset * 2 - liveStatusHeroHeight;
const _quietBottomHeight =
    liveStatusCardHeight - _cardInset * 2 - liveStatusTallHeroHeight;
const _openBottomHeight = _listTop + _actionHeight + _actionBottom;
const liveStatusMaxCardHeight = 460.0;
const liveStatusLabelFade = Duration(milliseconds: 160);
const liveStatusTurn = Duration(milliseconds: 460);
const liveStatusTurnCurve = Cubic(0.2, 0.9, 0.25, 1);
const _askGap = 8.0;

class LiveStatusDeckCard extends ConsumerWidget {
  const LiveStatusDeckCard({
    super.key,
    required this.status,
    required this.asking,
    required this.confirming,
    required this.onAsk,
    required this.onUnask,
    required this.expansion,
    required this.listOpen,
    required this.onToggleList,
    this.listScroll,
  });

  final LiveStatus status;

  /// How far the card has turned into asking to confirm its action.
  final Animation<double> asking;

  /// Whether the card is asking or about to, which its button confirms.
  final bool confirming;

  final VoidCallback onAsk;

  final VoidCallback onUnask;

  final Animation<double> expansion;

  final bool listOpen;

  final VoidCallback onToggleList;

  final ScrollController? listScroll;

  Widget _buildLines(
    BuildContext context,
    ColorScheme colorScheme,
    String title,
    String body, [
    LiveStatusMark? mark,
  ]) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        spacing: 8,
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.headline.of(context),
            ),
          ),
          if (mark != null) _Mark(mark),
        ],
      ),
      const SizedBox(height: 2),
      Text(
        body,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyle.footnote
            .of(context)
            .copyWith(
              color: colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
      ),
    ],
  );

  ButtonStyle _buttonStyle(Color background, Color foreground) =>
      ButtonStyle.from(
        backgroundColor: background,
        foregroundColor: foreground,
        minimumSize: const Size.fromHeight(_actionHeight),
        tapTargetSize: TapTargetSize.shrinkWrap,
        shape: AppShape.full,
      );

  Widget _buildAskButtons(
    ColorScheme colorScheme,
    AppLocalizations appLocalizations,
    Color neutral,
    LiveStatusAsk ask,
  ) => Row(
    spacing: _askGap,
    children: [
      Expanded(
        child: FilledButton(
          onPressed: onUnask,
          style: _buttonStyle(neutral, colorScheme.onSurface),
          child: Text(appLocalizations.cancel),
        ),
      ),
      Expanded(
        child: FilledButton(
          onPressed: () {
            ask.run();
            onUnask();
          },
          style: _buttonStyle(colorScheme.errorFill, colorScheme.onErrorFill),
          child: Text(ask.label),
        ),
      ),
    ],
  );

  /// What stands under the hero of a card with no button, which gives the
  /// hero what its lines leave.
  static double _restingBottomOf(BuildContext context, {required bool tall}) {
    if (!tall) return _bottomHeight;
    const lines = 22.0 + 18.0 * 2;
    final needed =
        _textTop +
        2 +
        _actionBottom +
        MediaQuery.textScalerOf(context).scale(lines);
    return needed.clamp(_quietBottomHeight, _bottomHeight);
  }

  /// What stands under the hero of a card that has grown by [expansion].
  static double bottomOf(
    BuildContext context, {
    required bool tall,
    required double expansion,
  }) {
    final resting = _restingBottomOf(context, tall: tall);
    return resting + (_openBottomHeight - resting) * expansion;
  }

  Widget _buildConfirmFade(double asked, Widget rest, Widget? question) {
    // The question stays mounted, so only asking and answering change what keys
    // can reach, never a fade starting or ending.
    if (question == null) return rest;
    return Stack(
      children: [
        ExcludeFocus(
          excluding: confirming,
          child: IgnorePointer(
            ignoring: confirming,
            child: Opacity(opacity: 1 - asked, child: rest),
          ),
        ),
        Positioned.fill(
          child: ExcludeFocus(
            excluding: !confirming,
            child: IgnorePointer(
              ignoring: !confirming,
              child: Opacity(opacity: asked, child: question),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = context.colorScheme;
    final card = status.cardOf(
      context,
      ref,
      LiveStatusCardScope(
        ask: onAsk,
        neutral: SurfaceLevel.floatingOf(colorScheme).next.colorOf(colorScheme),
        expansion: expansion,
        listOpen: listOpen,
        toggleList: onToggleList,
        listScroll: listScroll,
      ),
    );
    final leaning = LiveStatusArrival.maybeOf(context)?.leaning ?? false;
    // A new build brings a new card, so the picture never offers an old action.
    return LiveStatusLeaningRaster(
      leaning: leaning,
      content: card,
      child: Builder(builder: (context) => _buildCard(context, card, leaning)),
    );
  }

  Widget _buildCard(BuildContext context, LiveStatusCard card, bool leaning) {
    final colorScheme = context.colorScheme;
    final appLocalizations = context.appLocalizations;
    final level = SurfaceLevel.floatingOf(colorScheme);
    final neutral = level.next.colorOf(colorScheme);
    final landing = status.landingOf(context, neutral);
    final (:hero, :title, :body, :action, :ask) = card;
    final heroBox = AnimatedContainer(
      duration: context.motionDuration(liveStatusTurn),
      curve: liveStatusTurnCurve,
      decoration: ShapeDecoration(
        color: landing.ground,
        shape: AppShape.all(liveStatusHeroCorner),
      ),
      child: listScroll == null
          ? hero
          : ClipRSuperellipse(
              borderRadius: AppRadius.all(liveStatusHeroCorner),
              child: hero,
            ),
    );
    final restText = _buildLines(
      context,
      colorScheme,
      title,
      body,
      status.markOf(context, neutral),
    );
    final askText = ask == null
        ? null
        : _buildLines(context, colorScheme, ask.title, ask.body);
    final label = Text(action?.label ?? '', key: ValueKey(action?.label));
    final button = action == null
        ? null
        : FilledButton(
            onPressed: action.onPressed,
            style: _buttonStyle(action.background, action.foreground),
            child: leaning
                ? label
                : AnimatedSwitcher(duration: liveStatusLabelFade, child: label),
          );
    final askButtons = ask == null
        ? null
        : _buildAskButtons(colorScheme, appLocalizations, neutral, ask);

    return SurfaceScope(
      level: level,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: _restingBottomOf(context, tall: landing.tall)),
        duration: context.motionDuration(liveStatusTurn),
        curve: liveStatusTurnCurve,
        builder: (context, bottomHeight, _) => AnimatedBuilder(
          animation: Listenable.merge([asking, expansion]),
          builder: (context, _) {
            final a = asking.value;
            final t = expansion.value;
            double toward(double from, double to) => from + (to - from) * t;
            return _ExpandingBox(
              progress: t,
              child: Padding(
                padding: const EdgeInsets.all(_cardInset),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: heroBox),
                    SizedBox(
                      height: toward(bottomHeight, _openBottomHeight),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          8,
                          toward(_textTop, _listTop),
                          8,
                          _actionBottom,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: ClipRect(
                                child: Opacity(
                                  opacity: 1 - t,
                                  child: OverflowBox(
                                    alignment: AlignmentDirectional.topStart,
                                    maxHeight: double.infinity,
                                    child: _buildConfirmFade(
                                      a,
                                      restText,
                                      askText,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (button != null)
                              _buildConfirmFade(a, button, askButtons),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Mark extends StatelessWidget {
  const _Mark(this.mark);

  static const _dot = 8.0;

  final LiveStatusMark mark;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 6,
    children: [
      SizedBox.square(
        dimension: _dot,
        child: DecoratedBox(
          decoration: ShapeDecoration(color: mark.dot, shape: AppShape.circle),
        ),
      ),
      Text(
        mark.text,
        maxLines: 1,
        style: AppTextStyle.footnote
            .of(context, emphasized: true)
            .copyWith(color: mark.ink),
      ),
    ],
  );
}

/// A card [progress] of the way from its resting height to the height its
/// content asks for, which only an opened card measures.
class _ExpandingBox extends SingleChildRenderObjectWidget {
  const _ExpandingBox({required this.progress, super.child});

  final double progress;

  @override
  _RenderExpandingBox createRenderObject(BuildContext context) =>
      _RenderExpandingBox(progress);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderExpandingBox renderObject,
  ) {
    renderObject.progress = progress;
  }
}

class _RenderExpandingBox extends RenderProxyBox {
  _RenderExpandingBox(this._progress);

  double _progress;
  set progress(double value) {
    if (value == _progress) return;
    _progress = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final child = this.child!;
    final width = constraints.maxWidth;
    var height = liveStatusCardHeight;
    if (_progress > 0) {
      final ceiling = math.max(liveStatusCardHeight, constraints.maxHeight);
      final full = child
          .getMaxIntrinsicHeight(width)
          .clamp(liveStatusCardHeight, ceiling);
      height = liveStatusCardHeight + (full - liveStatusCardHeight) * _progress;
    }
    child.layout(
      BoxConstraints.tight(constraints.constrain(Size(width, height))),
      parentUsesSize: true,
    );
    size = child.size;
  }
}

class LiveStatusBadgeHero extends StatelessWidget {
  const LiveStatusBadgeHero({
    super.key,
    required this.color,
    required this.glyph,
    required this.glyphColor,
    required this.chips,
    this.fill,
  });

  final Color color;
  final Glyph glyph;
  final Color glyphColor;
  final double? fill;
  final List<Widget> chips;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 14,
          children: [
            SizedBox.square(
              dimension: 60,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: color,
                  shape: AppShape.circle,
                ),
                child: Center(
                  child: GlyphIcon(
                    glyph,
                    size: 28,
                    fill: fill,
                    color: glyphColor,
                  ),
                ),
              ),
            ),
            Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: chips),
          ],
        ),
      ),
    );
  }
}

class LiveStatusHeroChip extends StatelessWidget {
  const LiveStatusHeroChip(
    this.text, {
    super.key,
    required this.color,
    this.emphasized = false,
  });

  final String text;
  final Color color;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: SurfaceLevel.floatingOf(colorScheme).colorOf(colorScheme),
        shape: AppShape.full,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.footnote
              .of(context, emphasized: emphasized)
              .copyWith(
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
        ),
      ),
    );
  }
}

/// Tells a card's picture that its main part is still on its way from the
/// button, and drawn there.
class LiveStatusArrival extends InheritedWidget {
  const LiveStatusArrival({
    super.key,
    required this.awaited,
    required this.leaning,
    required super.child,
  });

  final bool awaited;
  final bool leaning;

  static LiveStatusArrival? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LiveStatusArrival>();

  @override
  bool updateShouldNotify(LiveStatusArrival oldWidget) =>
      awaited != oldWidget.awaited || leaning != oldWidget.leaning;
}

/// Draws a card that leans from a snapshot, so its text is neither
/// rasterized at a new scale on every frame of a flip nor drawn under a
/// perspective transform, where Impeller has logged glyphs missing from its
/// atlas. A new [content] retakes it, and a new [opacity] needs no layer.
class LiveStatusLeaningRaster extends StatefulWidget {
  const LiveStatusLeaningRaster({
    super.key,
    required this.leaning,
    required this.content,
    this.opacity = 1,
    required this.child,
  });

  final bool leaning;
  final Object content;
  final double opacity;
  final Widget child;

  @override
  State<LiveStatusLeaningRaster> createState() =>
      _LiveStatusLeaningRasterState();
}

class _LiveStatusLeaningRasterState extends State<LiveStatusLeaningRaster> {
  late final _controller = SnapshotController(
    allowSnapshotting: widget.leaning,
  );

  @override
  void didUpdateWidget(LiveStatusLeaningRaster oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.content != widget.content) {
      _controller.allowSnapshotting = false;
    }
    _controller.allowSnapshotting = widget.leaning;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return SnapshotWidget(
      controller: _controller,
      mode: SnapshotMode.permissive,
      painter: _LeaningPainter(widget.opacity),
      // The snapshot holds the first frame of a change, so that is its last.
      child: MediaQuery(
        data: media.copyWith(
          disableAnimations: widget.leaning || media.disableAnimations,
        ),
        child: widget.child,
      ),
    );
  }
}

class _LeaningPainter extends SnapshotPainter {
  _LeaningPainter(this.opacity);

  final double opacity;

  @override
  void paint(
    PaintingContext context,
    Offset offset,
    Size size,
    PaintingContextCallback painter,
  ) {
    if (opacity == 1) return painter(context, offset);
    if (opacity == 0) return;
    context.pushOpacity(offset, (opacity * 255).round(), painter);
  }

  @override
  void paintSnapshot(
    PaintingContext context,
    Offset offset,
    Size size,
    ui.Image image,
    Size sourceSize,
    double pixelRatio,
  ) {
    if (opacity == 0) return;
    context.canvas.drawImageRect(
      image,
      Offset.zero & sourceSize,
      offset & size,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, opacity),
    );
  }

  @override
  bool shouldRepaint(_LeaningPainter oldPainter) =>
      oldPainter.opacity != opacity;
}
