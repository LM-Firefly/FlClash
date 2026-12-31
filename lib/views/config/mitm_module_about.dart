import 'dart:io' show Platform;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

const _iconSize = 72.0;

/// What a module says it is, and what keeps it from applying as written.
class MitmModuleHeader extends StatelessWidget {
  const MitmModuleHeader({
    super.key,
    required this.module,
    required this.content,
    required this.unread,
    required this.nameKey,
  });

  final MitmModule module;
  final MitmModuleDetails? content;

  /// Why its text cannot be read.
  final String? unread;
  final GlobalKey nameKey;

  /// A module written for Apple systems still applies, so this only informs.
  String? _systemTip(AppLocalizations appLocalizations) {
    final target = module.system;
    final current = system.isMacOS ? 'mac' : Platform.operatingSystem;
    if (target == null || target.toLowerCase().contains(current)) {
      return null;
    }
    return appLocalizations.mitmModuleSystemTip(target);
  }

  String? _requirementTip(AppLocalizations appLocalizations) {
    final read = content?.read;
    final requirement = read?.meta.requirement;
    if (requirement == null) {
      return null;
    }
    return switch (read?.off) {
      null => null,
      'requirementUnreadable' =>
        appLocalizations.mitmModuleRequirementUnknownTip(requirement),
      _ => appLocalizations.mitmModuleRequirementTip(requirement),
    };
  }

  String _origin(AppLocalizations appLocalizations) {
    final url = module.url;
    if (url == null) {
      return appLocalizations.local;
    }
    final host = Uri.tryParse(url)?.host ?? '';
    return host.isEmpty ? appLocalizations.remote : host;
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final secondary = AppTextStyle.subheadline
        .of(context)
        .copyWith(color: colorScheme.onSurfaceVariant);
    final requirementTip = _requirementTip(appLocalizations);
    final systemTip = _systemTip(appLocalizations);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              Row(
                spacing: 16,
                children: [
                  MarkWell(
                    src: module.shownIcon,
                    name: module.name,
                    size: _iconSize,
                    covers: true,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Text(
                          module.name,
                          key: nameKey,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.title2.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (content?.read.meta.category case final category?
                                when category.isNotEmpty)
                              Text(category, style: secondary),
                            RecordLabel(label: _origin(appLocalizations)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (module.description.isNotEmpty)
                Text(module.description, style: secondary),
            ],
          ),
        ),
        ErrorBanner(message: unread),
        if (requirementTip != null)
          NoticeBanner(
            glyph: AppGlyphs.warning,
            message: requirementTip,
            color: colorScheme.warningContainer,
            foregroundColor: colorScheme.onWarningContainer,
          ),
        if (systemTip != null)
          NoticeBanner(
            glyph: AppGlyphs.info,
            message: systemTip,
            color: context.raisedSurfaceLevel.colorOf(colorScheme),
            foregroundColor: colorScheme.onSurfaceVariant,
          ),
      ],
    );
  }
}

/// Where a module was read from and when; a tap on its button copies the URL.
class MitmModuleOriginItem extends StatelessWidget {
  const MitmModuleOriginItem({
    super.key,
    required this.module,
    required this.isUpdating,
  });

  final MitmModule module;
  final bool isUpdating;

  String _updated(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    if (isUpdating) {
      return appLocalizations.mitmModuleUpdating;
    }
    final time = module.lastUpdateTime.getLastUpdateTimeDesc(context);
    return time == appLocalizations.justNow
        ? time
        : appLocalizations.updatedAgo(time);
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final url = module.url;
    return ListItem(
      title: TickBuilder(
        duration: const Duration(minutes: 1),
        builder: (context, _) => Text.rich(
          TextSpan(
            text: url == null
                ? appLocalizations.local
                : appLocalizations.mitmModuleUrl,
            children: [
              TextSpan(
                text: '   ${_updated(context)}',
                style: context.listCaptionStyle,
              ),
            ],
          ),
        ),
      ),
      subtitle: url == null
          ? null
          : MiddleEllipsisText(
              url,
              maxLines: 2,
              style: context.listCaptionStyle.toJetBrainsMono,
            ),
      trailing: isUpdating
          ? const ActivityIndicator(size: 24)
          : url == null
          ? null
          : IconButton(
              tooltip: appLocalizations.copy,
              onPressed: () => dialogs.copy(url),
              icon: GlyphIcon(
                AppGlyphs.copy,
                color: context.colorScheme.primary,
              ),
            ),
    );
  }
}
