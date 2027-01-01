import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/custom/custom.dart';
import 'package:fl_clash/views/profiles/edit.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

class _HeldProfiles extends TestProfiles {
  final Future<void> answered;

  _HeldProfiles(super.initial, this.answered);

  @override
  Future<void> rename(int id, String label) async {
    await answered;
    await super.rename(id, label);
  }
}

class _Rules extends ProfileRules {
  @override
  Stream<List<Rule>> build(int profileId) => Stream.value(const []);
}

class _Groups extends ProxyGroups {
  @override
  Stream<List<ProxyGroup>> build(int profileId) => Stream.value(const [
    ProxyGroup(id: 1, name: 'Proxy', type: GroupType.Selector),
  ]);
}

class _Proxies extends CustomProxies {
  @override
  Stream<List<CustomProxy>> build() => Stream.value(const []);
}

class _Setup extends SetupAction {
  @override
  void autoApplyEdits() {}
}

void main() {
  testWidgets('a new custom profile is left only once its name shows', (
    tester,
  ) async {
    final profile = Profile.custom(label: 'Unnamed');
    final answer = Completer<void>();
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(
          () => _HeldProfiles([profile], answer.future),
        ),
        profileRulesProvider.overrideWith2((_) => _Rules()),
        proxyGroupsProvider.overrideWith2((_) => _Groups()),
        customProfileDataProvider.overrideWith(
          (_, _) => const CustomProfileData(proxyGroups: [], ruleTargets: {}),
        ),
        setupActionProvider.overrideWith(_Setup.new),
        customProxiesProvider.overrideWith(_Proxies.new),
        customProxyCoreErrorsProvider.overrideWith((_) async => const {}),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container
        .read(viewSizeProvider.notifier)
        .update((_) => const Size(1400, 1000));
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: SizedBox()),
      ),
    );
    final navigator = globalState.navigatorKey.currentState!;
    unawaited(
      BaseNavigator.push(
        navigator.context,
        CustomProfileView(profileId: profile.id, isNew: true),
      ),
    );
    await tester.pumpAndSettle();

    unawaited(navigator.maybePop());
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(InputDialog),
        matching: find.byType(EditableText),
      ),
      'Mine',
    );
    await tester.tap(find.text(currentAppLocalizations.submit));
    await tester.pumpAndSettle();
    expect(find.byType(CustomProfileView), findsOneWidget);
    expect(container.read(profilesProvider).single.label, 'Unnamed');

    answer.complete();
    await tester.pumpAndSettle();
    expect(find.byType(CustomProfileView), findsNothing);
    expect(container.read(profilesProvider).single.label, 'Mine');
  });

  testWidgets('a new name leaves what changed behind the dialog, and brings '
      'back no profile that is gone', (tester) async {
    final other = Profile.custom(label: 'other');
    final mine = Profile.custom(label: 'mine');
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles([other, mine])),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    late BuildContext context;
    late WidgetRef ref;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          child: Consumer(
            builder: (itsContext, itsRef, _) {
              (context, ref) = (itsContext, itsRef);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    final profiles = container.read(profilesProvider.notifier) as TestProfiles;

    Future<void> rename(
      Profile profile,
      String label, {
      required List<Profile> meanwhile,
    }) async {
      unawaited(renameProfile(context, ref, profile));
      await tester.pumpAndSettle();
      profiles.replace(meanwhile);
      await tester.enterText(find.byType(EditableText), label);
      await tester.tap(find.text(currentAppLocalizations.submit));
      await tester.pumpAndSettle();
    }

    final changed = mine.copyWith(scriptId: 7);
    await rename(mine, 'ours', meanwhile: [other, changed]);
    expect(container.read(profilesProvider), [
      other,
      changed.copyWith(label: 'ours'),
    ]);

    await rename(changed, 'gone', meanwhile: [other]);
    expect(container.read(profilesProvider), [other]);
  });
}
