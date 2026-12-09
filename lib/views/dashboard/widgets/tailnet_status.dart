import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/tailscale.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'live_status.dart';
import 'live_status_card.dart';

final class TailnetLiveStatus extends LiveStatus {
  const TailnetLiveStatus(this.phase, {this.status, super.preview});

  final TailnetPhase phase;
  final MeshStatus? status;

  @override
  Object get pillKind => preview ?? (TailnetLiveStatus, phase);

  @override
  String? pillNumber(int count) => null;

  String _title(AppLocalizations appLocalizations) => switch (phase) {
    TailnetPhase.needsLogin => appLocalizations.tailnetSignInTitle,
    TailnetPhase.needsApproval => appLocalizations.tailnetApprovalTitle,
    TailnetPhase.connected => appLocalizations.tailnetConnectedTitle,
    TailnetPhase.failed => appLocalizations.tailnetFailedTitle,
    TailnetPhase.off ||
    TailnetPhase.idle ||
    TailnetPhase.connecting => appLocalizations.tailnetConnectingTitle,
  };

  @override
  LiveStatusPill pillOf(BuildContext context) {
    final colorScheme = context.colorScheme;
    return (
      fill: colorScheme.primary,
      content: colorScheme.onPrimary,
      label: _title(context.appLocalizations),
      glyph: const GlyphIcon(AppGlyphs.computer, fill: 0),
    );
  }

  @override
  Widget pillBadgeOf(BuildContext context) => TailnetBadge(
    phase: phase,
    ring: SurfaceLevel.page.colorOf(context.colorScheme),
  );

  String _body(AppLocalizations appLocalizations) {
    final status = this.status;
    return switch (phase) {
      TailnetPhase.needsLogin => switch (status?.loginError) {
        final error? when error.isNotEmpty => error,
        _ => appLocalizations.tailnetSignInDesc,
      },
      TailnetPhase.needsApproval => appLocalizations.tailnetApprovalDesc,
      TailnetPhase.connected => [
        if (status != null && status.name.isNotEmpty) status.name,
        if (status?.exitPeer case final exit?)
          appLocalizations.exitNodeNamed(exit.name),
      ].join('\n'),
      TailnetPhase.failed => status?.error ?? '',
      TailnetPhase.off ||
      TailnetPhase.idle ||
      TailnetPhase.connecting => appLocalizations.tailnetConnectingDesc,
    };
  }

  void _openPage(BuildContext context) {
    Navigator.of(context).pop();
    unawaited(BaseNavigator.push<void>(context, const TailscaleView()));
  }

  LiveStatusAction? _action(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  ) {
    final colorScheme = context.colorScheme;
    final appLocalizations = context.appLocalizations;
    return switch (phase) {
      TailnetPhase.needsLogin => (
        label: ref.watch(tailnetSignInProvider)
            ? appLocalizations.tailnetSignInPending
            : appLocalizations.signIn,
        onPressed: scope.effect(
          () => unawaited(ref.read(tailnetSignInProvider.notifier).signIn()),
        ),
        background: colorScheme.warningFill,
        foreground: colorScheme.onWarningFill,
      ),
      TailnetPhase.connected => (
        label: appLocalizations.manage,
        onPressed: scope.effect(() => _openPage(context)),
        background: scope.neutral,
        foreground: colorScheme.onSurface,
      ),
      TailnetPhase.failed => (
        label: appLocalizations.view,
        onPressed: scope.effect(() => _openPage(context)),
        background: colorScheme.errorFill,
        foreground: colorScheme.onErrorFill,
      ),
      TailnetPhase.off ||
      TailnetPhase.idle ||
      TailnetPhase.connecting ||
      TailnetPhase.needsApproval => null,
    };
  }

  @override
  LiveStatusCard cardOf(
    BuildContext context,
    WidgetRef ref,
    LiveStatusCardScope scope,
  ) {
    return (
      tint: scope.neutral,
      hero: _TailnetHero(
        phase: phase,
        status: status,
        ring: scope.neutral,
        live: scope.live,
      ),
      title: _title(context.appLocalizations),
      body: _body(context.appLocalizations),
      action: _action(context, ref, scope),
      ask: null,
    );
  }
}

List<LiveStatus> watchTailnetStatuses(
  WidgetRef ref, {
  required bool separateCore,
}) {
  final phase = ref.watch(tailnetPhaseProvider);
  if (phase == TailnetPhase.off ||
      phase == TailnetPhase.idle ||
      ref.watch(heldCoreStatusProvider) == CoreStatus.disconnected) {
    return const [];
  }
  return [
    TailnetLiveStatus(phase, status: ref.watch(tailnetStatusProvider).value),
  ];
}

