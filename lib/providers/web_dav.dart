import 'package:collection/collection.dart';
import 'package:fl_clash/host/web_dav.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'config.dart';

part 'generated/web_dav.g.dart';

@Riverpod(keepAlive: true)
class WebDav extends _$WebDav {
  @override
  WebDavStatus build() => followTopic(
    ref,
    webDavTopic,
    usual: WebDavStatus.initial,
    show: (status) => state = status,
  );
}

/// Apart from [WebDav], which changes with every step of an upload.
@Riverpod(keepAlive: true)
class WebDavFiles extends _$WebDavFiles {
  @override
  List<BackupFile>? build() =>
      ref.watch(webDavProvider.select((status) => status.files));

  @override
  bool updateShouldNotify(List<BackupFile>? previous, List<BackupFile>? next) =>
      !const ListEquality<BackupFile>().equals(previous, next);
}
