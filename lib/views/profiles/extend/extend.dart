import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/views/profiles/apply_scope.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'added_rules.dart';
import 'landings.dart';
import 'script.dart';

class ExtendView extends StatelessWidget {
  final int profileId;

  const ExtendView({super.key, required this.profileId});

  @override
  Widget build(BuildContext context) {
    return ApplyScope(
      profileId: profileId,
      builder: (context, applyAction) => Scaffold(
        title: context.appLocalizations.extend,
        confirmationAction: applyAction,
        body: const ExtendContent(),
      ),
    );
  }
}

/// The extension of the profile of the [ApplyScope] around it.
class ExtendContent extends ConsumerWidget {
  const ExtendContent({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileId = ProfileIdProvider.of(context)!.profileId;
    final hasScripts = ref.watch(
      scriptsProvider.select((state) => state.value?.isNotEmpty),
    );
    final hasGlobalRules = ref.watch(
      globalRulesProvider.select((state) => state.value?.isNotEmpty),
    );
    final hasOwn =
        ref.watch(
          profileRulesProvider(profileId).select((state) => state.hasValue),
        ) &&
        ref.watch(
          profileDisabledRuleIdsProvider(
            profileId,
          ).select((state) => state.hasValue),
        );
    return NullStatusSwitcher(
      isLoading: !hasOwn || hasScripts == null || hasGlobalRules == null,
      child: ScrollConfiguration(
        behavior: const ShowBarScrollBehavior(),
        child: CustomScrollView(
          slivers: [
            SliverSections(
              padded: false,
              bottom: 16,
              slivers: [
                if (hasScripts ?? false) const ScriptContent(),
                if (watchExits(ref, profileId).isNotEmpty)
                  SliverPadding(
                    padding: context.listInsets.page(),
                    sliver: SliverToBoxAdapter(child: ExitsSection(profileId)),
                  ),
                SliverPadding(
                  padding: context.listInsets.page(),
                  sliver: SliverToBoxAdapter(
                    child: generateGroup([LandingsRow(profileId)]),
                  ),
                ),
                // Keyed, for a section that comes or goes above it leaves its state.
                const AddedRulesContent(key: ValueKey('addedRules')),
                if (hasGlobalRules ?? false) const GlobalRulesContent(),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
