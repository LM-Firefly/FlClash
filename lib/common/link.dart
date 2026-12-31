import 'dart:async';

import 'package:bridge/link.dart';
import 'package:flutter/foundation.dart';
import 'package:system/system.dart';

import 'mitm_module_file.dart';
import 'string.dart';
import 'system.dart';

/// `SCHEMES` in `services/host/src/desktop/links/mod.rs`.
const protocolSchemes = ['clash', 'clashmeta', 'flclash'];

String? profileUrlFromQrCodes(Iterable<String?> values) {
  for (final value in values) {
    final text = value?.trim();
    if (text == null || text.isEmpty) {
      continue;
    }
    if (text.isUrl || text.isShareLink) {
      return text;
    }
    final uri = Uri.tryParse(text);
    if (uri == null || !protocolSchemes.contains(uri.scheme)) {
      continue;
    }
    final url = _installConfigUrl(uri);
    if (url != null) {
      return url;
    }
  }
  return null;
}

final _linkControlChars = RegExp(r'[\x00-\x1F\x7F\u202A-\u202E\u2066-\u2069]');

String? _installConfigUrl(Uri uri) {
  if (uri.host != 'install-config') {
    return null;
  }
  final url = uri.queryParameters['url']?.trim();
  if (url == null ||
      url.isEmpty ||
      _linkControlChars.hasMatch(url) ||
      !(url.isUrl || url.isShareLink)) {
    return null;
  }
  return url;
}

class LinkManager {
  static LinkManager? _instance;
  StreamSubscription? subscription;

  LinkManager._internal();

  @visibleForTesting
  Stream<Uri> Function() uriLinkStream = () => switch (system.hostKind) {
    HostKind.android || HostKind.tunnelExtension => openedLinks(),
    HostKind.desktop => desktopLinks(),
  };

  Future<void> initAppLinksListen(
    Function(String url) installConfigCallBack,
    Function(String url) installModuleCallBack,
  ) async {
    destroy();
    subscription = uriLinkStream().listen((uri) {
      _handle(uri, installConfigCallBack, installModuleCallBack);
    });
  }

  void _handle(
    Uri uri,
    Function(String url) installConfigCallBack,
    Function(String url) installModuleCallBack,
  ) {
    if (!protocolSchemes.contains(uri.scheme)) {
      return;
    }

    final url = _installConfigUrl(uri);
    if (url != null) {
      installConfigCallBack(url);
      return;
    }
    final moduleUrl = mitmModuleUrls('$uri').firstOrNull;
    if (moduleUrl != null) {
      installModuleCallBack(moduleUrl);
    }
  }

  void destroy() {
    if (subscription != null) {
      subscription?.cancel();
      subscription = null;
    }
  }

  factory LinkManager() {
    _instance ??= LinkManager._internal();
    return _instance!;
  }
}

final linkManager = LinkManager();
