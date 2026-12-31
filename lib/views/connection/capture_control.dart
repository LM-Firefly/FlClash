import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/mitm.dart';
import 'package:fl_clash/views/config/mitm_certificate.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'http_capture.dart';

/// The switch of HTTP capture beside its state, what still keeps it from
/// recording, and the way to the hosts it decrypts.
class CaptureControl extends ConsumerWidget {
  const CaptureControl({super.key});

  static const _gap = 12.0;

  static double _headerHeightAt(double scale) =>
      math.max(Switch.trackHeight, 24 * scale);

  static double desktopHeightAt(double scale) =>
      _headerHeightAt(scale) + _gap + _CaptureRow.desktopHeightAt(scale);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.appLocalizations;
    final mobile = !DashboardDensityScope.of(context).isDesktop;
    final status = watchCaptureStatus(ref);
    final needsCertificate = status == CaptureStatus.needsCertificate;
    void openCertificate() =>
        MitmCertificateItem.open(context, ref, isAndroid: system.isAndroid);
    void openHostnames() =>
        pushNestedPage<void>(context, const MitmHostnameView());
    final header = SizedBox(
      height: _headerHeightAt(DashboardDensityScope.scaleOf(context)),
      child: Row(
        spacing: 8,
        children: [
          GlyphIcon(
            AppGlyphs.target,
            size: DashboardCardHeader.glyphSize,
            color: context.colorScheme.onSurfaceVariant,
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => Row(
                spacing: 8,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                    child: Text(
                      mobile ? l.httpCapture : l.captureOverview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: mobile
                          ? DashboardText.mobileCardTitle(context)
                          : DashboardText.cardTitle(context),
                    ),
                  ),
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: !mobile && needsCertificate
                          ? _CaptureHint(
                              label: l.captureNeedsCertificate,
                              onPressed: openCertificate,
                            )
                          : _CaptureStatusLabel(status),
                    ),
                  ),
                ],
              ),
            ),
          ),
          DashboardSwitch(
            value: status != CaptureStatus.off,
            semanticLabel: l.httpCapture,
            onChanged: (value) => value
                ? turnOnHttpCapture(context, ref)
                : turnOffHttpCapture(context, ref),
          ),
          if (!mobile && !system.isIOS)
            PopupAnchor(
              targetBuilder: (open) => DecoratedBox(
                decoration: ShapeDecoration(
                  color: DashboardColors.of(context).tone,
                  shape: AppShape.circle,
                ),
                child: DashboardIconButton(
                  glyph: AppGlyphs.settings,
                  tooltip: l.httpCaptureLimit,
                  onPressed: open,
                ),
              ),
              popupBuilder: (_) => PopupMenu(items: captureLimitItems(ref, l)),
            ),
        ],
      ),
    );
    return Column(
      spacing: _gap,
      children: [
        header,
        if (mobile && needsCertificate)
          _CaptureRow(
            warning: AppGlyphs.certificate,
            label: l.captureNeedsCertificate,
            onPressed: openCertificate,
          ),
        if (status == CaptureStatus.needsHost)
          _CaptureRow(
            warning: AppGlyphs.target,
            label: l.captureNeedsHost,
            onPressed: openHostnames,
          )
        else
          _CaptureRow(
            label: l.hostname,
            value: watchMitmHostnameCount(ref, l),
            onPressed: openHostnames,
          ),
      ],
    );
  }
}

class _CaptureStatusLabel extends StatelessWidget {
  const _CaptureStatusLabel(this.status);

  final CaptureStatus status;

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final (label, color) = switch (status) {
      CaptureStatus.off => (l.disabled, colorScheme.onSurfaceVariant),
      CaptureStatus.recording => (l.captureRecording, colorScheme.success),
      _ => (l.captureNotReady, colorScheme.onWarningContainer),
    };
    final dot = status.dotOf(colorScheme);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (dot != null)
          DecoratedBox(
            decoration: ShapeDecoration(color: dot, shape: AppShape.circle),
            child: const SizedBox.square(dimension: 7),
          ),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.footnote
                .of(context, emphasized: true)
                .copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

/// What desktop still needs, in the header.
class _CaptureHint extends StatelessWidget {
  const _CaptureHint({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final color = context.colorScheme.onWarningContainer;
    return PressSurface(
      fill: context.colorScheme.warningContainer,
      shape: AppShape.full,
      minimum: const BoxConstraints(minHeight: Switch.trackHeight),
      padding: const EdgeInsets.fromLTRB(12, 0, 8, 0),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Flexible(
            child: DashboardFitText(
              label,
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: color),
            ),
          ),
          GlyphIcon(Glyphs.chevronForward, size: 14, color: color),
        ],
      ),
    );
  }
}

/// A row across the card that opens a page: with [value] at its end, or
/// yellow behind [warning] when capture waits on that page.
class _CaptureRow extends StatelessWidget {
  const _CaptureRow({
    this.warning,
    required this.label,
    this.value,
    required this.onPressed,
  });

  static double desktopHeightAt(double scale) => 36 * scale;

  final Glyph? warning;
  final String label;
  final String? value;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final mobile = !DashboardDensityScope.of(context).isDesktop;
    final colorScheme = context.colorScheme;
    final warning = this.warning;
    final value = this.value;
    final color = warning == null ? null : colorScheme.onWarningContainer;
    final title = Text(
      label,
      maxLines: mobile ? null : 1,
      overflow: mobile ? null : TextOverflow.ellipsis,
      style: AppTextStyle.footnote
          .of(context, emphasized: true)
          .copyWith(color: color),
    );
    return PressSurface(
      fill: warning == null
          ? DashboardColors.of(context).tone
          : colorScheme.warningContainer,
      shape: mobile ? AppShape.all(DashboardCorner.mobileBlock) : AppShape.full,
      minimum: BoxConstraints(
        minHeight: mobile
            ? 44
            : desktopHeightAt(DashboardDensityScope.scaleOf(context)),
      ),
      padding: mobile
          ? const EdgeInsets.fromLTRB(14, 8, 12, 8)
          : const EdgeInsets.fromLTRB(12, 0, 10, 0),
      onPressed: onPressed,
      child: Row(
        spacing: 8,
        children: [
          if (warning != null) GlyphIcon(warning, size: 18, color: color),
          Expanded(
            child: value == null
                ? title
                : DashboardCappedRow(
                    share: 0.65,
                    start: title,
                    end: Text(
                      value,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: colorScheme.onSurfaceVariant),
                    ),
                  ),
          ),
          GlyphIcon(
            Glyphs.chevronForward,
            size: 16,
            color: color ?? colorScheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}