const _previewStatus = MeshStatus(
  state: MeshState.running,
  name: 'example.ts.net',
  error: 'control server unreachable',
  own: MeshPeer(id: '1', name: 'this', addrs: ['100.101.2.3']),
  exitNode: '2',
  peers: [
    MeshPeer(id: '2', name: 'router', online: true),
    MeshPeer(id: '3', name: 'nas', online: true),
    MeshPeer(id: '4', name: 'laptop'),
  ],
);

const tailnetStatusPreviews = <LiveStatus>[
  TailnetLiveStatus(
    TailnetPhase.connected,
    status: _previewStatus,
    preview: 'tailnet',
  ),
  TailnetLiveStatus(TailnetPhase.connecting, preview: 'tailnetConnecting'),
  TailnetLiveStatus(TailnetPhase.needsLogin, preview: 'tailnetSignIn'),
  TailnetLiveStatus(
    TailnetPhase.needsApproval,
    status: _previewStatus,
    preview: 'tailnetApproval',
  ),
  TailnetLiveStatus(
    TailnetPhase.failed,
    status: _previewStatus,
    preview: 'tailnetFailed',
  ),
];

/// The corner mark that tells a computer's state, over a [ring] of the color
/// behind it.
class TailnetBadge extends StatelessWidget {
  const TailnetBadge({super.key, required this.phase, required this.ring});

  final TailnetPhase phase;
  final Color ring;

  // The glyphs' filled discs reach 9.7 of their 12.
  static const _discScale = 12 / 9.7;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final connected = phase == TailnetPhase.connected;
    return FractionallySizedBox(
      widthFactor: connected ? 0.33 : 0.44,
      heightFactor: connected ? 0.33 : 0.44,
      alignment: AlignmentDirectional.bottomEnd,
      child: DecoratedBox(
        decoration: ShapeDecoration(color: ring, shape: AppShape.circle),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = constraints.maxWidth;
              Widget disc(Color color, [Widget? child]) => DecoratedBox(
                decoration: ShapeDecoration(
                  color: color,
                  shape: AppShape.circle,
                ),
                child: Center(child: child),
              );
              Widget mark(Glyph glyph, Color color) => OverflowBox(
                maxWidth: size * _discScale,
                maxHeight: size * _discScale,
                child: GlyphIcon(
                  glyph,
                  size: size * _discScale,
                  fill: 1,
                  color: color,
                ),
              );
              return switch (phase) {
                TailnetPhase.connected => disc(colorScheme.successFill),
                TailnetPhase.needsLogin => mark(
                  AppGlyphs.account,
                  colorScheme.warningFill,
                ),
                TailnetPhase.needsApproval => mark(
                  AppGlyphs.clock,
                  colorScheme.warningFill,
                ),
                TailnetPhase.failed => mark(
                  AppGlyphs.error,
                  colorScheme.errorFill,
                ),
                TailnetPhase.off ||
                TailnetPhase.idle ||
                TailnetPhase.connecting => disc(
                  SurfaceLevel.inset.colorOf(colorScheme),
                  ActivityIndicator(size: size * 0.8),
                ),
              };
            },
          ),
        ),
      ),
    );
  }
}

const _sceneSize = Size(304, 96);
const _localCenter = Offset(66, 48);
const _remoteCenter = Offset(238, 48);
const _computerSize = Size(72, 94);
const _remoteBadge = 88.0;

class _TailnetHero extends ConsumerStatefulWidget {
  const _TailnetHero({
    required this.phase,
    required this.status,
    required this.ring,
    required this.live,
  });

  final TailnetPhase phase;
  final MeshStatus? status;
  final Color ring;
  final bool live;

  @override
  ConsumerState<_TailnetHero> createState() => _TailnetHeroState();
}

