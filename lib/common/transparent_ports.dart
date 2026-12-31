import 'dart:io';

typedef TransparentPorts = ({bool redir, bool tproxy});

/// redir needs the original-destination lookup, tproxy IP_TRANSPARENT.
TransparentPorts transparentPortsOf(String os) => switch (os) {
  'linux' || 'android' => (redir: true, tproxy: true),
  'macos' => (redir: true, tproxy: false),
  _ => (redir: false, tproxy: false),
};

final transparentPorts = transparentPortsOf(Platform.operatingSystem);
