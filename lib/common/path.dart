import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/constant.dart';
import 'package:fl_clash/common/datetime.dart';
import 'package:fl_clash/common/future.dart';
import 'package:fl_clash/common/portable.dart';
import 'package:fl_clash/common/snowflake.dart';
import 'package:fl_clash/common/system.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';

class AppPath {
  static AppPath? _instance;
  late ResolveOnce<Directory> _dataDir;
  late ResolveOnce<Directory> _homeDir;
  late ResolveOnce<Directory?> _downloadDir;
  late ResolveOnce<Directory> _tempDir;
  late ResolveOnce<Directory> _cacheDir;

  @visibleForTesting
  static Future<Directory> Function() supportDirectory =
      resolveSupportDirectory;

  /// Portable mode is read from a marker file beside the executable, not from preferences, so the data root is known before any store opens.
  static Future<Directory> resolveSupportDirectory() {
    return portableMode.supportDirectory();
  }

  /// The Core's home: a Core in a VPN extension reads it too, and nothing else.
  static Future<Directory> Function() homeDirectory = () =>
      switch (system.hostKind) {
        HostKind.android || HostKind.desktop => supportDirectory(),
        HostKind.tunnelExtension => unsupportedOnHost('The Core home'),
      };

  @visibleForTesting
  static Future<Directory> Function() temporaryDirectory =
      getTemporaryDirectory;

  @visibleForTesting
  static Future<Directory> Function() cacheDirectory =
      getApplicationCacheDirectory;

  @visibleForTesting
  static Future<Directory?> Function() downloadDirectory =
      getDownloadsDirectory;

  AppPath._internal() {
    _bind();
  }

  @visibleForTesting
  Future<void> rebind() async {
    _bind();
    await Future.wait([
      _dataDir.value,
      _homeDir.value,
      _downloadDir.value,
      _tempDir.value,
      _cacheDir.value,
    ]);
  }

  void _bind() {
    _dataDir = ResolveOnce(supportDirectory);
    _homeDir = ResolveOnce(homeDirectory);
    _downloadDir = ResolveOnce(downloadDirectory);
    _tempDir = ResolveOnce(temporaryDirectory);
    _cacheDir = ResolveOnce(cacheDirectory);
  }

  bool get isAsked =>
      _dataDir.isAsked ||
      _homeDir.isAsked ||
      _tempDir.isAsked ||
      _cacheDir.isAsked;

  /// Leaves the system's own directories alone, except for downloads.
  void keepIn({required String data, required String cache}) {
    final temp = join(data, coreTempDirectoryName);
    supportDirectory = () async => Directory(data);
    temporaryDirectory = () async => Directory(temp);
    cacheDirectory = () async => Directory(cache);
    _bind();
  }

  factory AppPath() {
    _instance ??= AppPath._internal();
    return _instance!;
  }

  String get executableDirPath {
    final currentExecutablePath = Platform.resolvedExecutable;
    return dirname(currentExecutablePath);
  }

  Future<String> get downloadDirPath async {
    final directory = await _downloadDir.value;
    return directory?.path ?? await dataDirPath;
  }

  Future<String> get homeDirPath async => (await _homeDir.value).path;

  Future<String> get dataDirPath async => (await _dataDir.value).path;

  Future<String> get cacheDirPath async => (await _cacheDir.value).path;

  Future<String> get tempDirPath async => (await _tempDir.value).path;

  Future<String> get tempFilePath async {
    return join(await tempDirPath, 'temp$uniqueId');
  }

  /// A file the Core is asked to read: an elevated Core reads only inside its
  /// home directory, so it cannot sit in the system temporary directory.
  Future<String> get coreTempFilePath async {
    return join(await homeDirPath, coreTempDirectoryName, 'temp$uniqueId');
  }

  Future<String> get profilesPath async {
    return join(await homeDirPath, profilesDirectoryName);
  }

  Future<String> getProfilePath(String fileName) async {
    return join(await profilesPath, '$fileName.yaml');
  }


  Future<String> get scriptsDirPath async {
    final path = await homeDirPath;
    return join(path, 'scripts');
  }

  Future<String> getScriptPath(String fileName) async {
    return scriptPathIn(await scriptsDirPath, fileName);
  }

  static String scriptPathIn(String scriptsDir, String fileName) {
    return join(scriptsDir, '$fileName.js');
  }

  Future<String> get mitmModulesDirPath async {
    return join(await homeDirPath, mitmDirectoryName, mitmModulesDirectoryName);
  }

  Future<String> get providerCacheRootPath async {
    final directory = await homeDirPath;
    return join(directory, providersDirectoryName);
  }

  Future<String> get ruleProviderCacheDirPath async {
    return join(await providerCacheRootPath, rulesProviderDirectoryName);
  }

  Future<String> getProviderCachePath(String fileName) async {
    return join(await ruleProviderCacheDirPath, fileName);
  }
}

final appPath = AppPath();

String getBackupFileName() {
  return '${appName}_backup_${DateTime.now().show}.zip';
}

String get logFileName {
  return '${appName}_${DateTime.now().show}.log';
}
