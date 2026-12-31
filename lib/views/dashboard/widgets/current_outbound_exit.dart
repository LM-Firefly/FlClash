import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/features/ip_quality/labels.dart';
import 'package:fl_clash/host/ip_quality.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'card.dart';
import 'exit_flag_petals.dart';

const _ipChipGap = 4.0;

double outboundExitHeight(
  BuildContext context, {
  required AppTextStyle ip,
  required bool large,
}) =>
    ip.leading * DashboardDensityScope.scaleOf(context) +
    _ipChipGap +
    _chipHeight(large);

sealed class ExitFlag {
  const ExitFlag();
}

class AwaitedFlag extends ExitFlag {
  const AwaitedFlag();
}

class CountryFlag extends ExitFlag {
  CountryFlag(String code) : code = code.toLowerCase();

  final String code;
}

class UnknownFlag extends ExitFlag {
  const UnknownFlag();
}

class OutboundExitRow extends StatelessWidget {
  const OutboundExitRow({
    super.key,
    required this.info,
    required this.flag,
    required this.failed,
    required this.loading,
    required this.checking,
    required this.onRefresh,
    required this.quality,
    required this.active,
    required this.badgeSize,
    required this.ipStyle,
    required this.large,
  });

  final IpInfo? info;
  final ExitFlag flag;
  final bool failed;
  final bool loading;
  final bool checking;
  final VoidCallback onRefresh;
  final IpQuality? quality;
  final bool active;
  final double badgeSize;
  final AppTextStyle ipStyle;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final style = DashboardText.figure(
      context,
      ipStyle,
      color: active ? colorScheme.onSurface : colorScheme.onSurfaceVariant,
    ).copyWith(letterSpacing: 0);
    final appLocalizations = context.appLocalizations;
    final ip = failed
        ? ExcludeSemantics(
            child: Text(
              appLocalizations.serviceFailed,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.copyWith(color: colorScheme.error),
            ),
          )
        : _ExitAddress(ip: info?.ip, style: style);
    return Row(
      spacing: 12,
      children: [
        _CountryBadge(
          flag: flag,
          size: badgeSize,
          active: active,
          checking: checking,
          onRefresh: onRefresh,
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height:
                    ipStyle.leading * DashboardDensityScope.scaleOf(context),
                child: Semantics(
                  label: failed ? appLocalizations.serviceFailed : null,
                  excludeSemantics: failed,
                  child: FadeThroughBox(
                    alignment: AlignmentDirectional.centerStart,
                    child: ip,
                  ),
                ),
              ),
              const SizedBox(height: _ipChipGap),
              SizedBox(
                height: _chipHeight(large),
                child: Semantics(
                  label: _detailsLabel(context),
                  excludeSemantics: true,
                  child: FadeBox(
                    alignment: AlignmentDirectional.centerStart,
                    child: failed
                        ? Text(
                            appLocalizations.tapIconToRetry,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DashboardText.label(context),
                          )
                        : _IpChips(
                            key: ValueKey((
                              quality?.type,
                              quality?.level,
                              loading,
                            )),
                            quality: quality,
                            loading: loading,
                            large: large,
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String? _detailsLabel(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    if (failed) {
      return appLocalizations.tapIconToRetry;
    }
    return switch (quality) {
      final quality? => [
        quality.type.label(context),
        if (quality.level case final level?)
          '${appLocalizations.ipQuality} ${level.label(context)}',
      ].join('\n'),
      null when loading => null,
      null => appLocalizations.ipTypeUnknown,
    };
  }
}

String _shownIp(WidgetRef ref, String ip) =>
    ref.watch(appSettingProvider.select((state) => state.hideIp))
    ? IpQualityText.mask
    : ip;

/// One region for every address and the wait between them, so that a remote's
/// focus stays on it as they change and a screen reader hears only the current
/// one.
class _ExitAddress extends ConsumerWidget {
  const _ExitAddress({required this.ip, required this.style});

  final String? ip;
  final TextStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final ip = this.ip;
    return ExcludeSemantics(
      excluding: ip == null,
      child: Tooltip(
        message: appLocalizations.details(appLocalizations.outboundIp),
        child: FocusRing(
          shape: AppShape.xs,
          standsOff: true,
          child: PressRegion(
            onTap: () {
              if (ip != null) {
                showIpQualitySheet(context, ip: ip);
              }
            },
            shape: AppShape.xs,
            overlay: PressRegion.focusOverlay,
            child: Semantics(
              label: ip == null ? null : _shownIp(ref, ip),
              excludeSemantics: true,
              // FadeThroughBox fills the row, and the ring must hug the text.
              child: PageTransitionSwitcher(
                duration: context.motionDuration(commonDuration),
                transitionBuilder: (child, animation, secondaryAnimation) =>
                    FadeThroughTransition(
                      animation: animation,
                      secondaryAnimation: secondaryAnimation,
                      child: child,
                    ),
                layoutBuilder: (entries) => Stack(
                  alignment: AlignmentDirectional.centerStart,
                  children: entries,
                ),
                child: ip == null
                    ? SkeletonText(width: 140, style: style)
                    : _IpText(key: ValueKey(ip), ip: ip, style: style),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IpText extends ConsumerWidget {
  const _IpText({super.key, required this.ip, required this.style});

  final String ip;
  final TextStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      DashboardFitText(_shownIp(ref, ip), style: style);
}

double _chipHeight(bool large) => large ? 28 : 24;

class _IpChips extends StatelessWidget {
  const _IpChips({
    super.key,
    required this.quality,
    required this.loading,
    required this.large,
  });

  final IpQuality? quality;
  final bool loading;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Row(
        spacing: 6,
        children: switch (quality) {
          final quality? => [
            DashboardChip(
              label: quality.type.shortLabel(context),
              large: large,
            ),
            if (quality.level case final level?)
              _QualityChip(level: level, large: large),
          ],
          null when loading => [
            for (var i = 0; i < 2; i++)
              SkeletonPill(width: 48, height: _chipHeight(large)),
          ],
          null => [
            DashboardChip(
              label: context.appLocalizations.ipTypeUnknown,
              large: large,
            ),
          ],
        },
      ),
    );
  }
}

class _QualityChip extends StatelessWidget {
  const _QualityChip({required this.level, required this.large});

  final IpQualityLevel level;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return DashboardChip(
      label: level.shortLabel(context),
      tone: switch (level) {
        IpQualityLevel.good => DashboardChipTone.ok,
        IpQualityLevel.normal => DashboardChipTone.warn,
        IpQualityLevel.risky => DashboardChipTone.error,
      },
      large: large,
    );
  }
}

class _CountryBadge extends StatefulWidget {
  const _CountryBadge({
    required this.flag,
    required this.size,
    required this.active,
    required this.checking,
    required this.onRefresh,
  });

  final ExitFlag flag;
  final double size;
  final bool active;
  final bool checking;
  final VoidCallback onRefresh;

  @override
  State<_CountryBadge> createState() => _CountryBadgeState();
}

class _CountryBadgeState extends State<_CountryBadge>
    with SingleTickerProviderStateMixin {
  var _hovered = false;
  var _focused = false;
  late final AnimationController _swap =
      AnimationController(vsync: this, duration: flagRevealDuration)
        ..addStatusListener((status) {
          if (status.isCompleted) {
            setState(_land);
          }
        });
  FlagFace? _shown;
  FlagFace? _next;
  ({String code, int pixels})? _loading;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.disableAnimations && _next != null) {
      _land();
    } else {
      _follow();
    }
  }

  @override
  void didUpdateWidget(_CountryBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  void _follow() {
    final code = switch (widget.flag) {
      CountryFlag(:final code) => code,
      AwaitedFlag() => _shown?.code,
      UnknownFlag() => null,
    };
    if (code == null) {
      _swap.reset();
      _release();
      return;
    }
    // Petals under way open fully first, or their half covered flag would jump.
    if (_next != null) {
      return;
    }
    final wanted = (
      code: code,
      pixels: (widget.size * MediaQuery.devicePixelRatioOf(context)).ceil(),
    );
    if (code == _shown?.code && wanted.pixels == _shown?.pixels) {
      _loading = null;
    } else if (wanted != _loading) {
      _loading = wanted;
      unawaited(_load(wanted));
    }
  }

  Future<void> _load(({String code, int pixels}) wanted) async {
    final face = await FlagFace.load(
      bundle: DefaultAssetBundle.of(context),
      code: wanted.code,
      pixels: wanted.pixels,
    );
    if (!mounted || wanted != _loading) {
      face.dispose();
      return;
    }
    _loading = null;
    setState(() => _next = face);
    final shown = _shown;
    if (shown == null ||
        shown.code == face.code ||
        !shown.opens ||
        !face.opens ||
        context.disableAnimations) {
      _land();
      return;
    }
    // One still frame first, which uploads the flag.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (identical(_next, face)) {
        _swap.forward(from: 0);
      }
    });
  }

  void _land() {
    _shown?.dispose();
    _shown = _next;
    _next = null;
    _swap.reset();
    _follow();
  }

  void _release() {
    _shown?.dispose();
    _next?.dispose();
    _shown = null;
    _next = null;
    _loading = null;
  }

  @override
  void dispose() {
    _release();
    _swap.dispose();
    super.dispose();
  }

  Widget _buildFlag(Widget unknown) {
    final size = widget.size;
    final shown = _shown;
    if (shown == null) {
      return SkeletonPill(width: size, height: size);
    }
    if (!shown.drawable) {
      return unknown;
    }
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: FlagPetalsPainter(
          from: shown,
          to: _next ?? shown,
          progress: _swap,
          color: context.colorScheme.primary,
          shadows: DashboardShadows.mark(context),
          devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final foreground = widget.active
        ? colorScheme.onSurface
        : colorScheme.onSurfaceVariant;
    final enabled = !widget.checking;
    final size = widget.size;
    final flag = widget.flag;
    final code = _shown?.code ?? (flag is CountryFlag ? flag.code : null);
    final skeleton = flag is AwaitedFlag && code == null;
    final unknown = _UnknownCountry(size: size, color: foreground);
    final tooltip = context.appLocalizations.retry;
    // ActivityIndicator's 4 wide ring fills 20/24 of it; the 2 clears the flag.
    final ringSize = (size / 2 + 2 + 4) * 2 * 24 / 20;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: tooltip,
        child: PressRegion(
          onTap: enabled ? widget.onRefresh : null,
          onHover: (value) => setState(() => _hovered = value),
          onFocusChange: (value) => setState(() => _focused = value),
          child: ElasticPress(
            enabled: enabled,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: ShapeDecoration(
                color: foreground.withValues(
                  alpha: enabled && _hovered ? 0.08 : 0,
                ),
                shape: AppShape.circle.copyWith(
                  side: _focused ? focusRingSide(colorScheme) : BorderSide.none,
                ),
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  if (flag is UnknownFlag)
                    unknown
                  else if (skeleton)
                    SkeletonPill(width: size, height: size)
                  else
                    Semantics(
                      container: true,
                      image: true,
                      label: code!.toUpperCase(),
                      child: _buildFlag(unknown),
                    ),
                  Positioned.fill(
                    child: OverflowBox(
                      maxWidth: ringSize,
                      maxHeight: ringSize,
                      child: FadeBox(
                        child: widget.checking && !skeleton
                            ? ActivityIndicator(size: ringSize)
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UnknownCountry extends StatelessWidget {
  const _UnknownCountry({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: DashboardColors.of(context).tone2,
        shape: AppShape.circle,
        shadows: DashboardShadows.mark(context),
      ),
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: GlyphIcon(AppGlyphs.proxies, size: size * 0.42, color: color),
        ),
      ),
    );
  }
}
