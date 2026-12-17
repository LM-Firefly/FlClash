import 'dart:typed_data';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/features/ip_quality/labels.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:vector_graphics/vector_graphics_compat.dart'
    show RenderingStrategy;

import 'card.dart';

const _ipChipGap = 4.0;

const _flagMask =
    '<mask id="a"><circle cx="256" cy="256" r="256" fill="#fff"/></mask>'
    '<g mask="url(#a)">';
const _flagClip =
    '<clipPath id="a"><circle cx="256" cy="256" r="256"/></clipPath>'
    '<g clip-path="url(#a)">';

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
    final info = this.info;
    final appLocalizations = context.appLocalizations;
    final Widget ip = info != null
        ? Tooltip(
            message: appLocalizations.details(appLocalizations.outboundIp),
            child: FocusRing(
              shape: AppShape.xs,
              standsOff: true,
              child: PressRegion(
                onTap: () => showIpQualitySheet(context, ip: info.ip),
                shape: AppShape.xs,
                overlay: PressRegion.focusOverlay,
                child: _IpText(ip: info.ip, style: style),
              ),
            ),
          )
        : failed
        ? Text(
            appLocalizations.serviceFailed,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(color: colorScheme.error),
          )
        : SkeletonText(width: 140, style: style);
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
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ip,
                ),
              ),
              const SizedBox(height: _ipChipGap),
              if (failed)
                SizedBox(
                  height: _chipHeight(large),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      appLocalizations.tapIconToRetry,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DashboardText.label(context),
                    ),
                  ),
                )
              else
                _IpChips(quality: quality, loading: loading, large: large),
            ],
          ),
        ),
      ],
    );
  }
}

class _IpText extends ConsumerWidget {
  const _IpText({required this.ip, required this.style});

  final String ip;
  final TextStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hideIp = ref.watch(
      appSettingProvider.select((state) => state.hideIp),
    );
    return DashboardFitText(hideIp ? IpQualityText.mask : ip, style: style);
  }
}

double _chipHeight(bool large) => large ? 28 : 24;

class _IpChips extends StatelessWidget {
  const _IpChips({
    required this.quality,
    required this.loading,
    required this.large,
  });

