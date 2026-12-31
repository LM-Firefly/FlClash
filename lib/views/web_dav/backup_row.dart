import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/web_dav.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' show DateFormat;

String? _systemOf(BackupFile file) => switch (file.os) {
  'android' => 'Android',
  'ios' => 'iOS',
  'linux' => 'Linux',
  'macos' => 'macOS',
  'ohos' => 'HarmonyOS',
  'windows' => 'Windows',
  _ => null,
};

Glyph _glyphOf(BackupFile file) => switch (file.os) {
  'android' || 'ios' || 'ohos' => AppGlyphs.phone,
  'linux' || 'macos' || 'windows' => AppGlyphs.computer,
  _ => AppGlyphs.profiles,
};

String _localeOf(BuildContext context) =>
    Localizations.localeOf(context).toString();

/// The month a list puts [time] under.
String backupMonthOf(BuildContext context, DateTime? time) {
  final appLocalizations = context.appLocalizations;
  final now = DateTime.now();
  final locale = _localeOf(context);
  return switch (time) {
    null => appLocalizations.unknown,
    DateTime(:final year, :final month)
        when year == now.year && month == now.month =>
      appLocalizations.thisMonth,
    DateTime(:final year) when year == now.year => DateFormat.MMM(
      locale,
    ).format(time),
    _ => DateFormat.yMMM(locale).format(time),
  };
}

String _timeText(BuildContext context, DateTime time) {
  final appLocalizations = context.appLocalizations;
  final locale = _localeOf(context);
  final now = DateTime.now();
  bool isOn(DateTime day) =>
      time.year == day.year && time.month == day.month && time.day == day.day;
  final day = isOn(now)
      ? appLocalizations.usageToday
      : isOn(DateTime(now.year, now.month, now.day - 1))
      ? appLocalizations.usageYesterday
      : (time.year == now.year
                ? DateFormat.MMMd(locale)
                : DateFormat.yMMMd(locale))
            .format(time);
  final clock = MediaQuery.alwaysUse24HourFormatOf(context)
      ? DateFormat.Hm(locale)
      : DateFormat.jm(locale);
  return '$day ${clock.format(time)}';
}

String lastBackupText(BuildContext context, BackupFile last) {
  final time = last.time;
  return time == null
      ? last.name
      : context.appLocalizations.lastBackupTime(
          time.getLastUpdateTimeDesc(context),
        );
}

String webDavHostOf(String uri) {
  final host = Uri.tryParse(uri.trim())?.host ?? '';
  return host.isEmpty ? uri : host;
}

class BackupRow extends StatelessWidget {
  const BackupRow({
    super.key,
    required this.file,
    this.isSelected,
    this.onPressed,
  });

  final BackupFile file;

  /// Null where backups are not being selected.
  final bool? isSelected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final time = file.time;
    final system = _systemOf(file);
    final isSelected = this.isSelected;
    return DecorationListItem(
      isSelected: isSelected,
      contentPadding: isSelected == null
          ? null
          : EdgeInsetsDirectional.only(
              start: context.listInsets.leading - Checkbox.edgeInset,
              end: context.listInsets.trailing,
            ),
      leading: _Leading(
        glyph: _glyphOf(file),
        isSelected: isSelected,
        onSelected: onPressed,
      ),
      title: Text(
        time == null ? file.name : _timeText(context, time),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: time == null && system == null
          ? null
          : Text(
              system ?? file.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      trailing: switch (file.size) {
        final size? => Text(
          size.traffic.show,
          style: AppTextStyle.subheadline
              .of(context)
              .copyWith(color: context.colorScheme.onSurfaceVariant),
        ),
        null => null,
      },
      onPressed: onPressed,
    );
  }
}

class _Leading extends StatelessWidget implements ListLeadingSpace {
  const _Leading({
    required this.glyph,
    required this.isSelected,
    required this.onSelected,
  });

  static const _size = 40.0;

  final Glyph glyph;
  final bool? isSelected;
  final VoidCallback? onSelected;

  @override
  ListLeadingFit leadingFitIn(BuildContext context) =>
      const ListLeadingFit.badge();

  @override
  Widget build(BuildContext context) {
    final onSelected = this.onSelected;
    final well = DecoratedBox(
      decoration: ShapeDecoration(
        color: context.raisedSurfaceLevel.colorOf(context.colorScheme),
        shape: AppShape.sm,
      ),
      child: SizedBox.square(
        dimension: _size,
        child: Center(child: GlyphIcon(glyph)),
      ),
    );
    if (isSelected == null) {
      return well;
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Checkbox(
          value: isSelected,
          isCircle: true,
          onChanged: onSelected == null ? null : (_) => onSelected(),
        ),
        well,
      ],
    );
  }
}
