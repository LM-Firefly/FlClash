import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show DynamicLibrary;
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:fl_clash/host/run_labels.dart';
import 'package:fl_clash/models/custom_profile_import.dart';
import 'package:fl_clash/models/custom_proxy_names.dart';
import 'package:fl_clash/providers/app_data.dart';
import 'package:fl_clash/common/boot_guard.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/installed_apps.dart';
import 'package:fl_clash/common/mitm_module_file.dart';
import 'package:fl_clash/core/api/channels/ffi_channel.dart';
import 'package:fl_clash/core/api/core_client.dart' show WatchFrame;
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/host/app_host.dart';
import 'package:fl_clash/host/app_update.dart';
import 'package:fl_clash/host/generated/host_api.dart'
    show
        DelayTestBatch,
        DelayTestChange,
        DelayTestChangeCleared,
        DelayTestChangeDone,
        DelayTestChangeQueued,
        DelayTestChangeRunning,
        DelayTestChangeSettled,
        HostApi,
        RowRun,
        delaysWatch;
import 'package:fl_clash/host/here.dart';
import 'package:fl_clash/host/host_channel.dart' show exitHost, isHostLost;
import 'package:fl_clash/host/run.dart';
import 'package:fl_clash/host/service.dart';
import 'package:fl_clash/common/staged_file.dart';
import 'package:fl_clash/host/state_queries.dart';
import 'package:fl_clash/host/state_rows.dart';
import 'package:fl_clash/host/web_dav.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/mitm.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/run_host/run_host.dart';
import 'package:fl_clash/providers/run_host/run_ticker.dart';
import 'package:fl_clash/providers/run_host/tunnel_run.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart' show compute, listEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' show basenameWithoutExtension;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:system/system.dart';

export 'package:fl_clash/providers/run_host/run_host.dart'
    show TunnelRestartTarget;

part 'actions/common.dart';
part 'actions/setup.dart';
part 'actions/run_clock.dart';
part 'actions/backup.dart';
part 'actions/core.dart';
part 'actions/system.dart';
part 'actions/store.dart';
part 'actions/theme.dart';
part 'actions/proxies.dart';
part 'actions/profiles.dart';
part 'actions/scripts.dart';
part 'actions/mitm_modules.dart';
part 'actions/clash_providers.dart';
part 'actions/icon_sets.dart';
part 'actions/geo_resource.dart';
part 'actions/resources.dart';
part 'actions/update.dart';
part 'actions/updating.dart';
part 'actions/usage.dart';
part 'generated/action.g.dart';