  final IpQuality? quality;
  final bool loading;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final height = _chipHeight(large);
    return SizedBox(
      height: height,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Row(
          spacing: 6,
          children: switch (quality) {
            final quality? => [
              Semantics(
                label: quality.type.label(context),
                excludeSemantics: true,
                child: DashboardChip(
                  label: quality.type.shortLabel(context),
                  large: large,
                ),
              ),
              if (quality.level case final level?)
                _QualityChip(level: level, large: large),
            ],
            null when loading => [
              for (var i = 0; i < 2; i++)
                SkeletonPill(width: 48, height: height),
            ],
            null => [
              DashboardChip(
                label: context.appLocalizations.ipTypeUnknown,
                large: large,
              ),
            ],
          },
        ),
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
    return Semantics(
      label: '${context.appLocalizations.ipQuality} ${level.label(context)}',
      excludeSemantics: true,
      child: DashboardChip(
        label: level.shortLabel(context),
        tone: switch (level) {
          IpQualityLevel.good => DashboardChipTone.ok,
          IpQualityLevel.normal => DashboardChipTone.warn,
          IpQualityLevel.risky => DashboardChipTone.error,
        },
        large: large,
      ),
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
  static final _outOpacity = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 0.0,
      ).chain(CurveTween(curve: const Cubic(0.4, 0, 1, 1))),
      weight: 6,
    ),
    TweenSequenceItem(tween: ConstantTween(0.0), weight: 14),
  ]);
  static final _inCurve = CurveTween(
    curve: const Interval(0.3, 1, curve: Cubic(0, 0, 0.2, 1)),
  );
  static final _inScale = Tween(begin: 0.92, end: 1.0).chain(_inCurve);
  // Above zero, or the incoming flag is not painted and so not rasterized.
  static const _primed = AlwaysStoppedAnimation(1 / 255);

  var _hovered = false;
  var _focused = false;
  late final AnimationController _swap =
      AnimationController(vsync: this, duration: commonDuration)
        ..addStatusListener((status) {
          if (status.isCompleted) {
            setState(_land);
          }
        });
  String? _shown;
  String? _incoming;
  var _drawn = false;

  @override
  void initState() {
    super.initState();
    if (widget.flag case CountryFlag(:final code)) {
      _shown = code;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.disableAnimations && _swap.isAnimating) {
      _land();
    }
  }

  @override
  void didUpdateWidget(_CountryBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    switch (widget.flag) {
      case AwaitedFlag():
        break;
      case UnknownFlag():
        _swap.reset();
        _shown = null;
        _incoming = null;
        _drawn = false;
      case CountryFlag(:final code):
        // A swap under way runs out first, or its half faded flag would jump.
        if (!_swap.isAnimating) {
          _take(code);
        }
    }
  }

  void _take(String code) {
    if (code == _shown) {
      _incoming = null;
    } else if (_shown == null || !_drawn) {
      _shown = code;
      _incoming = null;
      _drawn = false;
    } else {
      _incoming = code;
    }
  }

  void _land() {
    _shown = _incoming;
    _incoming = null;
    _swap.reset();
    if (widget.flag case CountryFlag(:final code)) {
      _take(code);
    }
  }

  @override
  void dispose() {
    _swap.dispose();
    super.dispose();
  }

  void _onReady(String code) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (code == _shown) {
        _drawn = true;
      } else if (code == _incoming && !_swap.isAnimating) {
        setState(() {
          if (context.disableAnimations) {
            _land();
          } else {
            _swap.forward(from: 0);
          }
        });
      }
    });
  }

  Widget _buildFlag(String code, Widget fallback) {
    final incoming = code == _incoming;
    final swapping = _swap.isAnimating;
    final (Animation<double> opacity, Animation<double> scale) = switch ((
      incoming,
      swapping,
    )) {
      (true, false) => (_primed, kAlwaysCompleteAnimation),
      (true, true) => (_swap.drive(_inCurve), _swap.drive(_inScale)),
      (false, true) => (_swap.drive(_outOpacity), kAlwaysCompleteAnimation),
      (false, false) => (kAlwaysCompleteAnimation, kAlwaysCompleteAnimation),
    };
    return ExcludeSemantics(
      key: ValueKey(code),
      excluding: incoming,
      child: FadeTransition(
        opacity: opacity,
        child: ScaleTransition(
          scale: scale,
          child: _CircleFlag(
            code: code,
            size: widget.size,
            fallback: fallback,
            placeholder: !incoming,
            onReady: () => _onReady(code),
          ),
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
    final skeleton = flag is AwaitedFlag && (_shown == null || !_drawn);
    final tooltip = context.appLocalizations.retry;
    final unknown = _UnknownCountry(size: size, color: foreground);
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
                    _MarkShadow(child: unknown)
                  else if (skeleton)
                    SkeletonPill(width: size, height: size)
                  else
                    SizedBox.square(
                      dimension: size,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          if (_incoming case final code?)
                            _buildFlag(code, unknown),
                          if (_shown case final code?)
                            _buildFlag(code, unknown),
                        ],
                      ),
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

class _CircleFlag extends StatelessWidget {
  const _CircleFlag({
    required this.code,
    required this.size,
    required this.fallback,
    required this.placeholder,
    required this.onReady,
  });

  final String code;
  final double size;
  final Widget fallback;
  final bool placeholder;
  final VoidCallback onReady;

  @override
  Widget build(BuildContext context) {
    // Only the package's assets are used: its widget cannot rasterize, so the
    // SVG mask would cost two offscreen layers on every frame.
    return SvgPicture(
      _CircleFlagLoader(code),
      width: size,
      height: size,
      renderingStrategy: RenderingStrategy.raster,
      semanticsLabel: code.toUpperCase(),
      placeholderBuilder: (_) => placeholder
          ? SkeletonPill(width: size, height: size)
          : SizedBox.square(dimension: size),
      imageBuilder: (_, flag) {
        onReady();
        return _MarkShadow(child: flag);
      },
      errorBuilder: (_, _, _) {
        onReady();
        return _MarkShadow(child: fallback);
      },
    );
  }
}

class _MarkShadow extends StatelessWidget {
  const _MarkShadow({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: AppShape.circle,
        shadows: DashboardShadows.mark(context),
      ),
      child: child,
    );
  }
}

// vector_graphics drops a mask's alpha, which leaves the round flag's rim jagged.
class _CircleFlagLoader extends SvgAssetLoader {
  const _CircleFlagLoader(String code)
    : super('assets/svg/$code.svg', packageName: 'circle_flags');

  @override
  String provideSvg(ByteData? message) =>
      super.provideSvg(message).replaceFirst(_flagMask, _flagClip);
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
