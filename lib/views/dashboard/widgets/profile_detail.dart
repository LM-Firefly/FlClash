import 'dart:async';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/connection/detail_tabs.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/profiles/apply_scope.dart';
import 'package:fl_clash/views/profiles/extend/extend.dart';
import 'package:fl_clash/views/profiles/preview.dart';
import 'package:fl_clash/views/profiles/profiles.dart';
import 'package:fl_clash/views/proxies/providers.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void showProfileDetailSheet(BuildContext context) {
  showNestedSheet<void>(context, builder: (_) => const ProfileDetailSheet());
}

void showProfilesSheet(BuildContext context) {
  showNestedSheet<void>(
    context,
    builder: (_) => const ProfilesView(picker: true),
  );
}

class ProfileDetailSheet extends ConsumerWidget {
  const ProfileDetailSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    if (profile == null) {
      return const SizedBox.shrink();
    }
    return _ProfileDetail(key: ValueKey(profile.id), profile: profile);
  }
}

class _ProfileDetail extends ConsumerStatefulWidget {
  const _ProfileDetail({super.key, required this.profile});

  final Profile profile;

  @override
  ConsumerState<_ProfileDetail> createState() => _ProfileDetailState();
}

class _ProfileDetailState extends ConsumerState<_ProfileDetail> {
  /// Keeps the extension as it is while the tabs around it come and go.
  final _extendKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // These would load again each time a tab brings the extension back.
    ref
      ..listenManual(scriptsProvider, (_, _) {})
      ..listenManual(globalRulesProvider, (_, _) {})
      ..listenManual(profileRulesProvider(widget.profile.id), (_, _) {})
      ..listenManual(
        profileDisabledRuleIdsProvider(widget.profile.id),
        (_, _) {},
      )
      ..listenManual(sourcePreviewProvider(widget.profile.id), (_, _) {});
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final hasProviders = ref.watch(
      providersProvider.select((providers) => providers.isNotEmpty),
    );
    final isUpdating = ref.watch(isUpdatingProvider(profile.updatingKey));
    final appLocalizations = context.appLocalizations;
    return ApplyScope(
      profileId: profile.id,
      builder: (context, applyAction) => Scaffold(
        title: profile.realLabel,
        titleMenuItems: [
          PopupMenuItem(
            glyph: AppGlyphs.eye,
            label: appLocalizations.runtimeConfig,
            onPressed: () => unawaited(
              pushNestedPage<void>(
                context,
                PreviewProfileView(profile: profile),
              ),
            ),
          ),
        ],
        iconActions: [
          if (profile.type == ProfileType.url)
            IconButtonData(
              glyph: AppGlyphs.sync,
              tooltip: appLocalizations.sync,
              isLoading: isUpdating,
              onPressed: () => syncProfile(ref, profile),
            ),
        ],
        confirmationAction: applyAction,
        body: DetailTabs(
          tabs: [
            (appLocalizations.extend, (_) => ExtendContent(key: _extendKey)),
            if (hasProviders)
              (appLocalizations.providers, (_) => const _ProvidersTab()),
          ],
        ),
      ),
    );
  }
}

class _ProvidersTab extends ConsumerWidget {
  const _ProvidersTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final providers = ref.watch(providersProvider);
    bool isProxy(ExternalProvider provider) =>
        provider.kind == ProviderKind.proxy;
    final groups = [
      (appLocalizations.proxyProviders, providers.where(isProxy).toList()),
      (appLocalizations.ruleProviders, providers.whereNot(isProxy).toList()),
    ];
    return CustomScrollView(
      slivers: [
        SliverSections(
          bottom: 16,
          slivers: [
            for (final (title, providers) in groups)
              if (providers.isNotEmpty)
                ExternalProvidersSliver(
                  key: ValueKey(title),
                  title: title,
                  providers: providers,
                ),
          ],
        ),
      ],
    );
  }
}
