import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/host/web_dav.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart' show ShapeBadge;
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/shapes/shapes.dart';

import 'backup_row.dart';

/// What is going on with the backups, above their list.
class WebDavStatusHeader extends ConsumerWidget {
  const WebDavStatusHeader({
    super.key,
    required this.last,
    required this.onBackUp,
    required this.onRefresh,
    required this.onCancel,
  });

  static const _buttonWidth = 200.0;
  static const _minButtonWidth = 128.0;

  final BackupFile? last;
  final VoidCallback? onBackUp;
  final VoidCallback onRefresh;
  final VoidCallback onCancel;

  ({String title, String? detail}) _textsOf(
    BuildContext context,
    WebDavStatus status,
  ) {
    final appLocalizations = context.appLocalizations;
    if (status.upload case final upload?) {
      return switch (upload.sent) {
        TransferProgress(:final done, :final total?) => (
          title: appLocalizations.uploadingBackup,
          detail: '${done.traffic.show} / ${total.traffic.show}',
        ),
        _ => (title: appLocalizations.packingBackup, detail: null),
      };
    }
    if (status.fault case BackupFault(:final isUpload, :final error)) {
      final reason = userFacingErrorMessage(error, appLocalizations);
      return isUpload
          ? (title: appLocalizations.backupFailed, detail: reason)
          : (
              title: appLocalizations.cannotConnect,
              detail: '$reason\n${appLocalizations.backupsFromLastTime}',
            );
    }
    final last = this.last;
    return (
      title: last == null
          ? appLocalizations.noBackups
          : status.isUploaded
          ? appLocalizations.backupDone
          : lastBackupText(context, last),
      detail: null,
    );
  }

  Widget _buildButton(BuildContext context, WebDavStatus status) {
    final appLocalizations = context.appLocalizations;
    if (status.upload != null) {
      return TonalButton(
        size: TonalButtonSize.docked,
        label: appLocalizations.cancel,
        onPressed: onCancel,
      );
    }
    final fault = status.fault;
    final isFree = !status.isBusy && !status.isListing;
    final onPressed = fault?.isUpload == false ? onRefresh : onBackUp;
    return FilledButton(
      onPressed: isFree && onBackUp != null ? onPressed : null,
      child: Text(
        fault == null ? appLocalizations.backUpNow : appLocalizations.retry,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = context.colorScheme;
    final status = ref.watch(webDavProvider);
    final uri = ref.watch(davSettingProvider.select((dav) => dav?.uri ?? ''));
    final isMobile = ViewScope.isMobileOf(context);
    final (:title, :detail) = _textsOf(context, status);
    final align = isMobile ? TextAlign.center : TextAlign.start;
    final texts = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: isMobile
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            title,
            textAlign: align,
            style: AppTextStyle.title2
                .of(context, emphasized: true)
                .copyWith(color: colorScheme.onSurface),
          ),
        ),
        Text(
          detail ?? webDavHostOf(uri),
          textAlign: align,
          style: AppTextStyle.subheadline
              .of(context)
              .copyWith(color: colorScheme.onSurfaceVariant),
        ),
      ],
    );
    final button = ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: isMobile ? _buttonWidth : _minButtonWidth,
        maxWidth: isMobile ? _buttonWidth : double.infinity,
        minHeight: TonalButtonSize.docked.button,
      ),
      child: _buildButton(context, status),
    );
    if (isMobile) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Column(
          children: [
            _Badge(status: status),
            const SizedBox(height: 16),
            texts,
            const SizedBox(height: 16),
            button,
          ],
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.listInsets.leading,
        4,
        context.listInsets.leading,
        12,
      ),
      child: Row(
        children: [
          _Badge(status: status),
          const SizedBox(width: 24),
          Expanded(child: texts),
          const SizedBox(width: 24),
          button,
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.status});

  static const _size = 108.0;
  static const _shapeSize = 100.0;
  static const _shapeSizeInRing = 80.0;
  static const _glyphSize = 48.0;

  final WebDavStatus status;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final upload = status.upload;
    final (color, onColor, glyph) = switch (status) {
      WebDavStatus(upload: _?) => (
        colorScheme.primary,
        colorScheme.onPrimary,
        AppGlyphs.cloudUpload,
      ),
      WebDavStatus(fault: _?) => (
        colorScheme.errorFill,
        colorScheme.onErrorFill,
        AppGlyphs.cloudError,
      ),
      WebDavStatus(isUploaded: true) => (
        colorScheme.successFill,
        colorScheme.onSuccessFill,
        AppGlyphs.cloudCheck,
      ),
      _ => (colorScheme.primary, colorScheme.onPrimary, AppGlyphs.cloudCheck),
    };
    final sent = switch (upload?.sent) {
      TransferProgress(:final done, :final total?) when total > 0 =>
        done / total,
      _ => 0.0,
    };
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: _size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (upload != null)
              TweenAnimationBuilder(
                tween: Tween(end: sent),
                duration: context.motionDuration(commonDuration),
                builder: (_, value, _) => CustomPaint(
                  size: const Size.square(_size),
                  painter: _RingPainter(
                    value: value,
                    color: colorScheme.primary,
                    track: context.raisedSurfaceLevel.next.colorOf(colorScheme),
                  ),
                ),
              ),
            AnimatedScale(
              scale: upload == null ? 1 : _shapeSizeInRing / _shapeSize,
              duration: context.motionDuration(commonDuration),
              curve: Easing.emphasizedDecelerate,
              child: AnimatedSwitcher(
                duration: context.motionDuration(commonDuration),
                child: ShapeBadge(
                  key: ValueKey((color, glyph)),
                  shape: MaterialShapes.cookie9Sided,
                  color: color,
                  size: _shapeSize,
                  child: GlyphIcon(
                    glyph,
                    size: _glyphSize,
                    fill: 1,
                    color: onColor,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.value,
    required this.color,
    required this.track,
  });

  static const _stroke = 4.0;

  final double value;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final ring = (Offset.zero & size).deflate(_stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawOval(ring, paint);
    if (value > 0) {
      final sweep = value.clamp(0.0, 1.0) * math.pi * 2;
      canvas.drawArc(ring, -math.pi / 2, sweep, false, paint..color = color);
    }
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.color != color ||
      oldDelegate.track != track;
}
