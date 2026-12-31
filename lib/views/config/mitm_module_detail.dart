import 'package:collection/collection.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/mitm_module_file.dart';
import 'package:fl_clash/common/mitm_network.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/features.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/profiles/extend/added_rules.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'mitm_module_about.dart';
import 'mitm_module_actions.dart';
import 'mitm_module_files.dart';
import 'mitm_module_rules.dart';

/// From this width on the page sets what the user changes beside what the
/// module does.
const _twoColumnWidth = 840.0;
const _sideColumnWidth = 360.0;
const _columnGap = 24.0;

String? _descriptionOf(String? text) {
  final trimmed = text?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

MitmModule? _moduleOf(WidgetRef ref, int id) => ref.watch(
  mitmModulesProvider.select(
    (state) => state.value?.firstWhereOrNull((item) => item.id == id),
  ),
);

class MitmModuleView extends ConsumerStatefulWidget {
  const MitmModuleView({super.key, required this.id});

  final int id;

  @override
  ConsumerState<MitmModuleView> createState() => _MitmModuleViewState();
}

class _MitmModuleViewState extends ConsumerState<MitmModuleView> {
  final _nameKey = GlobalKey();
  final _titleShown = ValueNotifier(false);

  @override
  void dispose() {
    _titleShown.dispose();
    super.dispose();
  }

  /// Ends once the page is gone, so that it never shows a missing module.
  Future<void> _leave() async {
    if (!mounted) {
      return;
    }
    final left = ModalRoute.of(context)!.completed;
    Navigator.of(context).pop();
    await left;
  }

  // Layout may start or end a scroll, and sizes cannot be read during it.
  bool _syncTitle(ScrollUpdateNotification notification, double top) {
    final name = _nameKey.currentContext?.findRenderObject();
    if (notification.depth == 0 && name is RenderBox && name.hasSize) {
      final start = RenderAbstractViewport.of(name).getOffsetToReveal(name, 0);
      _titleShown.value =
          notification.metrics.pixels + top > start.offset + name.size.height;
    }
    return false;
  }

  Future<void> _attach(MitmModule module) async {
    final action = ref.read(mitmModulesActionProvider.notifier);
    final file = await globalState.safeRun(picker.pickerFile);
    if (file == null) {
      return;
    }
    await globalState.loadingRun(
      () async => action.attach(module, file.name, await file.readAsBytes()),
      title: currentAppLocalizations.mitmAddLocalFile,
      tag: LoadingTag.mitm,
    );
  }

  Future<void> _detach(MitmModule module, String name) async {
    final appLocalizations = currentAppLocalizations;
    final action = ref.read(mitmModulesActionProvider.notifier);
    final confirmed = await dialogs.confirmDelete(
      appLocalizations.deleteTip(name),
    );
    if (confirmed) {
      await action.detach(module, name);
    }
  }

  Widget _attachments(MitmModule module) {
    final appLocalizations = context.appLocalizations;
    return SliverToBoxAdapter(
      child: generateSection(
        title: appLocalizations.mitmAttachments,
        items: [
          for (final name in mitmAttachments(module).keys)
            ContextMenuRegion(
              menuItems: [
                PopupMenuItem(
                  danger: true,
                  glyph: AppGlyphs.delete,
                  label: appLocalizations.delete,
                  onPressed: () => _detach(module, name),
                ),
              ],
              child: ListItem(
                leading: const GlyphIcon(AppGlyphs.link),
                title: Text(name),
              ),
            ),
          ListItem(
            leading: const GlyphIcon(AppGlyphs.add),
            title: Text(appLocalizations.mitmAddLocalFile),
            onTap: () => _attach(module),
          ),
        ],
        footer: appLocalizations.mitmAttachmentsDesc,
      ),
    );
  }

  Widget _argumentItem(MitmModule module, MitmModuleArgumentView argument) {
    final title = argument.label ?? argument.name;
    final value = module.arguments[argument.name] ?? argument.defaultValue;
    final description = _descriptionOf(argument.desc);
    final opensWhole = argument.type == MitmArgumentType.text;
    final subtitle = description == null
        ? null
        : Text(
            description,
            style: context.listCaptionStyle,
            maxLines: opensWhole ? 3 : null,
            overflow: opensWhole ? TextOverflow.ellipsis : null,
          );
    Future<void> save(String next) async {
      final action = ref.read(mitmModulesActionProvider.notifier);
      final changed = await globalState.safeRun(
        () => action.setArguments(module, {
          ...module.arguments,
          argument.name: next,
        }),
        title: module.name,
        silence: false,
      );
      if (ref.context.mounted) {
        await offerMitmModule(ref, changed);
      }
    }

    return switch (argument.type) {
      MitmArgumentType.switcher => ListItem.toggle(
        title: Text(title),
        subtitle: subtitle,
        value: value == 'true',
        onChanged: (next) => save(next.toString()),
      ),
      MitmArgumentType.select => ListItem.options(
        title: Text(title),
        subtitle: subtitle,
        options: argument.options.contains(value)
            ? argument.options
            : [value, ...argument.options],
        value: value,
        textBuilder: (option) => option,
        onChanged: save,
      ),
      MitmArgumentType.text => ListItem.input(
        title: Text(title),
        subtitle: subtitle,
        trailing: value.isEmpty
            ? null
            : ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: ListItem.valueMaxWidth,
                ),
                child: Text(
                  value,
                  style: context.listValueStyle,
                  textAlign: TextAlign.end,
                ),
              ),
        dialogTitle: title,
        dialogDescription: description,
        value: value,
        keyboardType: TextInputType.url,
        onChanged: (next) {
          if (next != null) {
            save(next);
          }
        },
      ),
    };
  }

  Widget _networkItem(MitmNetworkChangeState state) {
    final appLocalizations = context.appLocalizations;
    return ListItem(
      leading: GlyphIcon(switch (state.change.key) {
        MitmNetworkKey.routeAddress ||
        MitmNetworkKey.routeExcludeAddress ||
        MitmNetworkKey.bypassDomain => AppGlyphs.split,
        _ => AppGlyphs.dns,
      }),
      title: Text(mitmNetworkChangeTitle(appLocalizations, state.change)),
      subtitle: Text(
        [
          mitmNetworkChangeValue(appLocalizations, state.change),
          if (state.replacedBy case final module?)
            appLocalizations.mitmChangeReplacedBy(module)
          else if (state.overridesYours)
            appLocalizations.mitmChangeOverridesYours,
        ].join('\n'),
      ),
    );
  }

  Widget _head(
    MitmModule module,
    MitmModuleDetails? content, {
    required bool isUpdating,
  }) => SliverToBoxAdapter(
    child: Column(
      children: [
        MitmModuleHeader(
          module: module,
          content: content,
          unread: isUpdating ? null : mitmUnreadReason(ref, module),
          nameKey: _nameKey,
        ),
        generateGroup([
          ListItem.toggle(
            title: Text(context.appLocalizations.enabled),
            value: module.enabled,
            onChanged: (value) => setMitmModuleEnabled(ref, module, value),
          ),
        ]),
      ],
    ),
  );

  Widget _origin(
    MitmModule module,
    MitmModuleDetails? content, {
    required bool isUpdating,
  }) => SliverToBoxAdapter(
    child: generateSection(
      title: context.appLocalizations.source,
      items: [
        if (content?.read.ignored case final ignored? when ignored.isNotEmpty)
          MitmModuleIgnoredItem(ignored),
        MitmModuleOriginItem(module: module, isUpdating: isUpdating),
      ],
    ),
  );

  /// What the user sets on the module.
  List<Widget> _settings(MitmModule module, MitmModuleDetails content) => [
    if (content.read.arguments.isNotEmpty)
      _deferred(
        'arguments',
        generateSliverSection(
          title: context.appLocalizations.arguments,
          items: content.read.arguments,
          itemBuilder: (argument) => _argumentItem(module, argument),
          footer: _descriptionOf(content.read.meta.argumentsDesc),
        ),
      ),
    if (content.read.namedPolicies.isNotEmpty)
      _deferred(
        'exits',
        SliverToBoxAdapter(
          child: ExitsSection.module(
            ref.watch(currentProfileIdProvider),
            policies: content.read.namedPolicies,
          ),
        ),
      ),
  ];

  /// What the module does.
  List<Widget> _effects(
    MitmModule module,
    MitmModuleDetails? content,
    MitmModuleStatus? status,
  ) {
    final appLocalizations = context.appLocalizations;
    final networkChanges =
        ref.watch(mitmModuleNetworkChangesProvider(widget.id)).value ??
        const [];
    final resources = status?.resources ?? const <MitmModuleResourceStatus>[];
    return [
      if (content != null && content.hasRules)
        _deferred(
          'rules',
          SliverToBoxAdapter(
            child: MitmModuleRulesSection(
              content: content,
              refusedRules: status?.refusedRules ?? const [],
            ),
          ),
        ),
      if (content != null && content.linesOf(MitmList.script).isNotEmpty)
        _deferred(
          'scripts',
          SliverToBoxAdapter(
            child: MitmModuleScriptsSection(
              content: content,
              canRun: module.enabled,
            ),
          ),
        ),
      if (networkChanges.isNotEmpty)
        _deferred(
          'network',
          generateSliverSection(
            title: appLocalizations.mitmNetworkChanges,
            items: networkChanges,
            itemBuilder: _networkItem,
            footer: appLocalizations.mitmNetworkRisk,
          ),
        ),
      if (resources.isNotEmpty)
        _deferred(
          'files',
          mitmModuleFilesSection(context, ref, module, resources),
        ),
    ];
  }

  Widget _deferred(String key, Widget section) =>
      NextFrame.sliver(key: ValueKey(key), child: section);

  Widget _columns(List<Widget> side, List<Widget> main) => SliverPadding(
    padding: EdgeInsets.symmetric(horizontal: context.listInsets.margin),
    sliver: SliverCrossAxisGroup(
      slivers: [
        SliverConstrainedCrossAxis(
          maxExtent: _sideColumnWidth,
          sliver: SliverSections(padded: false, bottom: 16, slivers: side),
        ),
        const SliverConstrainedCrossAxis(
          maxExtent: _columnGap,
          sliver: SliverToBoxAdapter(),
        ),
        SliverCrossAxisExpanded(
          flex: 1,
          sliver: SliverSections(padded: false, bottom: 16, slivers: main),
        ),
      ],
    ),
  );

  Widget _body(MitmModule module, {required bool isUpdating}) {
    final content = ref.watch(mitmModuleContentProvider(widget.id)).value;
    final status = ref.watch(mitmModuleStatusProvider).value?['${widget.id}'];
    final head = _head(module, content, isUpdating: isUpdating);
    final settings = [if (content != null) ..._settings(module, content)];
    final effects = _effects(module, content, status);
    final origin = [
      if (!module.isRemote) _deferred('attachments', _attachments(module)),
      _deferred('origin', _origin(module, content, isUpdating: isUpdating)),
    ];
    return WidthBuilder(
      builder: (context, width) =>
          NotificationListener<ScrollUpdateNotification>(
            onNotification: (notification) =>
                _syncTitle(notification, context.contentTopPadding),
            child: ArrivalCacheExtentBuilder(
              builder: (cacheExtent) => CustomScrollView(
                scrollCacheExtent: cacheExtent,
                slivers: [
                  if (width < _twoColumnWidth)
                    SliverSections(
                      bottom: 16,
                      slivers: [head, ...settings, ...effects, ...origin],
                    )
                  else
                    _columns([head, ...settings, ...origin], effects),
                ],
              ),
            ),
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final module = _moduleOf(ref, widget.id);
    final isUpdating =
        module != null && ref.watch(isUpdatingProvider(module.updatingKey));
    final isLoading = ref.watch(
      mitmModuleContentProvider(
        widget.id,
      ).select((details) => details.isLoading && !details.hasValue),
    );
    return Scaffold(
      titleWidget: module == null
          ? Text(appLocalizations.mitmModule)
          : _ScrolledTitle(shown: _titleShown, name: module.name),
      isLoading: isUpdating,
      menuItems: [
        if (module != null)
          ...mitmModuleMenuItems(
            context,
            ref,
            module,
            isUpdating: isUpdating,
            leave: _leave,
          ),
      ],
      body: NullStatusSwitcher(
        isLoading: module == null || isLoading,
        child: module == null
            ? const SizedBox()
            : _body(module, isUpdating: isUpdating),
      ),
    );
  }
}

/// The module's name once its header has scrolled under the bar.
class _ScrolledTitle extends StatelessWidget {
  const _ScrolledTitle({required this.shown, required this.name});

  final ValueNotifier<bool> shown;
  final String name;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: shown,
    builder: (context, shown, child) => AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: context.motionDuration(commonDuration),
      child: child,
    ),
    child: Text(name),
  );
}
