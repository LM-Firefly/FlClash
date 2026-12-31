import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/host/landing.dart';
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'landing_edit.dart';

class LandingsRow extends ConsumerWidget {
  const LandingsRow(this.profileId, {super.key});

  final int profileId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(
      profileProvider(
        profileId,
      ).select((state) => state == null ? 0 : linksOf(state.overrides).length),
    );
    return ListItem.open(
      title: Text(context.appLocalizations.landing),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            count == 0 ? context.appLocalizations.none : '$count',
            style: context.listValueStyle,
          ),
          const GlyphIcon(AppGlyphs.chevronForward),
        ],
      ),
      widget: LandingsView(profileId),
    );
  }
}

class LandingsView extends ConsumerWidget {
  const LandingsView(this.profileId, {super.key});

  final int profileId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final links = ref.watch(
      profileProvider(profileId).select(
        (state) => SelectValue(
          state == null ? const <LandingLink>[] : linksOf(state.overrides),
        ),
      ),
    );
    final landings = ref.watch(landingsProvider(profileId));
    final isCurrent = ref.watch(currentProfileIdProvider) == profileId;
    final rows = [
      for (final link in links.value)
        _LandingRow(
          profileId,
          link,
          landings.hasError ? null : link.madeOf(landings.value),
          isCurrent
              ? ref.watch(
                  proxyPathProvider(
                    link.key,
                    isGroup: link.isGroup,
                  ).select((path) => path.cutAt),
                )
              : null,
        ),
    ];
    final add = ListItem.open(
      title: Text(
        appLocalizations.add,
        style: TextStyle(color: context.colorScheme.primary),
      ),
      trailing: GlyphIcon(AppGlyphs.add, color: context.colorScheme.primary),
      widget: LandingEditView(profileId),
    );
    return Scaffold(
      title: appLocalizations.landing,
      body: rows.isEmpty
          ? NullStatus(
              label: appLocalizations.landingEmpty,
              illustration: NullStatusIllustration.proxies,
              action: TonalButton(
                size: TonalButtonSize.bar,
                label: appLocalizations.add,
                onPressed: () =>
                    BaseNavigator.push(context, LandingEditView(profileId)),
              ),
            )
          : SectionsView(
              children: [
                generateSection(
                  items: [
                    ...rows.where((row) => row.isCut),
                    ...rows.where((row) => !row.isCut),
                    add,
                  ],
                  footer: landings.hasError
                      ? appLocalizations.readFailed
                      : null,
                ),
              ],
            ),
    );
  }
}

class _LandingRow extends StatelessWidget {
  const _LandingRow(this.profileId, this.link, this.landing, this.cutAt);

  final int profileId;
  final LandingLink link;
  final Landing? landing;

  /// Along the whole path, where that is known.
  final String? cutAt;

  bool get isCut => cutAt != null || (landing?.isCut ?? false);

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final frontFault = landing?.frontFault?.textOf(
      link.front,
      appLocalizations,
    );
    final exitFault = landing?.exitFault?.textOf(link.exit, appLocalizations);
    final reasons = [
      ?frontFault,
      ?exitFault,
      if (cutAt case final cutAt? when cutAt != link.key)
        appLocalizations.landingFrontBroken(cutAt),
    ];
    final notes = [
      for (final name in landing?.withoutUdp ?? const <String>[])
        appLocalizations.landingNoUdp(name),
    ];
    Widget name(String name, Color? color) => EmojiText(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: color),
    );
    return ListItem.open(
      title: Semantics(
        label: appLocalizations.landingRowLabel(link.front, link.exit),
        excludeSemantics: true,
        child: OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          overflowAlignment: OverflowBarAlignment.end,
          spacing: 8,
          children: [
            name(link.front, frontFault == null ? null : colorScheme.error),
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Transform.flip(
                  flipX: true,
                  child: GlyphIcon(
                    AppGlyphs.arrowBack,
                    size: 18,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                Flexible(
                  child: name(
                    link.exit,
                    exitFault == null ? colorScheme.primary : colorScheme.error,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      subtitle: reasons.isEmpty && notes.isEmpty
          ? null
          : Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: reasons.join(', '),
                    style: TextStyle(color: colorScheme.error),
                  ),
                  if (reasons.isNotEmpty && notes.isNotEmpty)
                    const TextSpan(text: '\n'),
                  TextSpan(text: notes.join('\n')),
                ],
              ),
            ),
      widget: LandingEditView(profileId, editing: link),
    );
  }
}
