import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'custom_proxy_edit.dart';

/// The app's proxies the config of a custom profile declares.
class CustomProfileProxiesView extends ConsumerStatefulWidget {
  final int profileId;

  const CustomProfileProxiesView(this.profileId, {super.key});

  @override
  ConsumerState<CustomProfileProxiesView> createState() =>
      _CustomProfileProxiesViewState();
}

class _CustomProfileProxiesViewState
    extends ConsumerState<CustomProfileProxiesView> {
  final _searchTexts = Expando<String>();
  var _query = SearchQuery('');

  void _handleSearch(String query) {
    setState(() {
      _query = SearchQuery(query);
    });
  }

  void _update(List<int> Function(List<int> ids) apply) {
    ref
        .read(profilesProvider.notifier)
        .updateProfile(
          widget.profileId,
          (profile) => profile.copyWith(
            overrides: profile.overrides.copyWith(
              profileProxies: apply(profile.overrides.profileProxies),
            ),
          ),
        );
  }

  void _handleRemove(int id) {
    _update((ids) => [...ids.where((other) => other != id)]);
  }

  void _handleAdd() {
    final data = ref.read(customProfileDataProvider(widget.profileId));
    final all = ref.read(customProxiesProvider).value;
    if (data == null || all == null) {
      return;
    }
    final appLocalizations = context.appLocalizations;
    showNestedSheet<void>(
      context,
      builder: (_) => SelectionSheet<CustomProxy>(
        title: appLocalizations.addCustomProxy,
        sections: [
          SelectionSection(
            items: [
              for (final proxy in all)
                if (!data.namedProxies.contains(proxy.name)) proxy,
            ],
            subtitleBuilder: (_, proxy) => proxy.type,
          ),
        ],
        labelBuilder: (proxy) => proxy.name,
        selectedOf: (_) => null,
        removeOnSelect: true,
        emptyLabel: all.isEmpty
            ? appLocalizations.appProxiesEmpty
            : appLocalizations.noData,
        onSelected: (proxy) => _update((ids) => [...ids, proxy.id]),
      ),
    );
  }

  void _handleEdit(CustomProxy proxy) {
    showNestedFormSheet<CustomProxy>(
      context: context,
      profileId: null,
      overrides: [customProxyProvider.overrideWithBuild((_, _) => proxy)],
      currentOf: (ref) => ref.read(customProxyProvider),
      formBuilder: (_) => const EditCustomProxyView(),
    );
  }

  Widget _buildItem(CustomProxy proxy, {required bool isUsed}) {
    return DecorationListItem(
      contentPadding: EdgeInsetsDirectional.only(
        start: context.listInsets.leading,
        end: context.listInsets.leading,
      ),
      leading: EntryButton.remove(
        onPressed: isUsed ? null : () => _handleRemove(proxy.id),
      ),
      title: EmojiText(
        proxy.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(proxy.type, maxLines: 1, overflow: TextOverflow.ellipsis),
      onPressed: () => _handleEdit(proxy),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final data = ref.watch(customProfileDataProvider(widget.profileId));
    final proxies = ref.watch(customNamedProxiesProvider(widget.profileId));
    final used = data?.usedProxies ?? const <String>{};
    final visible = (proxies ?? const <CustomProxy>[])
        .whereMatches(
          _query,
          (proxy) => proxy.searchFields,
          texts: _searchTexts,
        )
        .toList();
    return Scaffold(
      title: appLocalizations.proxies,
      searchState: AppBarSearchState(onSearch: _handleSearch),
      primaryAction: IconButtonData(
        glyph: AppGlyphs.addCircle,
        tooltip: appLocalizations.add,
        onPressed: _handleAdd,
      ),
      body: NullStatusSwitcher(
        isLoading: proxies == null,
        isEmpty: visible.isEmpty,
        isSearching: _query.isNotEmpty,
        nullStatus: NullStatus(
          label: appLocalizations.nullTip(appLocalizations.proxies),
          illustration: NullStatusIllustration.proxies,
          action: TonalButton(
            size: TonalButtonSize.bar,
            glyph: AppGlyphs.addCircle,
            label: appLocalizations.add,
            onPressed: _handleAdd,
          ),
        ),
        child: Builder(
          builder: (context) => CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  context.contentTopPadding,
                  16,
                  16 + context.bottomInset,
                ),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    SliverPrismList(
                      itemCount: visible.length,
                      itemBuilder: (_, index) {
                        final proxy = visible[index];
                        return ItemPositionProvider(
                          key: ValueKey(proxy.id),
                          position: ItemPosition.get(index, visible.length),
                          child: _buildItem(
                            proxy,
                            isUsed: used.contains(proxy.name),
                          ),
                        );
                      },
                    ),
                    SliverToBoxAdapter(
                      child: ListFooter(
                        text: appLocalizations.profileProxiesSharedTip,
                        last: true,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
