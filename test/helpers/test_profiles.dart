import 'dart:io';

import 'package:fl_clash/common/path.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:path/path.dart' show join;

/// For a page that reads the profiles in a test that opens no host.
final noProfiles = profilesProvider.overrideWith(TestProfiles.new);

class TestProfiles extends Profiles {
  final List<Profile> initial;

  TestProfiles([this.initial = const []]);

  @override
  List<Profile> build() => initial;

  @override
  Future<void> put(Profile profile) async {
    final next = List<Profile>.from(state);
    final index = next.indexWhere((item) => item.id == profile.id);
    if (index == -1) {
      next.add(profile);
    } else {
      next[index] = profile;
    }
    state = next;
  }

  @override
  Future<void> rename(int id, String label) async =>
      updateProfile(id, (profile) => profile.copyWith(label: label));

  @override
  Future<bool> save(Profile profile, {String? file}) async {
    if (file != null) {
      final target = File(await appPath.getProfilePath('${profile.id}'));
      target.parent.createSync(recursive: true);
      File(join(await appPath.homeDirPath, file)).renameSync(target.path);
    }
    await put(profile);
    return true;
  }

  @override
  Future<void> del(int id) async {
    state = state.where((profile) => profile.id != id).toList();
    final file = File(await appPath.getProfilePath('$id'));
    if (file.existsSync()) file.deleteSync();
  }

  @override
  void reorder(List<Profile> profiles) {
    state = List.of(profiles);
  }

  @override
  void updateProfile(int profileId, Profile Function(Profile profile) builder) {
    final index = state.indexWhere((item) => item.id == profileId);
    if (index == -1) return;
    final next = List<Profile>.from(state);
    next[index] = builder(state[index]);
    state = next;
  }

  @override
  Future<void> delScript(int id) async {
    await host.client.tell('scripts.delete', {'id': id});
    state = [
      for (final profile in state)
        profile.scriptId == id ? profile.copyWith(scriptId: null) : profile,
    ];
  }

  void replace(List<Profile> profiles) {
    state = profiles;
  }
}