class _TailnetHeroState extends ConsumerState<_TailnetHero>
    with WidgetsBindingObserver, ActivePollingMixin<_TailnetHero> {
  int? _traffic;
  var _flowing = false;

  @override
  Duration get pollInterval => const Duration(seconds: 2);

  @override
  bool get canPoll =>
      super.canPoll && widget.live && widget.phase == TailnetPhase.connected;

  @override
  Future<void> poll(PollGuard isCurrent) async {
    final MeshStatus status;
    try {
      status = await ref.read(coreHandlerProvider).api.tailnetStatus();
    } catch (error) {
      commonPrint.log('tailnet status: ${compactError(error)}');
      return;
    }
    if (!isCurrent()) {
      return;
    }
    final traffic = status.traffic;
    final flowing = _traffic != null && traffic > _traffic!;
    _traffic = traffic;
    if (flowing != _flowing) {
      setState(() => _flowing = flowing);
    }
  }

  @override
  void didUpdateWidget(_TailnetHero oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) {
      _traffic = null;
      _flowing = false;
      stopPolling();
      startPolling();
    }
  }

  List<Widget> _chips(BuildContext context) {
    final colorScheme = context.colorScheme;
    final appLocalizations = context.appLocalizations;
    final status = widget.status;
    Widget chip(String text, {bool emphasized = false}) => Flexible(
      child: LiveStatusHeroChip(
        text,
        color: emphasized
            ? colorScheme.onSurface
            : colorScheme.onSurfaceVariant,
        emphasized: emphasized,
      ),
    );
    return switch (widget.phase) {
      TailnetPhase.connected => [
        if (status?.own?.addrs.firstOrNull case final address?)
          chip(appLocalizations.thisDeviceAddress(address), emphasized: true),
        if (status != null)
          chip(
            appLocalizations.onlineOfTotal(
              status.onlineCount,
              status.peers.length,
            ),
          ),
      ],
      TailnetPhase.needsLogin => [chip(appLocalizations.notSignedIn)],
      TailnetPhase.needsApproval => [
        if (status != null && status.name.isNotEmpty) chip(status.name),
      ],
      TailnetPhase.failed => [
        if (status != null && status.error.isNotEmpty) chip(status.error),
      ],
      TailnetPhase.off ||
      TailnetPhase.idle ||
      TailnetPhase.connecting => [chip(appLocalizations.controlServer)],
    };
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final animate = switch (widget.phase) {
      TailnetPhase.connecting => true,
      TailnetPhase.connected => _flowing || !widget.live,
      _ => false,
    };
    final computer = _ComputerPainter(
      fill: colorScheme.primaryContainer,
      line: colorScheme.onPrimaryContainer,
    );
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox.fromSize(
                size: _sceneSize,
                child: Stack(
                  children: [
                    for (final center in const [_localCenter, _remoteCenter])
                      Positioned.fromRect(
                        rect: Rect.fromCenter(
                          center: center,
                          width: _computerSize.width,
                          height: _computerSize.height,
                        ),
                        child: CustomPaint(painter: computer),
                      ),
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: _Trail(phase: widget.phase, animate: animate),
                      ),
                    ),
                    Positioned.fromRect(
                      rect: Rect.fromCircle(
                        center: _remoteCenter + const Offset(0, -10),
                        radius: _remoteBadge / 2,
                      ),
                      child: TailnetBadge(
                        phase: widget.phase,
                        ring: widget.ring,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: _chips(context),
            ),
          ],
        ),
      ),
    );
  }
}

/// A screen and its base line, centered on the screen.
class _ComputerPainter extends CustomPainter {
  const _ComputerPainter({required this.fill, required this.line});

  final Color fill;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final screen = AppRadius.all(
      9.5,
    ).toRSuperellipse(Rect.fromCenter(center: center, width: 68, height: 47.5));
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.round
      ..color = line;
    canvas
      ..drawRSuperellipse(screen, Paint()..color = fill)
      ..drawRSuperellipse(screen, stroke)
      ..drawLine(
        center + const Offset(-13.3, 37),
        center + const Offset(13.3, 37),
        stroke,
      );
  }

  @override
  bool shouldRepaint(_ComputerPainter oldDelegate) =>
      oldDelegate.fill != fill || oldDelegate.line != line;
}

class _Trail extends StatefulWidget {
  const _Trail({required this.phase, required this.animate});

  final TailnetPhase phase;
  final bool animate;

  @override
  State<_Trail> createState() => _TrailState();
}

class _TrailState extends State<_Trail> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  void _sync() {
    final animate = widget.animate && !MediaQuery.disableAnimationsOf(context);
    if (animate == _controller.isAnimating) {
      return;
    }
    if (animate) {
      unawaited(_controller.repeat());
    } else {
      _controller.reset();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Trail oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final on = colorScheme.primary;
    final off = colorScheme.outlineVariant;
    return CustomPaint(
      painter: _TrailPainter(_controller, switch (widget.phase) {
        TailnetPhase.needsLogin => [on, on, on, off, off],
        TailnetPhase.failed => [on, on, null, off, off],
        _ => [on, on, on, on, on],
      }),
    );
  }
}

class _TrailPainter extends CustomPainter {
  _TrailPainter(this.animation, this.colors) : super(repaint: animation);

  final AnimationController animation;
  final List<Color?> colors;

  double _opacity(int index) {
    if (!animation.isAnimating) {
      return 1;
    }
    final t = (animation.value - index * 0.1) % 1;
    return switch (t) {
      < 0.25 => 0.25 + 3 * t,
      < 0.6 => 1 - 0.75 * (t - 0.25) / 0.35,
      _ => 0.25,
    };
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final (index, color) in colors.indexed) {
      if (color == null) {
        continue;
      }
      canvas.drawCircle(
        Offset(122 + 15.0 * index, _localCenter.dy),
        3.5,
        Paint()..color = color.withValues(alpha: _opacity(index)),
      );
    }
  }

  @override
  bool shouldRepaint(_TrailPainter oldDelegate) =>
      !identical(oldDelegate.colors, colors);
}
