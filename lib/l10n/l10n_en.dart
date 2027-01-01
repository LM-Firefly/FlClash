// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'l10n.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get rule => 'Rule';

  @override
  String get rules => 'Rules';

  @override
  String get global => 'Global';

  @override
  String get direct => 'Direct';

  @override
  String get dashboard => 'Dashboard';

  @override
  String get proxies => 'Proxies';

  @override
  String get profile => 'Profile';

  @override
  String get profiles => 'Profiles';

  @override
  String get tools => 'Tools';

  @override
  String get logs => 'Logs';

  @override
  String get resources => 'Resources';

  @override
  String get usageDay => 'Day';

  @override
  String get usageWeek => 'Week';

  @override
  String get usageMonth => 'Month';

  @override
  String get usageToday => 'Today';

  @override
  String get usageYesterday => 'Yesterday';

  @override
  String get usageThisWeek => 'This week';

  @override
  String get usageLastWeek => 'Last week';

  @override
  String get usageThisMonth => 'This month';

  @override
  String get usageLastMonth => 'Last month';

  @override
  String get usagePrevious => 'Previous';

  @override
  String get usageNext => 'Next';

  @override
  String get usageProxy => 'Proxy';

  @override
  String get usageApps => 'Apps';

  @override
  String get usageDomains => 'Domains';

  @override
  String get usageNodes => 'Nodes';

  @override
  String usageAllDay(Object period) {
    return '$period, all day';
  }

  @override
  String usageProxyShare(Object percent) {
    return '$percent% proxied';
  }

  @override
  String usageLargestShown(Object count) {
    return 'Only the largest $count are shown';
  }

  @override
  String usageFirstShown(Object count) {
    return 'Only the first $count are shown';
  }

  @override
  String get usageRatio => 'Share';

  @override
  String get usageAllApps => 'All apps';

  @override
  String get usageAllDomains => 'All domains';

  @override
  String get usageAllNodes => 'All nodes';

  @override
  String get usageAppDetail => 'App details';

  @override
  String get usageDomainDetail => 'Domain details';

  @override
  String get usageNodeDetail => 'Node details';

  @override
  String get usageHosts => 'Hostnames';

  @override
  String usageShare(Object percent) {
    return '$percent% of total';
  }

  @override
  String get usageOff => 'Traffic statistics are off';

  @override
  String get usageOffNotice => 'New traffic isn\'t recorded';

  @override
  String get usageOffDesc =>
      'Turn on to record usage by domain, node and more. The data stays on this device.';

  @override
  String get usageNotRecording => 'Not recording';

  @override
  String get usageNoTraffic => 'No traffic yet';

  @override
  String get usageTodayNarrow => 'Now';

  @override
  String get trafficUsage => 'Traffic usage';

  @override
  String get usageRecentDesc => 'Usage over the last 7 days';

  @override
  String get networkSpeed => 'Network speed';

  @override
  String get outboundMode => 'Outbound mode';

  @override
  String get proxyGroupsAfterProfile => 'Add a profile to see them here';

  @override
  String get proxyGroupsNotInDirect => 'Not used in Direct mode';

  @override
  String get shownAfterStart => 'Start to see them here';

  @override
  String get readFailed => 'Couldn\'t read';

  @override
  String get serviceStatus => 'Service status';

  @override
  String get serviceRestricted => 'Access restricted';

  @override
  String get serviceAvailable => 'Available';

  @override
  String get serviceUnavailable => 'Unavailable';

  @override
  String get serviceFailed => 'Check failed';

  @override
  String get serviceDisallowedIsp => 'Disallowed ISP';

  @override
  String get serviceBlocked => 'Blocked';

  @override
  String get serviceUnsupportedRegion => 'Region not supported';

  @override
  String get serviceOriginalsOnly => 'Originals only';

  @override
  String get serviceComingSoon => 'Coming soon';

  @override
  String get servicePending => 'Not checked';

  @override
  String get serviceManage => 'Manage services';

  @override
  String get serviceCheckAll => 'Check all';

  @override
  String get upload => 'Upload';

  @override
  String get download => 'Download';

  @override
  String get usedTraffic => 'Used traffic';

  @override
  String get totalTraffic => 'Total traffic';

  @override
  String get expireTime => 'Expiration time';

  @override
  String get settings => 'Settings';

  @override
  String get language => 'Language';

  @override
  String get defaultText => 'Default';

  @override
  String get more => 'More';

  @override
  String get other => 'Other';

  @override
  String get about => 'About';

  @override
  String get en => 'English';

  @override
  String get es => 'Spanish';

  @override
  String get fr => 'French';

  @override
  String get ja => 'Japanese';

  @override
  String get ko => 'Korean';

  @override
  String get ru => 'Russian';

  @override
  String get zhCN => 'Simplified Chinese';

  @override
  String get theme => 'Theme';

  @override
  String get extend => 'Extend';

  @override
  String get runtimeConfig => 'Runtime config';

  @override
  String get allowLan => 'Allow LAN';

  @override
  String get tun => 'TUN';

  @override
  String get tailscale => 'Tailscale';

  @override
  String get minimizeOnExit => 'Minimize on exit';

  @override
  String get autoLaunch => 'Auto launch';

  @override
  String get silentLaunch => 'Silent launch';

  @override
  String get autoRun => 'Auto run';

  @override
  String get autoRunDesc => 'Auto run starts the proxy when the app opens.';

  @override
  String get logcat => 'Logcat';

  @override
  String get autoCheckUpdate => 'Auto check for updates';

  @override
  String get updateChannel => 'Update channel';

  @override
  String get updateChannelStable => 'Stable';

  @override
  String get updateChannelPre => 'Prerelease';

  @override
  String get checkCertificate => 'Verify TLS certificates';

  @override
  String get checkCertificateDesc =>
      'With TLS verification off, subscriptions and backups are open to man-in-the-middle attacks.';

  @override
  String get accessControl => 'Access control';

  @override
  String get edit => 'Edit';

  @override
  String get confirm => 'Confirm';

  @override
  String get update => 'Update';

  @override
  String get updatingProfiles => 'Updating profiles';

  @override
  String get add => 'Add';

  @override
  String get save => 'Save';

  @override
  String get delete => 'Delete';

  @override
  String get seconds => 'seconds';

  @override
  String get qrcode => 'QR code';

  @override
  String get qrcodeDesc => 'Scan a QR code to obtain a profile';

  @override
  String get url => 'URL';

  @override
  String get link => 'Link';

  @override
  String get file => 'File';

  @override
  String get name => 'Name';

  @override
  String get profileNameNullValidationDesc => 'Please enter the profile name';

  @override
  String get rename => 'Rename';

  @override
  String get profileUrlNullValidationDesc => 'Please enter the profile URL';

  @override
  String get profileUrlInvalidValidationDesc =>
      'Please enter a valid profile URL';

  @override
  String get autoUpdate => 'Auto update';

  @override
  String get autoUpdateInterval => 'Auto-update interval';

  @override
  String get profileAutoUpdateIntervalNullValidationDesc =>
      'Please enter the auto-update interval';

  @override
  String get profileAutoUpdateIntervalInvalidValidationDesc =>
      'Please enter a valid interval';

  @override
  String get themeMode => 'Theme mode';

  @override
  String get themeColor => 'Theme color';

  @override
  String get preview => 'Preview';

  @override
  String get auto => 'Auto';

  @override
  String get light => 'Light';

  @override
  String get dark => 'Dark';

  @override
  String get importFromLink => 'Import from link';

  @override
  String get localImportPermissionDenied =>
      'Accessing the local network needs the Nearby devices permission. Turn it on in the app\'s settings.';

  @override
  String get sendFromPhone => 'Send from phone';

  @override
  String get sendFromPhoneTip =>
      'Scan the code with your phone\'s camera and paste the link on the page that opens. Both devices need to be on the same network.';

  @override
  String get sendFromPhoneNoNetwork =>
      'This device is not connected to a local network';

  @override
  String get sendFromPhonePageTitle => 'Send a link to FlClash';

  @override
  String get sendFromPhonePageHint => 'Subscription link or proxy share link';

  @override
  String get send => 'Send';

  @override
  String get sendFromPhonePageSent =>
      'Sent. Confirm the import on the other device.';

  @override
  String get sendFromPhoneConfirmTitle => 'Import the link from your phone?';

  @override
  String get shareQrcodeTip => 'Scan with FlClash on another device to import.';

  @override
  String get qrcodeTooLongTip =>
      'This link is too long for a QR code. Use Copy link instead.';

  @override
  String get submit => 'Submit';

  @override
  String createProfileFromUrlTip(Object url) {
    return 'Do you want to create a profile from $url?';
  }

  @override
  String addModuleFromUrlTip(Object url) {
    return 'Do you want to add a module from $url?';
  }

  @override
  String get create => 'Create';

  @override
  String get pleaseUploadValidQrcode => 'Please upload a valid QR code';

  @override
  String get blacklistMode => 'Blacklist mode';

  @override
  String get whitelistMode => 'Whitelist mode';

  @override
  String get selectAll => 'Select all';

  @override
  String get cancelSelectAll => 'Deselect all';

  @override
  String get appAccessControl => 'App access control';

  @override
  String get accessControlAllowDesc => 'Only selected apps go through the VPN';

  @override
  String get accessControlNotAllowDesc =>
      'Selected apps are excluded from the VPN';

  @override
  String get accessControlDisabledDesc => 'App access control is disabled';

  @override
  String accessControlSelectedCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count selected',
    );
    return '$_temp0';
  }

  @override
  String selectedCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count selected',
    );
    return '$_temp0';
  }

  @override
  String get port => 'Port';

  @override
  String get logLevel => 'Log level';

  @override
  String get show => 'Show';

  @override
  String get exit => 'Exit';

  @override
  String get systemProxy => 'System proxy';

  @override
  String systemProxyFailed(Object reason) {
    return 'Failed to set the system proxy: $reason';
  }

  @override
  String get systemProxyNeedsAdmin =>
      'System proxy not changed: this Mac asks for an administrator password. Turn that option off in System Settings > Privacy & Security > Advanced.';

  @override
  String get developerNoSystemChanges => 'Does not change system settings';

  @override
  String developerAppTitle(Object appName) {
    return '$appName Developer';
  }

  @override
  String get project => 'Project';

  @override
  String get core => 'Core';

  @override
  String get ui => 'UI';

  @override
  String get tabAnimation => 'Tab animation';

  @override
  String get desc =>
      'A multi-platform proxy client based on the Concord core, simple and easy to use, open-source and ad-free.';

  @override
  String get startVpn => 'Starting VPN…';

  @override
  String get stopVpn => 'Stopping VPN…';

  @override
  String get compatible => 'Compatibility mode';

  @override
  String get notSelectedTip => 'The current proxy group cannot be selected';

  @override
  String get changeProxyFailedTip =>
      'Failed to switch proxy; the previous selection has been restored';

  @override
  String get databaseWriteFailedTip =>
      'Failed to save the change; it has been rolled back';

  @override
  String filesNotPutBack(Object details) {
    return 'Some files could not be put back. An arrow points to where the original is kept.\n\n$details';
  }

  @override
  String get tip => 'Tip';

  @override
  String get account => 'Account';

  @override
  String get backup => 'Backup';

  @override
  String get backupSuccess => 'Backup successful';

  @override
  String get address => 'Address';

  @override
  String get addressTip => 'Please enter a valid WebDAV address';

  @override
  String get password => 'Password';

  @override
  String get authentication => 'Authentication';

  @override
  String get authenticationSystemProxyDesc =>
      'The system proxy is not applied while authentication is on.';

  @override
  String get checkUpdate => 'Check for updates';

  @override
  String get discoverNewVersion => 'New version found';

  @override
  String get checkUpdateError => 'The app is already up to date';

  @override
  String get goDownload => 'Download';

  @override
  String get unknown => 'Unknown';

  @override
  String get search => 'Search';

  @override
  String get allowBypass => 'Allow apps to bypass VPN';

  @override
  String get externalController => 'External controller';

  @override
  String get externalControllerDesc =>
      'The external controller listens on port 9090.';

  @override
  String get externalControllerSecret => 'External controller secret';

  @override
  String get externalControllerCors => 'Allow cross-origin access';

  @override
  String get externalControllerCorsDesc =>
      'Web dashboards can connect from other sites.';

  @override
  String get app => 'App';

  @override
  String get general => 'General';

  @override
  String get startupAndBackground => 'Startup and background';

  @override
  String get logsAndDiagnostics => 'Logs and diagnostics';

  @override
  String get userAgent => 'User-Agent';

  @override
  String get unifiedDelay => 'Unified delay';

  @override
  String get tcpConcurrent => 'TCP concurrent';

  @override
  String get requests => 'Requests';

  @override
  String get captureOverview => 'Capture overview';

  @override
  String get captureRecording => 'Capturing';

  @override
  String get captureNotReady => 'Not ready';

  @override
  String get captureNeedsCertificate =>
      'Trust the certificate to decrypt HTTPS';

  @override
  String get captureNeedsHost => 'Add a host to start recording';

  @override
  String get captureNoHost => 'No host yet';

  @override
  String get captureTurnOn => 'Turn on HTTP capture';

  @override
  String get captureTurnOnTip =>
      'HTTPS decryption will be turned on too. FlClash will be able to read everything sent to the decrypted hosts, cookies and passwords included.';

  @override
  String get captureTurnOff => 'Turn off HTTP capture';

  @override
  String captureTurnOffTip(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count recorded HTTP requests',
      one: '1 recorded HTTP request',
    );
    return '$_temp0 will be cleared.';
  }

  @override
  String get captureLive => 'Live now';

  @override
  String get captureFailures => 'Dial failures';

  @override
  String get captureRetained => 'In the log';

  @override
  String get captureThroughput => 'Throughput';

  @override
  String get captureQuality => 'Routing & quality';

  @override
  String captureRecent(Object count) {
    return 'Last $count connections';
  }

  @override
  String get captureHttpMean => 'Avg. HTTP';

  @override
  String get captureDnsMean => 'Avg. DNS';

  @override
  String get captureHitRate => 'Hit rate';

  @override
  String get captureSuccessRate => 'Success';

  @override
  String get captureHosts => 'Top hosts';

  @override
  String get captureCount => 'Count';

  @override
  String get captureByCount => 'By count';

  @override
  String get captureByTraffic => 'By traffic';

  @override
  String get captureBlocked => 'Blocked';

  @override
  String get captureMixed => 'Multiple';

  @override
  String captureSamples(Object count) {
    return 'Last $count HTTP requests';
  }

  @override
  String get recentRequests => 'Recent requests';

  @override
  String get alwaysFindProcess => 'Always find process';

  @override
  String get init => 'Init';

  @override
  String get infiniteTime => 'Never expires';

  @override
  String get connections => 'Connections';

  @override
  String get liveConnections => 'Live connections';

  @override
  String get speed => 'Speed';

  @override
  String get closeActiveConnections => 'Close all active connections';

  @override
  String closeActiveConnectionsTip(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count active connections will close.',
      one: '1 active connection will close.',
    );
    return '$_temp0 Downloads and calls in progress may drop.';
  }

  @override
  String get connectionsAll => 'All';

  @override
  String get connectionsActive => 'Active';

  @override
  String get connectionsFailed => 'Failed';

  @override
  String get connectionsDecrypted => 'Decrypted';

  @override
  String get connectionsUndecrypted => 'Not decrypted';

  @override
  String get connectionsDecryptionFailed => 'Decryption failed';

  @override
  String get connectionNoRequest => 'No request';

  @override
  String get mitmNoRequestTip =>
      'The connection was decrypted, but it ended before the app sent a request. The app may have opened it ahead of time, or may not accept being decrypted. If the app misbehaves, try excluding this host.';

  @override
  String get undecryptedMemory =>
      'Memory was short, so the connection was passed on without being decrypted.';

  @override
  String get undecryptedSessions =>
      'As many connections as allowed were being decrypted, so this one was passed on without being decrypted.';

  @override
  String get undecryptedUntrusted =>
      'No certificate this device trusts was in use, so the connection was not decrypted.';

  @override
  String get undecryptedSilent =>
      'Not enough data arrived in time, so the connection was passed on without being decrypted.';

  @override
  String get undecryptedNotHttp =>
      'No HTTPS or HTTP that can be decrypted was recognized, so the connection was passed on without being decrypted.';

  @override
  String get undecryptedProtocol =>
      'The app asked only for protocols that cannot be decrypted, so the connection was passed on as it was.';

  @override
  String get undecryptedUnlisted =>
      'The server name the app sent is not in the hostname list, so the connection was not decrypted.';

  @override
  String get undecryptedCut =>
      'The handshake with the server did not complete, so the connection was passed on without being decrypted.';

  @override
  String get undecryptedUnaccepted =>
      'The server’s certificate or TLS did not pass the check, so the connection was passed on without being decrypted.';

  @override
  String get undecryptedUnfinished =>
      'The handshake with the app did not complete. The app may not accept the certificate, may have disconnected, or may not have answered in time. If the app misbehaves, try excluding this host.';

  @override
  String get undecryptedUnsigned =>
      'No certificate could be made for this host, so the connection was closed.';

  @override
  String get undecryptedOther => 'The connection was not decrypted.';

  @override
  String get connectionRuleGlobal => 'Global mode';

  @override
  String get connectionRuleNone => 'No rule';

  @override
  String get failureRefused => 'Refused';

  @override
  String get failureUnreachable => 'Unreachable';

  @override
  String get failureDns => 'DNS failed';

  @override
  String get dnsNoSuchDomain => 'No such domain';

  @override
  String get dnsServerFailure => 'The upstream failed';

  @override
  String get dnsRefused => 'Refused by the upstream';

  @override
  String get dnsTimedOut => 'Query timed out';

  @override
  String get dnsBlockedByRule => 'Blocked by a rule';

  @override
  String get failureHandshake => 'Handshake failed';

  @override
  String get failureOther => 'Other error';

  @override
  String get connectionClosed => 'Closed';

  @override
  String get timeline => 'Timeline';

  @override
  String get connectionInfo => 'Info';

  @override
  String get decryption => 'Decryption';

  @override
  String connectionRuleIndex(Object number) {
    return '#$number';
  }

  @override
  String get lookup => 'Lookup';

  @override
  String get lookupHint => 'Domain, IP or URL';

  @override
  String get lookupIdle => 'Look up a domain or IP';

  @override
  String get lookupIdleTip =>
      'See the rule it matches, the proxy it goes through and the addresses it resolves to';

  @override
  String get lookupNoRecent => 'No matching recent requests';

  @override
  String get lookupNoRecentTip => 'You can still look it up';

  @override
  String get lookupPaste => 'Paste and look up';

  @override
  String get lookupInvalid => 'Cannot look this up';

  @override
  String get lookupInvalidTip => 'Enter a domain, IP or URL';

  @override
  String get lookupStoppedTip => 'Start it to look things up';

  @override
  String get lookupPending => 'Looking up';

  @override
  String get lookupRuleFailed => 'Rule lookup failed';

  @override
  String get lookupNoRule => 'No rule matched';

  @override
  String get lookupRulePosition => 'Position';

  @override
  String get lookupJudgedBy => 'Address judged by';

  @override
  String get lookupRejected => 'Rejected';

  @override
  String lookupUnknown(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count rules may match first',
      one: '1 rule may match first',
    );
    return '$_temp0';
  }

  @override
  String lookupUnknownNeeds(Object needs) {
    return 'Depends on $needs';
  }

  @override
  String get lookupUnknownRules => 'Rules that may match first';

  @override
  String get lookupUnknownTip =>
      'These rules come earlier, but only a real connection can decide them. The result assumes none of them matches.';

  @override
  String get lookupNeedProcess => 'the app';

  @override
  String get lookupNeedSource => 'the source device';

  @override
  String get lookupNeedInbound => 'the inbound';

  @override
  String get lookupNeedHttp => 'the request content';

  @override
  String get lookupNeedScript => 'the script result';

  @override
  String get lookupNeedSeparator => ', ';

  @override
  String get lookupNoAddress => 'No addresses';

  @override
  String get handshake => 'Handshake';

  @override
  String get now => 'Now';

  @override
  String get mitmCertificateRefused => 'Certificate refused';

  @override
  String get connectionEndLocal => 'Closed locally';

  @override
  String get connectionEndRemote => 'Closed by the remote';

  @override
  String get connectionEndFinished => 'Finished';

  @override
  String get connectionEndReset => 'Reset';

  @override
  String get connectionEndCore => 'Closed by the Core';

  @override
  String get fakeIpMapping => 'fake-ip mapping';

  @override
  String get dnsFromHosts => 'From hosts';

  @override
  String get condition => 'Condition';

  @override
  String get addCondition => 'Add condition';

  @override
  String get conditionField => 'Field';

  @override
  String get conditionContains => 'Contains';

  @override
  String get conditionEquals => 'Equals';

  @override
  String get conditionTip =>
      'Search takes the same form, as in host:github.com -app:chrome.';

  @override
  String get conditionNotContains => 'Excludes';

  @override
  String get conditionNotEquals => 'Not equal';

  @override
  String get editCondition => 'Edit condition';

  @override
  String conditionValuesIn(String field) {
    return '$field in the list';
  }

  @override
  String conditionShows(String count) {
    return 'Connections shown: $count';
  }

  @override
  String get conditionRows => 'Any in a row, every row';

  @override
  String get clearAll => 'Clear all';

  @override
  String get conditionOr => 'or';

  @override
  String get relatedConnections => 'Related connections';

  @override
  String get upstream => 'Upstream';

  @override
  String get dnsQueryFields => 'Query';

  @override
  String dnsQueryAskedBy(String initiator) {
    return 'Asked by $initiator';
  }

  @override
  String dnsConditionValuesIn(String field) {
    return '$field in the list';
  }

  @override
  String dnsConditionShows(String count) {
    return 'Queries shown: $count';
  }

  @override
  String get connectionPath => 'Path';

  @override
  String get processPath => 'Process path';

  @override
  String get proxyNode => 'Node';

  @override
  String get closingTime => 'Closed at';

  @override
  String processUid(int uid) {
    return 'UID $uid';
  }

  @override
  String get onlyThisApp => 'Only this app';

  @override
  String get onlyThisDomain => 'Only this domain';

  @override
  String get hideThisHost => 'Hide this host';

  @override
  String get copySummary => 'Copy summary';

  @override
  String get copyDomain => 'Copy domain';

  @override
  String get copyAnswers => 'Copy answers';

  @override
  String get viewHttp => 'View HTTP';

  @override
  String get inbound => 'Inbound';

  @override
  String get intranetIP => 'Intranet IP';

  @override
  String get view => 'View';

  @override
  String get cut => 'Cut';

  @override
  String get copy => 'Copy';

  @override
  String get clipboardWriteFailed =>
      'Couldn\'t copy to the clipboard. The selection may be too large';

  @override
  String get paste => 'Paste';

  @override
  String get testUrl => 'Test URL';

  @override
  String get delayTestTimeout => 'Delay test timeout';

  @override
  String get sync => 'Sync';

  @override
  String get exclude => 'Hide from recent tasks';

  @override
  String get compact => 'Compact';

  @override
  String get tab => 'Tab';

  @override
  String get list => 'List';

  @override
  String get delay => 'Delay';

  @override
  String get style => 'Style';

  @override
  String get size => 'Size';

  @override
  String get sort => 'Sort';

  @override
  String get columns => 'Columns';

  @override
  String get proxyGroup => 'Proxy group';

  @override
  String get go => 'Go';

  @override
  String get externalLink => 'External link';

  @override
  String get otherContributors => 'Other contributors';

  @override
  String get appIconDesign => 'App icon design';

  @override
  String get autoCloseConnections => 'Auto close connections';

  @override
  String get onlyStatisticsProxy => 'Only count proxy traffic';

  @override
  String get showNotificationStopAction => 'Stop button in notification';

  @override
  String get pureBlackMode => 'Pure black mode';

  @override
  String get sidebar => 'Sidebar';

  @override
  String get backgroundBlur => 'Background blur';

  @override
  String get filledIcons => 'Filled icons';

  @override
  String get dividedList => 'Dividers';

  @override
  String get spacedList => 'Spaced';

  @override
  String get liquidGlass => 'Liquid Glass';

  @override
  String get keepAliveIntervalDesc => 'TCP keep-alive interval';

  @override
  String get entries => ' entries';

  @override
  String get local => 'Local';

  @override
  String get remote => 'Remote';

  @override
  String get mode => 'Mode';

  @override
  String get time => 'Time';

  @override
  String get source => 'Source';

  @override
  String get action => 'Action';

  @override
  String get intelligentSelected => 'Smart selection';

  @override
  String get clipboardImport => 'Import from clipboard';

  @override
  String get clipboardNoPackageNames =>
      'No package names found in the clipboard';

  @override
  String get clipboardExport => 'Export to clipboard';

  @override
  String get layout => 'Layout';

  @override
  String get tight => 'Tight';

  @override
  String get standard => 'Standard';

  @override
  String get ultra => 'Ultra';

  @override
  String get loose => 'Loose';

  @override
  String get profilesSort => 'Sort profiles';

  @override
  String get start => 'Start';

  @override
  String get runTime => 'Run time';

  @override
  String get stop => 'Stop';

  @override
  String get key => 'Key';

  @override
  String get value => 'Value';

  @override
  String get options => 'Options';

  @override
  String get enabled => 'Enabled';

  @override
  String get disabled => 'Disabled';

  @override
  String get loopback => 'UWP loopback exemption';

  @override
  String get providers => 'External resources';

  @override
  String get proxyProviders => 'Proxy providers';

  @override
  String get ruleProviders => 'Rule providers';

  @override
  String get providerUrlTip => 'Only remote providers are supported';

  @override
  String get ruleSetEmptyTip => 'The rule set has no usable entries';

  @override
  String get downloadWithoutConfigTip =>
      'The current profile isn\'t in effect, so nothing can be downloaded for now. Fix it or switch profiles first';

  @override
  String get ruleSetInvalidTip => 'This file cannot be read as a rule set';

  @override
  String get subscriptionInfo => 'Subscription info';

  @override
  String get server => 'Server';

  @override
  String get ntpInterval => 'Sync interval (minutes)';

  @override
  String get dialerProxy => 'Dialer proxy';

  @override
  String get writeToSystem => 'Write to system';

  @override
  String get writeToSystemDesc => 'Write to system has no effect on Android.';

  @override
  String get sniffer => 'Sniffer';

  @override
  String get overrideDestination => 'Override destination';

  @override
  String get forceDnsMapping => 'Force DNS mapping';

  @override
  String get parsePureIp => 'Parse pure IP';

  @override
  String get forceDomain => 'Force domains';

  @override
  String get forceDomainDesc =>
      'Of the connections that already have a domain, only those to force domains are sniffed.';

  @override
  String get skipDomain => 'Skip domains';

  @override
  String get skipSrcAddress => 'Skip source addresses';

  @override
  String get skipDstAddress => 'Skip destination addresses';

  @override
  String get sniffProtocols => 'Protocols';

  @override
  String get ports => 'Ports';

  @override
  String get overrideEntries => 'Override entries';

  @override
  String get addOverrideEntry => 'Add override entry';

  @override
  String get dnsOverrideDesc =>
      'Added entries replace the DNS of URL and file profiles.';

  @override
  String get settingEntries => 'settings';

  @override
  String get addSettingEntry => 'Add setting';

  @override
  String get profileSettingsDesc => 'Anything not added uses its default.';

  @override
  String get healthCheck => 'Health check';

  @override
  String get discardChanges => 'Discard the changes?';

  @override
  String get quickEdit => 'Quick edit';

  @override
  String get status => 'Status';

  @override
  String get statusDesc =>
      'While off, the built-in DNS settings are used and the settings below have no effect.';

  @override
  String get respectRules => 'Respect rules';

  @override
  String get respectRulesDesc =>
      'Respect rules needs a Proxy Server Nameserver.';

  @override
  String get dnsMode => 'DNS mode';

  @override
  String get fakeipRange => 'Fake-IP range';

  @override
  String get fakeipFilter => 'Fake-IP filter';

  @override
  String get useHosts => 'Use hosts';

  @override
  String get useSystemHosts => 'Use system hosts';

  @override
  String get fallbackFilter => 'Fallback filter';

  @override
  String get domain => 'Domain';

  @override
  String get listenRoutingMark => 'Listen routing mark';

  @override
  String get listenRoutingMarkDesc =>
      'Listen routing mark works only on Linux.';

  @override
  String get ipv6Timeout => 'IPv6 timeout (ms)';

  @override
  String get cacheAlgorithm => 'Cache algorithm';

  @override
  String get cacheMaxSize => 'Cache size';

  @override
  String get fakeipRange6 => 'Fake-IP range (IPv6)';

  @override
  String get fakeipFilterMode => 'Fake-IP filter mode';

  @override
  String get fakeipTtl => 'Fake-IP TTL';

  @override
  String get reset => 'Reset';

  @override
  String get actionView => 'Show/Hide';

  @override
  String get actionStart => 'Start/Stop';

  @override
  String get actionMode => 'Switch mode';

  @override
  String get actionProxy => 'System proxy';

  @override
  String get actionTun => 'TUN';

  @override
  String get actionRuleMode => 'Rule mode';

  @override
  String get actionGlobalMode => 'Global mode';

  @override
  String get actionDirectMode => 'Direct mode';

  @override
  String get actionDelayTest => 'Test all delays';

  @override
  String get actionUpdateProfiles => 'Update profiles';

  @override
  String get disclaimer => 'Disclaimer';

  @override
  String get disclaimerDesc =>
      'Before using FlClash (\"the Software\"), please read this statement carefully and make sure you understand it. Tapping \"Agree\" means you have read and understood what follows. If you do not want to continue, tap \"Exit\".';

  @override
  String get disclaimerSoftwareTitle => 'Nature of the software';

  @override
  String get disclaimerSoftwareContent =>
      'The Software is an open-source network proxy client built on the Concord core. It only provides local tooling such as configuration management, rule-based routing, and traffic forwarding.';

  @override
  String get disclaimerNoServiceStatement =>
      'The Software itself does not provide any proxy server, node, subscription, or network access service, and has no partnership, agency, or guarantee relationship with any provider of such services.';

  @override
  String get disclaimerUsageTitle => 'About use';

  @override
  String get disclaimerUsageContent =>
      'Any commercial activity anyone carries out with the Software, including paid distribution, bundled sales, or use as part of a commercial service, is unrelated to the Software\'s developers, who do not endorse, support, or guarantee it.\n\nYou are responsible for complying with the laws where you live, and you bear the consequences of any unlawful use of the Software.';

  @override
  String get disclaimerResponsibilityTitle => 'Your responsibility';

  @override
  String get disclaimerResponsibilityContent =>
      'You are responsible for making sure that using the Software is lawful where you live, and you alone bear the legal responsibility for everything you do with it and its consequences.\n\nThe subscriptions, nodes, and configurations you import are your own choice. Whether their source is lawful, their content is safe, and their service is reliable is a matter between you and their providers.';

  @override
  String get disclaimerThirdPartyTitle => 'Third-party content';

  @override
  String get disclaimerThirdPartyContent =>
      'Subscription links, configuration files, rule sets, scripts, external resources, and external links are all provided by third parties. The developers cannot and do not review or guarantee their legality, accuracy, security, or availability.\n\nAny data leak, financial loss, account ban, or other loss caused by third-party content is to be settled between you and the third party; the developers bear no responsibility for it.';

  @override
  String get disclaimerWarrantyTitle => 'No warranty';

  @override
  String get disclaimerWarrantyContent =>
      'The Software is provided \"as is\" and \"as available\", without warranty of any kind, express or implied, including but not limited to warranties of merchantability, fitness for a particular purpose, non-infringement, uninterrupted availability, freedom from errors, or freedom from security vulnerabilities.\n\nThe developers do not guarantee that the Software will meet your needs or that it will run without interruption or error.';

  @override
  String get disclaimerLiabilityTitle => 'Limitation of liability';

  @override
  String get disclaimerLiabilityContent =>
      'To the maximum extent permitted by applicable law, neither the developers nor any contributor shall be liable for any direct, indirect, incidental, special, punitive, or consequential damages arising from the use of or inability to use the Software, including but not limited to data loss, device damage, network failures, business interruption, lost profits, or any resulting legal dispute, even if advised of the possibility of such damages.';

  @override
  String get disclaimerPrivacyTitle => 'Data collection and privacy';

  @override
  String get disclaimerPrivacyContent =>
      'The Software does not collect or upload your subscription URLs, node details, configuration content, visited websites, connection records, traffic content, or logs. This data stays on your device and the developers have no access to it.\n\nThe Software only reaches the network when you use a feature that needs it, such as fetching the subscription URL you provided when updating a profile, or contacting GitHub when checking for updates.\n\nThe Software includes no analytics or crash reporting service on any platform.';

  @override
  String get disclaimerLicenseTitle => 'Open-source license';

  @override
  String get disclaimerLicenseContent =>
      'The Software is open source under the GPL-3.0 license. Under that license you may run, study, modify, and distribute it; when you distribute the Software or a modified version, you must provide its source code under GPL-3.0 as well and keep the original copyright notices.\n\nThird-party components in the Software, including the Concord core, follow their own licenses. The original authors are not responsible for any problem arising from versions modified or distributed by others.';

  @override
  String get disclaimerChangesTitle => 'Changes to this statement';

  @override
  String get disclaimerChangesContent =>
      'This statement may be revised in later releases; each release carries the version that applies to it.';

  @override
  String get disclaimerAcceptTitle => 'Relation to the open-source license';

  @override
  String get disclaimerAcceptContent =>
      'This statement explains the nature, risks, and responsibilities of using the Software. It is not an additional term beyond GPL-3.0 and does not limit any right that license grants you, including to run, copy, modify, and distribute the Software. Where the two differ, GPL-3.0 prevails.';

  @override
  String get disclaimerRestateTitle => 'Restate the statement';

  @override
  String get disclaimerRestateTip =>
      'To confirm you understand, enter the following statement in full in the field below:';

  @override
  String get disclaimerRestateHint => 'Enter the statement above';

  @override
  String get disclaimerRestateMismatch => 'Does not match the statement';

  @override
  String get disclaimerAcknowledgeTitle => 'Confirm the statement';

  @override
  String get disclaimerAcknowledgeTip =>
      'To confirm you understand, read the following statement and check the box below:';

  @override
  String get disclaimerAcknowledgeLabel =>
      'I have read and understand this statement';

  @override
  String get agree => 'Agree';

  @override
  String get hotkeyManagement => 'Hotkey management';

  @override
  String get hotkeyDesc =>
      'Tap an action to record its key combination. It works even while the window is hidden.';

  @override
  String get hotkeyNotSet => 'Not set';

  @override
  String get pressKeyboard => 'Press a key combination';

  @override
  String hotkeyNeedsModifier(Object modifiers) {
    return 'Include at least one of $modifiers';
  }

  @override
  String hotkeyConflictWith(Object action) {
    return 'Already used by “$action”. Saving moves it here.';
  }

  @override
  String get hotkeyUnavailable =>
      'Not registered, it may be taken by another app';

  @override
  String get remove => 'Remove';

  @override
  String get noNetwork => 'No network';

  @override
  String get exportLogs => 'Export logs';

  @override
  String get exportSuccess => 'Export successful';

  @override
  String get iconStyle => 'Icon style';

  @override
  String get iconStyleFilled => 'Filled';

  @override
  String get iconStylePlain => 'Plain';

  @override
  String get iconStyleHidden => 'Hidden';

  @override
  String get filter => 'Filter';

  @override
  String get hideTimeoutProxies => 'Hide timed-out proxies';

  @override
  String get network => 'Network';

  @override
  String get bypassDomain => 'Bypass domains';

  @override
  String get pacMode => 'PAC mode';

  @override
  String get pacScript => 'PAC script';

  @override
  String get bypassDomainDesc =>
      'Bypass domains apply only while the system proxy is on.';

  @override
  String get bypassLocalWindowsOnly => 'Windows only: host names without a dot';

  @override
  String get resetTip => 'Are you sure you want to reset?';

  @override
  String get icon => 'Icon';

  @override
  String get noData => 'No data';

  @override
  String get fontFamily => 'Font family';

  @override
  String get installedFonts => 'Installed fonts';

  @override
  String get toggle => 'Toggle';

  @override
  String get system => 'System';

  @override
  String get routeAddress => 'Route addresses';

  @override
  String get interfaceNameMode => 'Outbound interface';

  @override
  String get interfaceNameModeClear => 'Clear';

  @override
  String get interfaceNameModeFollow => 'Follow config';

  @override
  String get interfaceNameModeCustom => 'Custom';

  @override
  String get interfaceName => 'Interface name';

  @override
  String get copyEnvVar => 'Copy environment variables';

  @override
  String get memoryCardSettings => 'Memory card settings';

  @override
  String get memoryDistribution => 'Breakdown';

  @override
  String get memoryTrend => 'Trend';

  @override
  String secondsAgoShort(Object count) {
    return '${count}s ago';
  }

  @override
  String get memoryInfo => 'Memory info';

  @override
  String get total => 'Total';

  @override
  String get releaseMemory => 'Release memory';

  @override
  String get memoryCoreNotRunning => 'Core is not running';

  @override
  String get memoryStale => 'Update failed. Showing the last reading.';

  @override
  String get memoryBody => 'MITM body pool';

  @override
  String get memoryCapture => 'Captures';

  @override
  String get memoryQuickJs => 'QuickJS quota';

  @override
  String get memoryJq => 'jq parse trees';

  @override
  String get memoryUdpFlows => 'UDP flows';

  @override
  String get memoryDns => 'Main DNS cache';

  @override
  String get memoryRules => 'Main rule table';

  @override
  String get memoryProgramEstimated => 'Rule program (incl. table)';

  @override
  String get memoryProviderCount => 'Rule sets';

  @override
  String get memoryProviderEstimated => 'Rule sets (est.)';

  @override
  String get memoryCachedLeafCount => 'Cached leaf certificates';

  @override
  String get memoryCachedLeafDer => 'Leaf certificates (DER)';

  @override
  String get memoryRecordEstimated => 'Connection records (est.)';

  @override
  String get memoryUdpStateEstimated => 'UDP state (est.)';

  @override
  String get memoryCacheEntries => 'DNS cache entries';

  @override
  String get memoryCacheStorageEstimated => 'DNS cache (est.)';

  @override
  String get memoryFakeIpV4 => 'Fake-IP (IPv4)';

  @override
  String get memoryFakeIpV6 => 'Fake-IP (IPv6)';

  @override
  String get memoryFakeIpStorageEstimated => 'Fake-IP storage (est.)';

  @override
  String get memoryIpSource => 'GeoIP source size';

  @override
  String get memoryAsnSource => 'ASN source size';

  @override
  String get memorySiteEstimated => 'GeoSite (est.)';

  @override
  String get memorySiteCount => 'GeoSite sets';

  @override
  String get memoryRssAnon => 'Anonymous RSS';

  @override
  String get memoryRssFile => 'File-backed RSS';

  @override
  String get memoryRssShmem => 'Shared memory RSS';

  @override
  String get memoryPhysicalFootprint => 'Physical footprint';

  @override
  String get memoryPrivateCommit => 'Private commit';

  @override
  String get memoryNativeHeapInUse => 'Native heap in use';

  @override
  String get memoryNativeHeapReserved => 'Native heap reserved';

  @override
  String get memoryProcess => 'Process memory';

  @override
  String get memoryBuffers => 'Idle shared buffers';

  @override
  String get memoryJsSlots => 'QuickJS slots';

  @override
  String get memoryJqSlots => 'jq slots';

  @override
  String get memoryNat => 'NAT slots';

  @override
  String get memoryRuleCount => 'Main rules';

  @override
  String get memoryDiagnostics => 'Diagnostics';

  @override
  String get memoryScriptNetwork => 'Scripts and network';

  @override
  String get memoryEstimateDesc =>
      'Estimated; it may differ from what the system reports.';

  @override
  String get memoryReleased => 'Memory release requested';

  @override
  String memoryReleasedSize(Object size) {
    return 'Observed memory decrease of $size';
  }

  @override
  String get releaseMemoryFailed => 'Failed to release memory';

  @override
  String get dialog => 'Dialog';

  @override
  String get cancel => 'Cancel';

  @override
  String get fileIsUpdate => 'The file has been modified. Save the changes?';

  @override
  String get profileHasUpdate =>
      'The profile has been modified. Turn off auto update?';

  @override
  String get hasCacheChange => 'Cache the changes?';

  @override
  String get copySuccess => 'Copied successfully';

  @override
  String get copyLink => 'Copy link';

  @override
  String get exportFile => 'Export file';

  @override
  String get settingsDamaged =>
      'The settings are damaged. Resetting deletes all of them; profiles, rules and scripts are kept. Without a reset the app exits.';

  @override
  String get settingsDamagedWithProfiles =>
      'The settings are damaged. Resetting deletes all of them and the profiles. Without a reset the app exits.';

  @override
  String get settingsNotSaved => 'The settings were not saved';

  @override
  String get detectionTip => 'Relies on a third-party API; for reference only';

  @override
  String get listen => 'Listen';

  @override
  String get undo => 'Undo';

  @override
  String get redo => 'Redo';

  @override
  String get lineWrap => 'Word wrap';

  @override
  String get none => 'None';

  @override
  String get addRule => 'Add rule';

  @override
  String get content => 'Content';

  @override
  String get ruleTarget => 'Rule target';

  @override
  String get exitDefault => 'Default';

  @override
  String get customExit => 'Custom exit';

  @override
  String get existingExits => 'Existing exits';

  @override
  String get inputExitName => 'Enter the exit name';

  @override
  String get scriptFailed => 'The script failed';

  @override
  String get noResolve => 'Don\'t resolve IP';

  @override
  String get saveChanges => 'Save the changes?';

  @override
  String get applyNow => 'Apply now';

  @override
  String get applied => 'Applied';

  @override
  String get cannotImport => 'Cannot be imported';

  @override
  String get cannotSave => 'Can\'t save';

  @override
  String get navigationBarStyle => 'Bottom bar';

  @override
  String get floating => 'Floating';

  @override
  String get docked => 'Docked';

  @override
  String get slide => 'Slide';

  @override
  String get fade => 'Fade';

  @override
  String get pureBlack => 'Pure black';

  @override
  String get customColor => 'Custom color';

  @override
  String get colorStyle => 'Color style';

  @override
  String get grid => 'Grid';

  @override
  String get spectrum => 'Spectrum';

  @override
  String get sliders => 'Sliders';

  @override
  String get hue => 'Hue';

  @override
  String get saturation => 'Saturation';

  @override
  String get brightness => 'Brightness';

  @override
  String get hex => 'Hex';

  @override
  String get monochromeScheme => 'Monochrome';

  @override
  String get vividStyle => 'Vivid';

  @override
  String get tintedStyle => 'Tinted';

  @override
  String get softStyle => 'Soft';

  @override
  String get developerMode => 'Developer mode';

  @override
  String get developerModeEnableTip => 'Developer mode is enabled.';

  @override
  String get messageTest => 'Message test';

  @override
  String get messageTestTip => 'This is a message.';

  @override
  String get crashTest => 'Crash test';

  @override
  String get crashDetected => 'Crash detected';

  @override
  String crashDetectedTip(Object name) {
    return 'The app failed to finish launching twice in a row, so the profile $name has been deselected. You can select it again.';
  }

  @override
  String get launchInterrupted => 'Launch did not finish';

  @override
  String get launchInterruptedTip =>
      'The app exited unexpectedly during its last launch, so automatic setup was skipped. You can start it manually.';

  @override
  String get clearData => 'Clear data';

  @override
  String get textScale => 'Text scaling';

  @override
  String get textScalePreview => 'Text in the app will look like this';

  @override
  String get followSystem => 'Follow system';

  @override
  String get internet => 'Internet';

  @override
  String get systemApp => 'System apps';

  @override
  String get noNetworkApp => 'No-network apps';

  @override
  String get logsTest => 'Logs test';

  @override
  String emptyTip(Object label) {
    return '$label cannot be empty';
  }

  @override
  String urlTip(Object label) {
    return '$label must be a URL';
  }

  @override
  String get invalidLinkTip => 'Not a subscription link or a proxy share link';

  @override
  String numberTip(Object label) {
    return '$label must be a number';
  }

  @override
  String numberRangeTip(Object label, Object min, Object max) {
    return '$label must be between $min and $max';
  }

  @override
  String get interval => 'Interval';

  @override
  String existsTip(Object label) {
    return '$label already exists';
  }

  @override
  String maxLengthTip(Object label, Object max) {
    return '$label must be at most $max characters';
  }

  @override
  String get singleImport => 'Single import';

  @override
  String get batchImport => 'Batch import';

  @override
  String get batchUrlInputTip => 'One URL per line';

  @override
  String get batchLinkInputTip => 'One link per line';

  @override
  String batchPreviewTip(Object count, Object skipped) {
    return '$count to add, $skipped skipped as existing';
  }

  @override
  String lineIssueTip(Object line, Object message) {
    return 'Line $line: $message';
  }

  @override
  String singleValueTip(Object label) {
    return '$label must be a single item';
  }

  @override
  String deleteTip(Object label) {
    return 'Are you sure you want to delete this item ($label)?';
  }

  @override
  String deleteMultipTip(Object label) {
    return 'Are you sure you want to delete the selected $label?';
  }

  @override
  String nullTip(Object label) {
    return 'No $label yet';
  }

  @override
  String get script => 'Script';

  @override
  String get color => 'Color';

  @override
  String get unnamed => 'Unnamed';

  @override
  String get pleaseEnterScriptName => 'Please enter a script name';

  @override
  String get mixedPort => 'Mixed port';

  @override
  String get socksPort => 'SOCKS port';

  @override
  String get redirPort => 'Redir port';

  @override
  String get tproxyPort => 'TProxy port';

  @override
  String portTip(Object label) {
    return '$label must be between 1024 and 49151';
  }

  @override
  String get portConflictTip => 'Please enter a different port';

  @override
  String get import => 'Import';

  @override
  String get importFile => 'Import from file';

  @override
  String get importUrl => 'Import from URL';

  @override
  String get startFromScratch => 'Start from scratch';

  @override
  String details(Object label) {
    return '$label details';
  }

  @override
  String get creationTime => 'Creation time';

  @override
  String get process => 'Process';

  @override
  String get host => 'Host';

  @override
  String get destination => 'Destination';

  @override
  String get destinationGeoIP => 'Destination GeoIP';

  @override
  String get destinationIPASN => 'Destination IP ASN';

  @override
  String get specialProxy => 'Special proxy';

  @override
  String get specialRules => 'Special rules';

  @override
  String get remoteDestination => 'Remote destination';

  @override
  String get networkType => 'Network type';

  @override
  String get proxyChains => 'Proxy chain';

  @override
  String get log => 'Log';

  @override
  String get connection => 'Connection';

  @override
  String get request => 'Request';

  @override
  String get connected => 'Connected';

  @override
  String get disconnected => 'Disconnected';

  @override
  String get connecting => 'Connecting…';

  @override
  String get dnsHijacking => 'DNS hijacking';

  @override
  String get appendSystemDns => 'Append system DNS';

  @override
  String get editRule => 'Edit rule';

  @override
  String get addedRules => 'Added rules';

  @override
  String get addedRulesAfterScript => 'Ahead of the profile\'s rules';

  @override
  String get globalRules => 'Global rules';

  @override
  String get quickActions => 'Quick actions';

  @override
  String get rulePresetBlockQuic => 'Block QUIC';

  @override
  String get rulePresetBlockStun => 'Block STUN';

  @override
  String get rulePresetBlockDot => 'Block DNS over TLS';

  @override
  String get rulePresetBlockLoopback => 'Block proxy loopback';

  @override
  String get rulePresetSystemServicesDirect => 'Apple and Microsoft direct';

  @override
  String get rulePresetBittorrentDirect => 'BitTorrent direct';

  @override
  String get rulePresetLanDirect => 'LAN direct';

  @override
  String get extendScript => 'Extend script';

  @override
  String get confirmForceCrashCore =>
      'Are you sure you want to force crash the core?';

  @override
  String get confirmClearAllData => 'Are you sure you want to clear all data?';

  @override
  String get loading => 'Loading…';

  @override
  String yearsAgo(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count years ago',
      one: '1 year ago',
    );
    return '$_temp0';
  }

  @override
  String monthsAgo(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count months ago',
      one: '1 month ago',
    );
    return '$_temp0';
  }

  @override
  String weeksAgo(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count weeks ago',
      one: '1 week ago',
    );
    return '$_temp0';
  }

  @override
  String daysAgo(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days ago',
      one: '1 day ago',
    );
    return '$_temp0';
  }

  @override
  String hoursAgo(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hours ago',
      one: '1 hour ago',
    );
    return '$_temp0';
  }

  @override
  String minutesAgo(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutes ago',
      one: '1 minute ago',
    );
    return '$_temp0';
  }

  @override
  String get justNow => 'Just now';

  @override
  String yearsAgoShort(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '${count}y ago',
    );
    return '$_temp0';
  }

  @override
  String monthsAgoShort(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '${count}mo ago',
    );
    return '$_temp0';
  }

  @override
  String daysAgoShort(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '${count}d ago',
    );
    return '$_temp0';
  }

  @override
  String hoursAgoShort(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '${count}h ago',
    );
    return '$_temp0';
  }

  @override
  String minutesAgoShort(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '${count}m ago',
    );
    return '$_temp0';
  }

  @override
  String get noLongerRemind => 'Don\'t remind me again';

  @override
  String get turnOn => 'Turn on';

  @override
  String get turnOff => 'Turn off';

  @override
  String get vpnConfigChangeDetected => 'VPN settings changed. Tap to restart';

  @override
  String get restart => 'Restart';

  @override
  String get speedStatistics => 'Speed statistics';

  @override
  String get resetPageChangesTip =>
      'This page has changes. Are you sure you want to reset?';

  @override
  String get customProfile => 'Custom';

  @override
  String get unknownNetworkError => 'Unknown network error';

  @override
  String get backupFromNewerVersion =>
      'This backup comes from a newer version of the app. Update the app before restoring it';

  @override
  String get backupUnreadable =>
      'Some of this backup can\'t be read, so it can\'t be restored';

  @override
  String get networkTimeoutError =>
      'The request timed out. Check your network or proxy, then try again';

  @override
  String get networkHostLookupError =>
      'Couldn\'t resolve the server address. Check that the URL is correct and DNS is working';

  @override
  String get monochromeIcon => 'Monochrome icon';

  @override
  String get networkConnectionError =>
      'Couldn\'t connect to the server. Check your network connection or proxy settings';

  @override
  String get networkTlsError =>
      'Secure connection failed. The server\'s certificate may be invalid, or the connection is being intercepted';

  @override
  String get networkTlsUnsupportedError =>
      'The server\'s encryption is too old for a secure connection';

  @override
  String networkAccessDeniedError(Object code) {
    return 'The server denied access (HTTP $code). The link may have expired, or the credentials are wrong';
  }

  @override
  String networkNotFoundError(Object code) {
    return 'Nothing was found at this address (HTTP $code). Check that the URL is correct';
  }

  @override
  String get networkRateLimitedError =>
      'Too many requests (HTTP 429). Wait a moment and try again';

  @override
  String networkServerError(Object code) {
    return 'The server ran into a problem (HTTP $code). Try again later';
  }

  @override
  String networkBadResponseError(Object code) {
    return 'The server rejected the request (HTTP $code)';
  }

  @override
  String networkRequestFailed(Object detail) {
    return 'Network request failed: $detail';
  }

  @override
  String get invalidBackupFile => 'Invalid backup file';

  @override
  String get backupFileUnreadable => 'This file can\'t be read';

  @override
  String backupTooManyFiles(Object count) {
    return 'Backup exceeds the limit of $count files';
  }

  @override
  String backupTooLarge(Object size) {
    return 'Backup exceeds the $size MB uncompressed size limit';
  }

  @override
  String get pruneCache => 'Prune cache';

  @override
  String get backupAndRestore => 'Backup and restore';

  @override
  String get restore => 'Restore';

  @override
  String get restoreSuccess => 'Restore successful';

  @override
  String get backupToFile => 'Back up to a file';

  @override
  String get restoreFromFile => 'Restore from a file';

  @override
  String lastBackupTime(Object time) {
    return 'Last backup: $time';
  }

  @override
  String get backUpNow => 'Back up now';

  @override
  String get packingBackup => 'Packing';

  @override
  String get uploadingBackup => 'Uploading';

  @override
  String get backupDone => 'Backup complete';

  @override
  String get backupFailed => 'Backup failed';

  @override
  String get cannotConnect => 'Can\'t connect';

  @override
  String get backupsFromLastTime =>
      'The list is from the last time it was read';

  @override
  String get noAccount => 'No account added';

  @override
  String get noWebDavAccount => 'No WebDAV account yet';

  @override
  String get noBackups => 'No backups yet';

  @override
  String get noBackupsDesc =>
      'A backup holds your profiles and the app settings';

  @override
  String get addAccount => 'Add account';

  @override
  String get editAccount => 'Edit account';

  @override
  String get removeAccount => 'Remove account';

  @override
  String get removeAccountTip => 'The backups on the server are kept.';

  @override
  String get selectBackups => 'Select';

  @override
  String selectedBackups(num count) {
    return '$count selected';
  }

  @override
  String get refreshBackups => 'Refresh';

  @override
  String get refreshingBackups => 'Refreshing';

  @override
  String get thisMonth => 'This month';

  @override
  String get restoreBackup => 'Restore backup';

  @override
  String get restoreContent => 'What to restore';

  @override
  String get restoreAll => 'All data';

  @override
  String get restoreAllDesc => 'Profiles and app settings';

  @override
  String get restoreOnlyProfiles => 'Profiles only';

  @override
  String get restoreOnlyProfilesDesc => 'App settings stay as they are';

  @override
  String get restoreReplacesDesc =>
      'The profiles, proxies, rules, scripts and modules here are replaced by those in the backup. What it doesn\'t have is deleted';

  @override
  String get restoreChangedNothing => 'Your current data is unchanged';

  @override
  String deleteBackups(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count backups',
      one: '1 backup',
    );
    return 'Delete $_temp0?';
  }

  @override
  String get deleteBackupsTip =>
      'They are deleted from the server and can\'t be recovered.';

  @override
  String backupsLeft(num count, Object reason) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count backups were not deleted',
      one: '1 backup was not deleted',
    );
    return '$_temp0: $reason';
  }

  @override
  String get webDavWrongLogin => 'The account or password is incorrect';

  @override
  String get webDavWrongAddress =>
      'There is nothing at this address. Check that it is right';

  @override
  String get webDavFull => 'The server is out of space';

  @override
  String get webDavUnsupported =>
      'The server does not support WebDAV at this address';

  @override
  String get webDavNameTaken =>
      'Another device backed up at the same moment. Try again';

  @override
  String get backupBusy =>
      'Another backup or restore is still running. Try again once it is done';

  @override
  String get addProfile => 'Add profile';

  @override
  String get delayTest => 'Delay test';

  @override
  String get testingDelay => 'Testing latency';

  @override
  String get proxyGroupEmpty => 'Proxy group is empty';

  @override
  String get confirmExitWindow =>
      'Are you sure you want to exit the current window?';

  @override
  String get optional => 'Optional';

  @override
  String get maxFailedTimes => 'Max failures';

  @override
  String get testInterval => 'Test interval';

  @override
  String get excludeFilter => 'Exclude filter';

  @override
  String get expectedStatus => 'Expected status';

  @override
  String get strategy => 'Strategy';

  @override
  String get tolerance => 'Tolerance';

  @override
  String get inputProxyGroupName => 'Enter the proxy group name';

  @override
  String get helperCorruptTip =>
      'Helper service unavailable; TUN mode cannot be enabled. Reinstall FlClash to restore it.';

  @override
  String get tunAuthorizationFailed =>
      'TUN could not be authorized, so it is not used in this run.';

  @override
  String get portableCopying =>
      'Copying the data of the installed FlClash to the portable folder. This can take a few minutes.';

  @override
  String get portableInUse =>
      'Another FlClash is running. Exit it, then start this one again.';

  @override
  String get portableNotCopied =>
      'The data of the FlClash installed before couldn\'t be copied to the portable folder. The next start tries again.';

  @override
  String get portableNotWritable =>
      'FlClash can\'t write to the portable folder beside the program. Move FlClash to a folder you can write to and start it again.';

  @override
  String get portableTunUnavailable =>
      'TUN can\'t be used because the portable folder doesn\'t belong to your Windows account. Move FlClash to a local drive, or run it as administrator.';

  @override
  String get sudoPasswordTitle => 'Enter your password for sudo';

  @override
  String coreBlockedByPolicyTip(Object code) {
    return 'Windows refused to run FlClashCore.exe (error $code). Allow FlClash in Smart App Control, AppLocker or a similar policy, then try again.';
  }

  @override
  String get coreBlockedBySmartAppControlTip =>
      'Windows Smart App Control blocked FlClashCore.exe because it is not signed. Open Windows Security → App & browser control → Smart App Control settings, choose Off, then start FlClash again. Smart App Control cannot be turned back on without reinstalling Windows.';

  @override
  String get hideFromList => 'Hide from list';

  @override
  String get testWhenUsed => 'Test when used';

  @override
  String get disableUDP => 'Disable UDP';

  @override
  String confirmDeleteProxyGroup(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Delete the selected proxy groups? Whatever uses them will change too.',
      one: 'Delete this proxy group? Whatever uses it will change too.',
    );
    return '$_temp0';
  }

  @override
  String get ruleEmpty => 'Rule is empty';

  @override
  String get inputRuleContent => 'Enter the rule content';

  @override
  String get ruleSet => 'Rule set';

  @override
  String get selectRuleSet => 'Please select a rule set';

  @override
  String get splitStrategy => 'Split strategy';

  @override
  String get selectSplitStrategy => 'Please select a split strategy';

  @override
  String get noResolveHostname => 'Don\'t resolve hostname';

  @override
  String get matchSourceIp => 'Match source IP';

  @override
  String get basicInfo => 'Basic info';

  @override
  String get additionalParameters => 'Additional parameters';

  @override
  String get proxyType => 'Proxy type';

  @override
  String get basicStrategy => 'Basic strategies';

  @override
  String get editProxy => 'Edit proxy';

  @override
  String get addNodes => 'Add nodes';

  @override
  String get addProxyGroup => 'Add proxy group';

  @override
  String get editProxyGroup => 'Edit proxy group';

  @override
  String get iconUrl => 'Icon URL';

  @override
  String get custom => 'Custom';

  @override
  String get ruleActionDomainDesc => 'Match the full domain';

  @override
  String get ruleActionDomainSuffixDesc => 'Match a domain suffix';

  @override
  String get ruleActionDomainKeywordDesc => 'Match a domain keyword';

  @override
  String get ruleActionDomainRegexDesc => 'Match a domain regex';

  @override
  String get ruleActionDomainWildcardDesc =>
      'Wildcard match; only * and ? are supported';

  @override
  String get ruleActionGeositeDesc => 'Match domains in Geosite';

  @override
  String get ruleActionIpCidrDesc => 'Match an IP address range';

  @override
  String get ruleActionIpSuffixDesc => 'Match an IP suffix range';

  @override
  String get ruleActionIpAsnDesc => 'Match the IP\'s ASN';

  @override
  String get ruleActionGeoipDesc => 'Match the IP\'s country code';

  @override
  String get ruleActionSrcGeoipDesc => 'Match the source IP\'s country code';

  @override
  String get ruleActionSrcIpAsnDesc => 'Match the source IP\'s ASN';

  @override
  String get ruleActionSrcIpCidrDesc => 'Match a source IP address range';

  @override
  String get ruleActionSrcIpSuffixDesc => 'Match a source IP suffix range';

  @override
  String get ruleActionDstPortDesc => 'Match the destination port range';

  @override
  String get ruleActionSrcPortDesc => 'Match the source port range';

  @override
  String get ruleActionInPortDesc => 'Match the inbound port';

  @override
  String get ruleActionInTypeDesc => 'Match the inbound type';

  @override
  String get ruleActionInUserDesc =>
      'Match the inbound username; separate multiple usernames with /';

  @override
  String get ruleActionInNameDesc => 'Match the inbound name';

  @override
  String get ruleActionRematchNameDesc =>
      'Match the rematch name; separate multiple names with /';

  @override
  String get ruleActionProcessPathDesc => 'Match by the full process path';

  @override
  String get ruleActionProcessPathRegexDesc => 'Match by process path regex';

  @override
  String get ruleActionProcessPathWildcardDesc =>
      'Match by process path wildcard; only * and ? are supported';

  @override
  String get ruleActionProcessNameDesc =>
      'Match by process name; matches the package name on Android';

  @override
  String get ruleActionProcessNameRegexDesc =>
      'Match by process name regex; matches the package name on Android';

  @override
  String get ruleActionProcessNameWildcardDesc =>
      'Match by process name wildcard; only * and ? are supported';

  @override
  String get ruleActionUidDesc => 'Match the Linux user ID';

  @override
  String get ruleActionNetworkDesc => 'Match TCP or UDP';

  @override
  String get ruleActionDscpDesc =>
      'Match the DSCP mark (tproxy UDP inbound only)';

  @override
  String get ruleActionUrlRegexDesc =>
      'Match the URL of a request; HTTPS only where it is decrypted';

  @override
  String get ruleActionUserAgentDesc =>
      'Match the User-Agent of a request with * and ?; HTTPS only where it is decrypted';

  @override
  String get ruleActionScriptDesc => 'Let the rule script of this name decide';

  @override
  String get ruleActionRuleSetDesc => 'Reference a rule set';

  @override
  String get ruleActionAndDesc => 'Logical rule AND';

  @override
  String get ruleActionOrDesc => 'Logical rule OR';

  @override
  String get ruleActionNotDesc => 'Logical rule NOT';

  @override
  String get ruleActionSubRuleDesc =>
      'Match into a sub-rule; mind the parentheses';

  @override
  String get ruleActionMatchDesc => 'Match all requests';

  @override
  String get contentNotEmpty => 'Content cannot be empty';

  @override
  String get splitStrategyNotEmpty => 'Split strategy cannot be empty';

  @override
  String get timeout => 'Timeout';

  @override
  String get delayFailed => 'Failed';

  @override
  String invalidSubRule(Object subRule) {
    return '$subRule is an invalid SUB_RULE';
  }

  @override
  String invalidPolicy(Object target) {
    return '$target is an invalid policy';
  }

  @override
  String invalidProxyProvider(Object providerName) {
    return '$providerName is an invalid proxy provider';
  }

  @override
  String invalidRuleSet(Object ruleSet) {
    return '$ruleSet is an invalid rule set';
  }

  @override
  String get invalidNetworkContent => 'Only tcp or udp is supported';

  @override
  String get invalidRangeContent =>
      'Enter numbers or ranges such as 80 or 8000-9000, separated by /';

  @override
  String get invalidDscpContent => 'A DSCP mark cannot exceed 63';

  @override
  String get invalidUnquotedContent =>
      'Content with a comma must be in double quotes';

  @override
  String vpnAddress(Object family) {
    return '$family CIDR';
  }

  @override
  String invalidVpnAddress(Object family) {
    return 'Enter a valid $family address and prefix.';
  }

  @override
  String get vpnAddressHint =>
      'Keep custom addresses outside the fake-ip range.';

  @override
  String get vpnAddressSpace4 => 'IP and DNS (+1) need two usable hosts.';

  @override
  String get vpnAddressSpace6 => 'DNS (+1) falls outside this subnet.';

  @override
  String get invalidCidrContent =>
      'Enter an IP range in CIDR form such as 192.168.0.0/16';

  @override
  String get invalidPortRangeContent =>
      'Enter a port or a range such as 443 or 8000-9000';

  @override
  String get invalidHostContent => 'Enter a domain or an IP address';

  @override
  String get invalidListenContent =>
      'Enter an address and port such as 0.0.0.0:1053';

  @override
  String invalidProxy(Object proxyName) {
    return '$proxyName is an invalid proxy';
  }

  @override
  String get locationPermissionRequired => 'Location permission required';

  @override
  String locationPermissionGuide(Object appName) {
    return '1. Open System Settings > Privacy & Security\n2. Choose Location Services\n3. Find and check $appName in the list';
  }

  @override
  String get ignoreBatteryOptimization => 'Ignore battery optimization';

  @override
  String get onDemand => 'On demand';

  @override
  String get onDemandDesc => 'Runs or pauses by the network you are on.';

  @override
  String get onDemandRun => 'Run';

  @override
  String get onDemandPause => 'Pause';

  @override
  String get otherWifi => 'Other Wi-Fi';

  @override
  String get allWifi => 'All Wi-Fi';

  @override
  String get addWifi => 'Add Wi-Fi';

  @override
  String get wifiName => 'Wi-Fi name';

  @override
  String get cellularNetwork => 'Mobile network';

  @override
  String get wiredNetwork => 'Wired network';

  @override
  String get wifiNameUnknown => 'Cannot read the Wi-Fi name';

  @override
  String get wifiNameUnknownDesc =>
      'The Wi-Fi networks you added take effect once location permission is granted.';

  @override
  String get wifiNameUnknownAlwaysDesc =>
      'The Wi-Fi networks you added take effect once location permission is set to “Allow all the time”.';

  @override
  String pausedOn(Object network) {
    return 'Paused on $network';
  }

  @override
  String get resumesOnLeave => 'Runs again once you leave';

  @override
  String get keepRunning => 'Keep running';

  @override
  String get resumeHere => 'Keep running here';

  @override
  String get resumedOnce => 'Kept running this time';

  @override
  String get resumedUntilLeave => 'On demand again once you leave';

  @override
  String get locationPermissionDeniedMessage =>
      'Reading the Wi-Fi name needs location permission. Turn it on in system settings.';

  @override
  String get suspended => 'Paused';

  @override
  String get resourceUpdateInterval => 'Auto-update interval';

  @override
  String get resourceUpdateIntervalTip =>
      'The auto-update interval must be greater than 0';

  @override
  String get hours => 'hours';

  @override
  String get minutes => 'minutes';

  @override
  String get geoResources => 'Geo';

  @override
  String geoSkipped(Object name) {
    return '$name is already up to date';
  }

  @override
  String secondsCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count seconds',
      one: '1 second',
    );
    return '$_temp0';
  }

  @override
  String proxiesCount(num count, Object label) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$label proxies',
      one: '1 proxy',
    );
    return '$_temp0';
  }

  @override
  String rulesCount(num count, Object label) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$label rules',
      one: '1 rule',
    );
    return '$_temp0';
  }

  @override
  String proxyGroupsCount(num count, Object label) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$label proxy groups',
      one: '1 proxy group',
    );
    return '$_temp0';
  }

  @override
  String get changelogBreaking => 'Breaking changes';

  @override
  String get changelogFeatures => 'New features';

  @override
  String get changelogFixes => 'Bug fixes';

  @override
  String get changelogPerformance => 'Performance';

  @override
  String get changelogReverts => 'Reverts';

  @override
  String get close => 'Close';

  @override
  String get back => 'Back';

  @override
  String get minimize => 'Minimize';

  @override
  String get maximize => 'Maximize';

  @override
  String get unmaximize => 'Restore down';

  @override
  String get pinWindow => 'Pin window';

  @override
  String get unpinWindow => 'Unpin window';

  @override
  String get exitFullScreen => 'Exit full screen';

  @override
  String get torch => 'Flashlight';

  @override
  String get pickFromAlbum => 'Choose from album';

  @override
  String get scrollToSelected => 'Scroll to selected';

  @override
  String viewAllInApp(Object count) {
    return 'View all in app ($count total)';
  }

  @override
  String get showMore => 'Expand';

  @override
  String get showLess => 'Collapse';

  @override
  String get previousMatch => 'Previous match';

  @override
  String get nextMatch => 'Next match';

  @override
  String get clearSearch => 'Clear search';

  @override
  String get noSearchResults => 'No matching results';

  @override
  String get noActiveConnections => 'No active connections';

  @override
  String get noFailedConnections => 'No failed connections';

  @override
  String get noFailedDnsQueries => 'No failed DNS queries';

  @override
  String get noCachedDnsQueries => 'No DNS queries answered from cache';

  @override
  String get noFailedHttpRequests => 'No failed HTTP requests';

  @override
  String get noRewrittenHttpRequests => 'No rewritten HTTP requests';

  @override
  String get showPassword => 'Show password';

  @override
  String get hidePassword => 'Hide password';

  @override
  String get authorize => 'Authorize';

  @override
  String get installedAppsPermissionRequired => 'App list permission required';

  @override
  String get installedAppsPermissionDeniedMessage =>
      'The app list permission was denied. Turn it on in system settings.';

  @override
  String get outboundIp => 'Outbound IP';

  @override
  String get ipAddress => 'IP address';

  @override
  String get ipQualityGood => 'Good';

  @override
  String get ipQualityNormal => 'Normal';

  @override
  String get ipQualityRisky => 'Risky';

  @override
  String get ipType => 'Type';

  @override
  String get ipTypeResidential => 'Residential';

  @override
  String get ipTypeMobile => 'Mobile network';

  @override
  String get ipTypeBusiness => 'Business';

  @override
  String get ipTypeHosting => 'Data center';

  @override
  String get ipFlagProxy => 'Proxy';

  @override
  String get ipFlagVpn => 'VPN';

  @override
  String get ipFlagTor => 'Tor';

  @override
  String get ipFlagAbuser => 'Abuse history';

  @override
  String get ipOrganization => 'Organization';

  @override
  String get ipAsn => 'ASN';

  @override
  String get ipQualitySources => 'Sources';

  @override
  String get ipQualityFailed => 'Couldn\'t determine the IP type';

  @override
  String get ipQualityRetry => 'Check again';

  @override
  String get ipSourceNoType => 'No type';

  @override
  String get ipSourceRateLimited => 'Rate limited';

  @override
  String get ipSourceIpMismatch => 'Different outbound IP';

  @override
  String get ipScore => 'Purity';

  @override
  String get ipScoreBreakdown => 'Score breakdown';

  @override
  String get ipScoreClear => 'None';

  @override
  String ipScoreHits(Object hits, Object total) {
    return '$hits/$total sources';
  }

  @override
  String get ipScoreUnavailable => 'No score';

  @override
  String get ipScoreNoDeductions => 'Nothing deducted';

  @override
  String get hideIp => 'Hide IP';

  @override
  String get editorUnavailable => 'Editor unavailable';

  @override
  String get replace => 'Replace';

  @override
  String get replaceAll => 'Replace all';

  @override
  String get cameraPermissionRequired => 'Camera permission required';

  @override
  String get cameraPermissionDesc =>
      'Allow camera access in system settings, or choose an image from the album.';

  @override
  String get cameraUnavailable => 'Camera unavailable';

  @override
  String get retry => 'Retry';

  @override
  String get invalidProfileQrcode =>
      'This QR code doesn\'t contain a profile link';

  @override
  String get dnsQueries => 'DNS queries';

  @override
  String get recordType => 'Record type';

  @override
  String get answers => 'Answers';

  @override
  String get responseCode => 'Response code';

  @override
  String get error => 'Error';

  @override
  String get initiator => 'Initiator';

  @override
  String get cache => 'Cache';

  @override
  String get yes => 'Yes';

  @override
  String get no => 'No';

  @override
  String get nonTextProviderFile => 'This external resource is not a text file';

  @override
  String get addCustomProxy => 'Add proxy';

  @override
  String get definitionNotMap =>
      'The configuration must be a YAML mapping with a name and a type';

  @override
  String get ruleTextInvalid =>
      'The rule must start with a supported type, such as DOMAIN,example.com,DIRECT';

  @override
  String ruleOptionUnsupported(Object option) {
    return 'The $option option is not supported';
  }

  @override
  String get ruleListInvalid =>
      'The rules must be a YAML list with one rule per item, such as - DOMAIN,example.com,DIRECT';

  @override
  String get shareLinksInvalid => 'No proxy could be read from the links';

  @override
  String shareLinkUnreadable(Object link) {
    return 'No proxy could be read from $link';
  }

  @override
  String proxiesProfileLabel(Object name, Object count) {
    return '$name and others ($count proxies)';
  }

  @override
  String get singleShareLinkOnly =>
      'Enter one link here; edit several from the quick edit of the list';

  @override
  String get username => 'Username';

  @override
  String get emptyFallback => 'Empty fallback';

  @override
  String get defaultSelected => 'Default selection';

  @override
  String get hashByInUser => 'Hash by inbound user';

  @override
  String get appProxiesEmpty => 'No local proxies';

  @override
  String get nodes => 'Nodes';

  @override
  String get localProxies => 'Local proxies';

  @override
  String get customIssueEmptyName => 'The name is empty';

  @override
  String customIssueReservedName(Object name) {
    return '$name is a built-in policy name and cannot be used here';
  }

  @override
  String customIssueDuplicateName(Object name) {
    return 'The name $name is already used by another proxy or proxy group';
  }

  @override
  String customIssueCoreRejected(Object message) {
    return 'The core cannot parse this proxy: $message';
  }

  @override
  String customIssueMissingProxies(Object names) {
    return 'These proxies or policies do not exist: $names';
  }

  @override
  String customIssueMissingProviders(Object names) {
    return 'These proxy providers do not exist: $names';
  }

  @override
  String get customIssueNoProxySource =>
      'No proxies or proxy providers are selected';

  @override
  String customIssueGroupLoop(Object path) {
    return 'Proxy groups reference each other in a loop: $path';
  }

  @override
  String customIssueInvalidEmptyFallback(Object name) {
    return 'The empty fallback must be a proxy, but $name does not exist or is a proxy group';
  }

  @override
  String customIssueInvalidFilter(Object name, Object message) {
    return '$name is not a valid regex: $message';
  }

  @override
  String customIssueMissingDialer(Object name) {
    return 'The dialer proxy $name does not exist';
  }

  @override
  String customIssueDialerLoop(Object proxy, Object target) {
    return '$proxy dials through $target, which leads back to $proxy, so the dial loops';
  }

  @override
  String dialerProxyLoopStopped(Object name) {
    return 'Dialing through $name leads back to the proxy that uses it, so the connection was stopped';
  }

  @override
  String get memoryLowDisconnected =>
      'Memory ran low, so open connections were closed. Retry anything that was interrupted.';

  @override
  String scriptNotification(Object script, Object text) {
    return 'Script $script\n$text';
  }

  @override
  String customIssuesSummary(Object count) {
    return '$count items have problems, and applying this profile may fail';
  }

  @override
  String get providerInUse =>
      'Other profiles use it and will not work properly once it is deleted. Delete it?';

  @override
  String proxiesRemovedTip(Object removed) {
    return 'This deletes $removed, renamed ones included. Profiles that use them will be missing proxies. Apply anyway?';
  }

  @override
  String get fontSize => 'Size';

  @override
  String get large => 'Large';

  @override
  String get extraLarge => 'Extra large';

  @override
  String get switchProfile => 'Switch profile';

  @override
  String get lastUpdated => 'Last updated';

  @override
  String get filters => 'Filters';

  @override
  String get label => 'Label';

  @override
  String get regex => 'Regex';

  @override
  String get matchCase => 'Match case';

  @override
  String get iconSets => 'Icon sets';

  @override
  String get invalidIconSet => 'Not a valid icon set';

  @override
  String get recommendedIcons => 'Suggested';

  @override
  String get localImage => 'Local image';

  @override
  String get iconSetsEmptyTip =>
      'No icon sets yet. Add them in Custom profile resources → Icon sets';

  @override
  String get outbound => 'Outbound';

  @override
  String get strictRoute => 'Strict route';

  @override
  String get congestionController => 'TCP congestion control';

  @override
  String get routeExcludeAddress => 'Route exclude addresses';

  @override
  String get keepAliveIdle => 'TCP keep-alive idle';

  @override
  String get disableKeepAlive => 'Disable TCP keep-alive';

  @override
  String get routingMark => 'Routing mark';

  @override
  String get strictRouteDesc =>
      'With IPv6 off, strict route also blocks this device’s IPv6 connections.';

  @override
  String get initFailed => 'Startup failed';

  @override
  String get initFailedTip =>
      'FlClash ran into an error while starting. If it keeps happening, clearing the data usually lets the app start again.';

  @override
  String get noSharedDirectory =>
      'This app was signed without a usable App Group, so it cannot start. Sign the app and its extensions again with provisioning profiles that include App Groups and Network Extensions.';

  @override
  String get errorDetails => 'Error details';

  @override
  String get stackTrace => 'Stack trace';

  @override
  String get clearDataAndExitTip =>
      'This deletes all profiles, settings, and local data, then closes the app.';

  @override
  String clearDataFailed(Object detail) {
    return 'Couldn\'t clear the data: $detail';
  }

  @override
  String resetSettingsFailed(Object detail) {
    return 'Couldn\'t reset the settings: $detail';
  }

  @override
  String settingsNotCleared(Object error) {
    return 'Clearing the data was interrupted: $error\n\nClose other programs that may be using these settings, then start FlClash again. If that doesn\'t help, restart the computer.';
  }

  @override
  String get bypassPrivateRoute => 'Bypass private addresses';

  @override
  String get disableIcmpForwarding => 'Disable ICMP forwarding';

  @override
  String get disableIcmpForwardingDesc =>
      'With ICMP forwarding disabled, ping no longer shows the real latency.';

  @override
  String get excludeInterface => 'Excluded interfaces';

  @override
  String get includeInterface => 'Included interfaces';

  @override
  String get includeInterfaceDesc =>
      'Once set, excluded interfaces no longer apply.';

  @override
  String get includeUid => 'Included user IDs';

  @override
  String get excludeUid => 'Excluded user IDs';

  @override
  String get excludeSrcPort => 'Excluded source ports';

  @override
  String get excludeDstPort => 'Excluded destination ports';

  @override
  String get udpTimeout => 'UDP timeout';

  @override
  String get udpTimeoutDesc => 'The UDP timeout is in seconds.';

  @override
  String get dnsHijackDesc =>
      'Without this entry, TUN hijacks every DNS query to port 53 (any:53).';

  @override
  String get tunOverrideDesc =>
      'Added entries override every profile; a custom profile’s own entries win.';

  @override
  String get generalOverrideDesc =>
      'Added entries replace every profile’s own setting.';

  @override
  String get generalOverrideTitle => 'Override';

  @override
  String get profileTunSettingsDesc =>
      'Wins over the TUN overrides in network settings.';

  @override
  String settingsCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count settings',
      one: '1 setting',
    );
    return '$_temp0';
  }

  @override
  String sectionsInEffect(Object count) {
    return '$count in effect';
  }

  @override
  String itemsCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
    );
    return '$_temp0';
  }

  @override
  String get caCertificate => 'CA certificate';

  @override
  String get valueSet => 'Set';

  @override
  String get clearText => 'Clear';

  @override
  String get clientCertificate => 'Client certificate';

  @override
  String get clientPrivateKey => 'Client private key';

  @override
  String get additionalPrefix => 'Name prefix';

  @override
  String get additionalSuffix => 'Name suffix';

  @override
  String get skipCertVerify => 'Skip certificate verification';

  @override
  String get ipVersion => 'IP version';

  @override
  String get addFilters => 'Add filters';

  @override
  String failedItem(Object label, Object message) {
    return '$label: $message';
  }

  @override
  String failedCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items failed. Tap to view',
      one: '1 item failed. Tap to view',
    );
    return '$_temp0';
  }

  @override
  String get importConfigInvalid =>
      'This file is not a config that can be imported';

  @override
  String get importConfigReplaceTip =>
      'Importing replaces the proxy groups, rules and settings this profile has now';

  @override
  String get networkName => 'Network name';

  @override
  String get networkSecret => 'Network secret';

  @override
  String get peers => 'Peers';

  @override
  String get virtualIpv4 => 'Virtual IPv4';

  @override
  String get hostname => 'Hostname';

  @override
  String get exitNodes => 'Exit nodes';

  @override
  String get cipher => 'Cipher';

  @override
  String get protocol => 'Protocol';

  @override
  String get protocolParam => 'Protocol parameter';

  @override
  String get obfs => 'Obfuscation';

  @override
  String get obfsParam => 'Obfuscation parameter';

  @override
  String get obfsPassword => 'Obfuscation password';

  @override
  String get obfsMode => 'Obfuscation mode';

  @override
  String get obfsHost => 'Obfuscation host';

  @override
  String get plugin => 'Plugin';

  @override
  String get pluginMode => 'Plugin mode';

  @override
  String get pluginHost => 'Plugin host';

  @override
  String get pluginPath => 'Plugin path';

  @override
  String get pluginUsername => 'Plugin username';

  @override
  String get pluginPassword => 'Plugin password';

  @override
  String get privateKey => 'Private key';

  @override
  String get publicKey => 'Public key';

  @override
  String get privateKeyPassphrase => 'Private key passphrase';

  @override
  String get preSharedKey => 'Pre-shared key';

  @override
  String get transport => 'Transport';

  @override
  String get uploadBandwidth => 'Upload bandwidth';

  @override
  String get downloadBandwidth => 'Download bandwidth';

  @override
  String get protocolVersion => 'Protocol version';

  @override
  String get portHopping => 'Port hopping';

  @override
  String get hopInterval => 'Hop interval';

  @override
  String get congestionControl => 'Congestion control';

  @override
  String get udpRelayMode => 'UDP relay mode';

  @override
  String get certFingerprint => 'Certificate fingerprint';

  @override
  String get certVerifyName => 'Certificate name to verify';

  @override
  String get disableSni => 'Disable SNI';

  @override
  String get serverIp => 'Server IP';

  @override
  String get token => 'Token';

  @override
  String get heartbeatInterval => 'Heartbeat interval (ms)';

  @override
  String get requestTimeout => 'Request timeout (ms)';

  @override
  String get handshakeTimeout => 'Handshake timeout (s)';

  @override
  String get keepAliveInterval => 'Keep-alive interval (ms)';

  @override
  String get persistentKeepalive => 'Persistent keepalive (s)';

  @override
  String get packetEncoding => 'Packet encoding';

  @override
  String get maxUdpPacketSize => 'Max UDP relay packet size';

  @override
  String get encryption => 'Encryption';

  @override
  String get portRange => 'Port range';

  @override
  String get multiplexing => 'Multiplexing';

  @override
  String get hostKey => 'Host keys';

  @override
  String get hostKeyAlgorithms => 'Host key algorithms';

  @override
  String get serverIpRefreshInterval => 'Server IP refresh interval (s)';

  @override
  String get pingInterval => 'Ping interval (s)';

  @override
  String get pingRestartTimeout => 'Ping restart timeout (s)';

  @override
  String get transitionWindow => 'Transition window (s)';

  @override
  String get idleSessionCheckInterval => 'Idle session check interval (s)';

  @override
  String get idleSessionTimeout => 'Idle session timeout (s)';

  @override
  String get minIdleSessions => 'Min idle sessions';

  @override
  String get maxConnections => 'Max connections';

  @override
  String get minStreams => 'Min streams';

  @override
  String get maxStreams => 'Max streams';

  @override
  String get maxOpenStreams => 'Max open streams';

  @override
  String get insecureConcurrency => 'Insecure concurrency';

  @override
  String get maxBytesPerPost => 'Max bytes per POST';

  @override
  String get minPostInterval => 'Min POST interval (ms)';

  @override
  String get maxDatagramFrameSize => 'Max datagram frame size';

  @override
  String get streamReceiveWindow => 'Stream receive window';

  @override
  String get connectionReceiveWindow => 'Connection receive window';

  @override
  String get initialStreamReceiveWindow => 'Initial stream receive window';

  @override
  String get maxStreamReceiveWindow => 'Max stream receive window';

  @override
  String get initialConnectionReceiveWindow =>
      'Initial connection receive window';

  @override
  String get maxConnectionReceiveWindow => 'Max connection receive window';

  @override
  String get disableMtuDiscovery => 'Disable MTU discovery';

  @override
  String get connectionReuse => 'Connection reuse';

  @override
  String get disableReuse => 'Disable connection reuse';

  @override
  String get clientMetadata => 'Client metadata';

  @override
  String get minPacketSize => 'Min packet size';

  @override
  String get maxPacketSize => 'Max packet size';

  @override
  String get handshakeMode => 'Handshake mode';

  @override
  String get trafficPattern => 'Traffic pattern';

  @override
  String get padding => 'Padding';

  @override
  String get tcpOnly => 'TCP only';

  @override
  String get quicVersions => 'QUIC versions';

  @override
  String get forwarding => 'Forwarding';

  @override
  String get rematchName => 'Rematch name';

  @override
  String get subRule => 'Sub-rule';

  @override
  String get keyDirection => 'Key direction';

  @override
  String get dataCiphers => 'Data ciphers';

  @override
  String get fallbackDataCipher => 'Fallback data cipher';

  @override
  String get peerInfo => 'Peer info';

  @override
  String get userKey => 'User key';

  @override
  String get remoteDnsResolve => 'Remote DNS resolution';

  @override
  String get clientFingerprint => 'Client fingerprint';

  @override
  String get requestHeaders => 'Request headers';

  @override
  String transportHeaders(Object transport) {
    return '$transport Headers';
  }

  @override
  String get required => 'Required';

  @override
  String get ageSecretKey => 'Age secret key';

  @override
  String get ageEncryptedProfile => 'Encrypted profile';

  @override
  String get ageSecretKeyRequiredTip =>
      'This profile is encrypted with age and needs an age secret key to decrypt';

  @override
  String get ageSecretKeyInvalid => 'The key format is not correct';

  @override
  String get ageUndecryptable =>
      'Cannot decrypt with this key. Check the key or the file.';

  @override
  String get currentOutboundDesc =>
      'Holds the start button and can\'t be removed';

  @override
  String get running => 'Running';

  @override
  String get root => 'Root';

  @override
  String get notRunning => 'Not running';

  @override
  String trafficPeak(Object value) {
    return 'Peak $value';
  }

  @override
  String trafficTotal(Object value) {
    return 'Total $value';
  }

  @override
  String get ipQuality => 'Quality';

  @override
  String get ipTypeResidentialShort => 'Home';

  @override
  String get ipTypeMobileShort => 'Mobile';

  @override
  String get ipTypeBusinessShort => 'Office';

  @override
  String get ipTypeHostingShort => 'Server';

  @override
  String get ipQualityGoodShort => 'Good';

  @override
  String get ipQualityNormalShort => 'Normal';

  @override
  String get ipQualityRiskyShort => 'Risky';

  @override
  String get ipTypeUnknown => 'Unknown type';

  @override
  String get tapIconToRetry => 'Tap the icon to retry';

  @override
  String get networkTakeover => 'Traffic takeover';

  @override
  String portValue(Object port) {
    return 'Port $port';
  }

  @override
  String serviceAbnormalCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count issues',
      one: '1 issue',
    );
    return '$_temp0';
  }

  @override
  String get serviceAllAvailable => 'All available';

  @override
  String get serviceShownOnDashboard => 'Shown on the dashboard';

  @override
  String groupTimeoutCount(Object count) {
    return '$count timed out';
  }

  @override
  String get groupCountUnit => 'groups';

  @override
  String groupCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count groups',
      one: '1 group',
    );
    return '$_temp0';
  }

  @override
  String get configInvalid => 'Config error';

  @override
  String get providerNotDownloaded => 'Not downloaded';

  @override
  String get providerAwaitsStart => 'Updates after start';

  @override
  String get proxyGroupsShort => 'Groups';

  @override
  String profileExpiresIn(Object date, num days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days',
      one: '1 day',
    );
    return 'Expires $date, $_temp0 left';
  }

  @override
  String profileDaysLeft(num days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days left',
      one: '1 day left',
    );
    return '$_temp0';
  }

  @override
  String get target => 'Target';

  @override
  String get outboundExit => 'Exit';

  @override
  String get duration => 'Duration';

  @override
  String get traffic => 'Traffic';

  @override
  String get initiatorShort => 'From';

  @override
  String get result => 'Result';

  @override
  String get elapsed => 'Took';

  @override
  String get connectionStats => 'Connection stats';

  @override
  String get connectionStatsDesc =>
      'Live connections, recent requests and DNS queries';

  @override
  String get memoryInfoDesc => 'Memory the app and the core use';

  @override
  String get dashboardSwitchDesc => 'Switch';

  @override
  String get done => 'Done';

  @override
  String get dashboardAddableSection => 'Available to add';

  @override
  String get statusCardSettings => 'Status card settings';

  @override
  String get statusExitAddress => 'Exit IP check';

  @override
  String get statusExitAddressDesc =>
      'When off, the card shows the run time, profile and outbound mode';

  @override
  String get statusStyleClassic => 'Classic';

  @override
  String get statusStyleBloom => 'Bloom';

  @override
  String dashboardReplaceCard(Object name) {
    return 'Replace $name';
  }

  @override
  String customImportSkipped(num count, Object items) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
    );
    return 'Skipped $_temp0:\n$items';
  }

  @override
  String get autoInclude => 'Auto-include';

  @override
  String get allProfileProxies => 'All proxies of this profile';

  @override
  String get allAddedProxyProviders => 'All added proxy providers';

  @override
  String get clearDnsCache => 'Clear DNS cache';

  @override
  String get dnsCacheCleared => 'DNS cache cleared';

  @override
  String get clearDnsCacheFailed => 'Failed to clear DNS cache';

  @override
  String get select => 'Select';

  @override
  String get preferred => 'Preferred';

  @override
  String get addToLocalProxies => 'Add to local proxies';

  @override
  String addedToLocalProxies(Object name) {
    return 'Added $name to local proxies';
  }

  @override
  String alreadyInLocalProxies(Object name) {
    return '$name is already in local proxies';
  }

  @override
  String get mitm => 'MITM';

  @override
  String get httpsDecryption => 'HTTPS decryption';

  @override
  String get httpCapture => 'HTTP capture';

  @override
  String get httpCaptureNoHosts =>
      'Nothing is recorded until hosts are added under Hostname.';

  @override
  String get httpCaptureLimit => 'Maximum records';

  @override
  String get httpRequests => 'HTTP requests';

  @override
  String httpRequestCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count HTTP requests',
      one: '1 HTTP request',
    );
    return '$_temp0';
  }

  @override
  String latestHttpRequest(String request) {
    return 'Latest $request';
  }

  @override
  String get httpRequestsMissing =>
      'Requests made before capture was on, or since cleared, are not listed.';

  @override
  String get noHttpRequests => 'No requests yet';

  @override
  String get httpRequestCleared => 'This request is no longer kept';

  @override
  String get httpCaptureOff => 'Capture is off';

  @override
  String get inProgress => 'In progress';

  @override
  String get method => 'Method';

  @override
  String get originalUrl => 'Original URL';

  @override
  String get httpTiming => 'Timing';

  @override
  String get httpWaiting => 'Waiting';

  @override
  String get httpReceiving => 'Receiving';

  @override
  String get requestBody => 'Request body';

  @override
  String get response => 'Response';

  @override
  String get responseBody => 'Response body';

  @override
  String get responseHeaders => 'Response headers';

  @override
  String get matchedRules => 'Matched rules';

  @override
  String get overview => 'Overview';

  @override
  String get viewAll => 'View all';

  @override
  String get copyAsBase64 => 'Copy as Base64';

  @override
  String get copyAsCurl => 'Copy as cURL';

  @override
  String get closeConnection => 'Close connection';

  @override
  String get copyHost => 'Copy host';

  @override
  String get copyDestination => 'Copy destination';

  @override
  String get copyRequest => 'Copy request';

  @override
  String get copyResponse => 'Copy response';

  @override
  String get copyResponseBody => 'Copy response body';

  @override
  String get httpBodyProtobufGuess =>
      'Read without its schema, so the field types are guesses.';

  @override
  String get exportHar => 'Export HAR';

  @override
  String get mitmAddRejectRule => 'Add a reject rule';

  @override
  String get mitmAddMapLocalRule => 'Add a map local rule';

  @override
  String get httpExportPrivateTitle => 'Contains private data';

  @override
  String get httpExportPrivate =>
      'A request can carry cookies, tokens, passwords and form contents. Check what you share, and with whom.';

  @override
  String get mitmRuleCopiedForStash =>
      'This module is a Stash override, so the rule was copied for you to add by hand.';

  @override
  String get binaryData => 'Binary data';

  @override
  String get httpBodyNotKept => 'Not recorded while memory was short.';

  @override
  String get httpBodyTruncated => 'Only the start of this body was recorded.';

  @override
  String httpBodyUndecoded(Object encoding) {
    return 'Could not decode $encoding, so this is the data as it was sent.';
  }

  @override
  String get mitmEnableTip =>
      'FlClash will be able to read everything sent to the decrypted hosts, cookies and passwords included.';

  @override
  String get generateCertificate => 'Generate certificate';

  @override
  String get regenerateCertificate => 'Regenerate certificate';

  @override
  String get regenerateCertificateTip =>
      'The new certificate replaces the current one. Every other device that trusts the current one has to install the new one.';

  @override
  String get exportCertificate => 'Export certificate';

  @override
  String get installCertificate => 'Install to system';

  @override
  String get installCertificateSuccess => 'Certificate installed';

  @override
  String validUntil(Object date) {
    return 'Valid until $date';
  }

  @override
  String get mitmCertificateExportTip =>
      'Export it and trust it on the devices you want to decrypt.';

  @override
  String get mitmTrustReady => 'Trusted';

  @override
  String get mitmTrustUntrusted => 'Not fully trusted';

  @override
  String get mitmTrustNotInstalled => 'Not installed';

  @override
  String get mitmCertificateUntrusted => 'Certificate not trusted';

  @override
  String get mitmTrustChecking => 'Checking…';

  @override
  String get mitmCertificateAndroidReadyTip =>
      'Only apps that trust user certificates, mostly browsers, are decrypted.';

  @override
  String get mitmAndroidRootDesc =>
      'Without root, only apps that trust user certificates are decrypted.';

  @override
  String get mitmCertificateLinuxTip =>
      'Flatpak browsers need the exported certificate imported by hand.';

  @override
  String mitmCertutilMissing(Object command) {
    return 'Chrome and Firefox keep their own certificate stores, which need certutil: $command';
  }

  @override
  String mitmMissingStores(Object stores) {
    return 'Not yet in: $stores';
  }

  @override
  String get httpRequestsReadFailed => 'Couldn\'t read the requests';

  @override
  String get requestBodyReadFailed => 'Couldn\'t read the request body';

  @override
  String get responseBodyReadFailed => 'Couldn\'t read the response body';

  @override
  String mitmGrpcOverLimit(Object size) {
    return 'Inflates past $size MB; shown compressed';
  }

  @override
  String mitmUntrustedStores(Object stores) {
    return 'Installed but not trusted in: $stores';
  }

  @override
  String get mitmSystemStoreFailed =>
      'Adding the certificate to the system\'s trusted roots failed';

  @override
  String get mitmRootUntilReboot =>
      'Install the certificate again after the device restarts.';

  @override
  String get mitmRootPendingReboot =>
      'The certificate takes effect after the device restarts.';

  @override
  String get mitmInstallSystemCaTip =>
      'The certificate goes into the system\'s trusted certificates as the root module FlClash MITM CA. Anyone holding its private key could decrypt this device\'s HTTPS traffic.';

  @override
  String get mitmInstallUserCaTip =>
      'Without root it can only be a user certificate. Only apps that trust user certificates, mostly browsers, are decrypted; other apps fail on the hosts you list.';

  @override
  String mitmCertificateSavedTip(Object fileName) {
    return 'Saved $fileName to Downloads. Install it in Settings under Security › Encryption & credentials › Install a certificate › CA certificate.';
  }

  @override
  String get openSettings => 'Open settings';

  @override
  String mitmRemoveOldCertificateTip(Object name) {
    return 'Remove the old certificate, $name, in Settings under Security › Encryption & credentials › Trusted credentials › User, then install the new one.';
  }

  @override
  String mitmOldCertificateLeftTip(Object name) {
    return 'The old certificate, $name, could not be removed. Remove it from the trusted roots yourself.';
  }

  @override
  String mitmOldSystemCertificateLeftTip(Object name) {
    return 'The old certificate, $name, is still among the system\'s trusted CAs. Allow FlClash root access in your root manager and regenerate, or remove the FlClash MITM CA module there and restart.';
  }

  @override
  String get removeCertificate => 'Remove certificate';

  @override
  String get removeCertificateSuccess => 'Certificate removed';

  @override
  String get mitmSystemStoreRemoveFailed =>
      'Removing the certificate from the system\'s trusted roots failed';

  @override
  String get mitmRemoveInSettings => 'Remove in Settings';

  @override
  String mitmRemoveUserCertificateTip(Object name) {
    return 'Remove $name in Settings under Security › Encryption & credentials › Trusted credentials › User.';
  }

  @override
  String get mitmCannotRemove => 'Can\'t remove';

  @override
  String get mitmRemoveSystemCertificateTip =>
      'Allow FlClash root access in your root manager and try again, or remove the FlClash MITM CA module there and restart.';

  @override
  String get mitmDecryptHost => 'Decrypt this host';

  @override
  String mitmDecryptHostTip(Object host) {
    return 'Add $host to the hostname list? FlClash can then read what is sent to it, cookies and passwords included.';
  }

  @override
  String get mitmClientRefusedCertificate =>
      'The app refused the certificate. It may not be installed, or the app may accept only its own. Install the certificate, or exclude this host.';

  @override
  String get mitmExcludeHost => 'Exclude from decryption';

  @override
  String mitmExcludeHostTip(Object host) {
    return 'Stop decrypting $host?';
  }

  @override
  String get urlRewrite => 'URL rewrite';

  @override
  String get headerRewrite => 'Header rewrite';

  @override
  String get bodyRewrite => 'Body rewrite';

  @override
  String get mapLocal => 'Map local';

  @override
  String get requestBodyMock => 'Request body mock';

  @override
  String get clientSourceAddress => 'Client addresses';

  @override
  String get skipVerifyHostname => 'Hosts without certificate checks';

  @override
  String get mitmModules => 'Modules';

  @override
  String get mitmModule => 'Module';

  @override
  String get mitmModuleInvalid =>
      'This is not a Surge module, a Loon plugin, a Quantumult X snippet or a Stash override';

  @override
  String get arguments => 'Arguments';

  @override
  String get mitmRoutingRules => 'Routing rules';

  @override
  String get mitmIgnoredLines => 'Ignored lines';

  @override
  String get mitmModuleRulesDesc => 'Matched before the profile’s rules.';

  @override
  String get mitmRequestRulesDesc =>
      'URL-REGEX and USER-AGENT rules run as URL rewrites, on HTTPS only for listed hosts.';

  @override
  String mitmActionModule(Object module) {
    return 'From $module';
  }

  @override
  String mitmModuleSystemTip(Object system) {
    return 'Written for $system; some lines may not match apps on this device.';
  }

  @override
  String mitmModuleRequirementTip(Object requirement) {
    return 'The module requires $requirement, which this device does not meet; it may not work as intended.';
  }

  @override
  String mitmModuleRequirementUnknownTip(Object requirement) {
    return 'The module requires $requirement. Whether this device meets it cannot be told, so the module is not in effect.';
  }

  @override
  String currentProfileOnly(Object name) {
    return 'Applies only to the current profile “$name”';
  }

  @override
  String get mitmModuleRiskTitle => 'Turn on this module?';

  @override
  String get mitmNetworkRisk =>
      'While on, it overrides these network settings.';

  @override
  String mitmSkipVerifyRisk(Object hosts) {
    return 'Turning it on stops checking the certificates of these hosts\' servers, so a server posing as one of them goes unnoticed: $hosts';
  }

  @override
  String mitmClientSourceRisk(Object addresses) {
    return 'It decrypts only for these clients: $addresses. With TUN on, this device\'s apps reach FlClash from the TUN\'s address, so they may be left out.';
  }

  @override
  String get mitmClientSourceTunTip =>
      'With TUN on, include its address to decrypt this device’s apps.';

  @override
  String get mitmNetworkChanges => 'Network settings';

  @override
  String mitmChangeReplace(Object values) {
    return 'Replaced with $values';
  }

  @override
  String mitmChangeInsert(Object values) {
    return 'Adds $values first';
  }

  @override
  String mitmChangeAppend(Object values) {
    return 'Adds $values';
  }

  @override
  String get mitmChangeOverridesYours => 'Goes over your setting';

  @override
  String mitmChangeReplacedBy(Object module) {
    return 'Overridden by the module $module';
  }

  @override
  String mitmSkipSection(Object section) {
    return 'The [$section] section is not supported';
  }

  @override
  String get mitmSkipSetting => 'This setting is not supported';

  @override
  String get mitmSkipScriptType => 'This script type is not supported';

  @override
  String get mitmSkipRule => 'This rule type is not supported';

  @override
  String get mitmSkipFinalRule =>
      'Module rules go first, so a final rule would hide every rule after it';

  @override
  String get mitmSkipDeviceRule =>
      'This rule needs device or network details FlClash cannot read';

  @override
  String get mitmSkipRequirement =>
      'This line’s requirement is not met on this device';

  @override
  String get mitmSkipManagedCa =>
      'FlClash manages the CA certificate; a module cannot change it';

  @override
  String get mitmSkipProxies =>
      'A module cannot change proxies or proxy groups';

  @override
  String get mitmSkipAppOnly =>
      'A feature of the app this was written for that FlClash does not have';

  @override
  String get mitmSkipReflect =>
      'FlClash cannot send packets back to their sender';

  @override
  String get mitmSkipSkipVerifyAll =>
      'Certificate checks are not turned off for every host';

  @override
  String get mitmSkipRelativeData =>
      'The file this line names is not attached; use a URL or attach it';

  @override
  String get mitmSkipUnreadable => 'This line cannot be read';

  @override
  String get mitmSkipNoSection => 'This line is outside any section';

  @override
  String get mitmSkipRequirementUnreadable =>
      'Whether this line’s requirement is met cannot be told';

  @override
  String get mitmSkipPolicy => 'This rule’s policy names nothing';

  @override
  String get mitmSkipNestedRuleSet =>
      'A rule set cannot include another rule set';

  @override
  String get mitmSkipCondition => 'This condition cannot be tested';

  @override
  String get mitmSkipRuntimeValue =>
      'This line needs a value only the request at hand has';

  @override
  String get mitmResources => 'Remote files';

  @override
  String get mitmResourceOk => 'Downloaded';

  @override
  String get mitmResourceFetching => 'Downloading';

  @override
  String get mitmResourceMissing => 'Not downloaded yet';

  @override
  String get mitmFetchDns =>
      'Download failed: the host name could not be resolved';

  @override
  String get mitmFetchTls =>
      'Download failed: the secure connection could not be set up';

  @override
  String get mitmFetchTimeout => 'Download failed: the server took too long';

  @override
  String get mitmFetchConnection => 'Download failed: the connection was lost';

  @override
  String get mitmFetchOther => 'Download failed';

  @override
  String get mitmResourcesFetch => 'Download again';

  @override
  String mitmFetchHttp(int status) {
    return 'Download failed: the server answered $status';
  }

  @override
  String get mitmAddLocalFile => 'Add a local file';

  @override
  String get mitmNewModule => 'New module';

  @override
  String get mitmEditModuleUrl => 'Edit URL';

  @override
  String get mitmModuleUrl => 'Subscription URL';

  @override
  String updatedAgo(Object time) {
    return 'Updated $time';
  }

  @override
  String get mitmModuleUpdating => 'Updating…';

  @override
  String invalidCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count invalid',
      one: '1 invalid',
    );
    return '$_temp0';
  }

  @override
  String get mitmAllFiles => 'All files';

  @override
  String get mitmAllScripts => 'All scripts';

  @override
  String get mitmAttachments => 'Attachments';

  @override
  String get mitmAttachmentsDesc =>
      'Lines refer to attachments by file name, as in script-path=a.js.';

  @override
  String mitmFileTooLarge(Object size) {
    return 'The file is larger than $size MB';
  }

  @override
  String get mitmSkipDisabled => 'Turned off by an argument';

  @override
  String get mitmSkipEvent => 'This event is not supported';

  @override
  String get mitmRunScript => 'Run now';

  @override
  String get mitmScriptCron => 'Scheduled';

  @override
  String get mitmScriptEvent => 'Event';

  @override
  String get mitmScriptGeneric => 'Generic';

  @override
  String get mitmScriptDns => 'DNS';

  @override
  String get mitmExcluded => 'Excluded';

  @override
  String get mitmScriptNoOutput => 'The script finished without output';

  @override
  String get mitmScriptRiskTitle => 'Run this module\'s scripts?';

  @override
  String get mitmModulesTurnedOff => 'Modules turned off';

  @override
  String mitmModuleTurnedOffDesc(Object name) {
    return 'An update to $name brought scripts or network changes you have not agreed to';
  }

  @override
  String mitmModulesTurnedOffDesc(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count modules got updates with scripts or network changes you have not agreed to',
    );
    return '$_temp0';
  }

  @override
  String get mitmScriptRisk =>
      'Its scripts read and change the traffic of the hosts they match, cookies and tokens included, and can send requests of their own. Turn it on only if you trust where it comes from. Once on, its updates take effect without asking again.';

  @override
  String get mitmModuleUnreadableRisk =>
      'The module file could not be read, so what it changes is unknown. Turn it on only if you trust where it comes from.';

  @override
  String get mitmModuleHostsUnread => 'Couldn\'t read this module\'s hosts';

  @override
  String mitmModuleReadFailed(Object error) {
    return 'Couldn\'t read: $error';
  }

  @override
  String get mitmModuleFileMissing => 'Module file not found';

  @override
  String get skipServerCertVerify => 'Skip server certificate verification';

  @override
  String get blockQuic => 'Block QUIC';

  @override
  String get http2 => 'HTTP/2';

  @override
  String get decryptUntrusted => 'Decrypt without local trust';

  @override
  String invalidOfCount(Object invalid, Object total) {
    return '$invalid of $total invalid';
  }

  @override
  String get downloadingUpdate => 'Downloading update';

  @override
  String get updateFailed => 'Update failed';

  @override
  String get configNotApplied => 'The configuration could not be applied';

  @override
  String get stopFailed => 'Could not stop';

  @override
  String get actionFailed => 'The action failed';

  @override
  String get updateDownloadTest => 'Update download test';

  @override
  String get updateDownloadStarted =>
      'Downloading the update. Follow its progress on the dashboard.';

  @override
  String get updateReady => 'Update ready';

  @override
  String get updateReadyTip => 'The update has downloaded. Tap to install it.';

  @override
  String get stopUpdateDownloadTip => 'Stop downloading the update?';

  @override
  String get forceRestartCoreAsk => 'Force restart the core?';

  @override
  String get stopUpdateDownloadDesc => 'What has downloaded is deleted';

  @override
  String get stopDownload => 'Stop';

  @override
  String get updateInstallFailed =>
      'The update could not be installed. You can download it from the release page instead.';

  @override
  String get updateInstallPermissionRequired => 'Permission needed';

  @override
  String get updateInstallPermissionDesc =>
      'Turn on \"Install unknown apps\" for FlClash in system settings, then come back and install the update.';

  @override
  String get updateNotVerified =>
      'The downloaded update could not be verified.';

  @override
  String get updateRestartTip =>
      'FlClash closes to install the update and opens again when it is done.';

  @override
  String get updateDownloadFailed => 'The update could not be downloaded.';

  @override
  String get updateFileMissing =>
      'The update file is not in the release. Download it from the release page.';

  @override
  String get defaultNameserverDesc =>
      'Resolves the hostnames of the other DNS servers. Use IP addresses only.';

  @override
  String get nameserverDesc =>
      'The default DNS servers, such as 223.5.5.5, tls://1.1.1.1 or https://dns.google/dns-query.';

  @override
  String get fallbackDesc =>
      'Used instead of Nameserver when the fallback filter treats its answer as polluted.';

  @override
  String get proxyServerNameserverDesc =>
      'Resolves proxy server hostnames only.';

  @override
  String get proxyServerNameserverPolicyDesc =>
      'Matching proxy server hostnames use the DNS server given here instead of Proxy Server Nameserver.';

  @override
  String get directNameserverDesc =>
      'Resolves domains for connections that go direct.';

  @override
  String get nameserverPolicyDesc =>
      'Matching domains use the DNS server given here instead of Nameserver and Fallback.';

  @override
  String get fakeipFilterDesc =>
      'These domains get real IPs instead of Fake-IPs. In whitelist mode, only they get Fake-IPs.';

  @override
  String get fallbackFilterGeositeDesc =>
      'Domains in these GeoSite categories are resolved by Fallback directly.';

  @override
  String get fallbackFilterIpcidrDesc =>
      'When Nameserver returns an IP in these ranges, the Fallback answer is used.';

  @override
  String get fallbackFilterDomainDesc =>
      'These domains are resolved by Fallback directly.';

  @override
  String get liveStatus => 'Live status';

  @override
  String get coreStopped => 'Core stopped';

  @override
  String get coreStoppedDesc => 'The app lost its connection to the core';

  @override
  String coreStoppedWithReason(Object reason) {
    return 'The app lost its connection to the core: $reason';
  }

  @override
  String get coreOutdatedTip =>
      'The core is not the version this app came with. Restart the core.';

  @override
  String get hostStopped =>
      'FlClash’s background process stopped. Restart FlClash to continue';

  @override
  String get coreUnavailableTip =>
      'The core is not running. Try again once it has started.';

  @override
  String storageFailed(Object error) {
    return 'Couldn\'t read or save the app\'s data: $error';
  }

  @override
  String mixedPortReset(Object value, Object port) {
    return 'The mixed port cannot be $value, so it was set back to $port';
  }

  @override
  String get restartCore => 'Restart core';

  @override
  String get installUpdate => 'Install update';

  @override
  String liveStatusPosition(Object index, Object count) {
    return '$index of $count';
  }

  @override
  String get coreStarting => 'Starting core';

  @override
  String get coreStartingDesc => 'Connecting to the core';

  @override
  String get coreRunning => 'Core running';

  @override
  String get coreRunningDesc => 'The app is connected to the core';

  @override
  String get forceRestartCore => 'Force restart';

  @override
  String get configWarnings => 'Config warnings';

  @override
  String configWarningsCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count warnings from loading the config',
      one: '1 warning from loading the config',
    );
    return '$_temp0';
  }

  @override
  String configWarningNodes(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count nodes',
      one: '1 node',
    );
    return '$_temp0';
  }

  @override
  String configWarningPlaces(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count places',
      one: '1 place',
    );
    return '$_temp0';
  }

  @override
  String get httpPort => 'HTTP port';

  @override
  String get dnsServer => 'DNS server';

  @override
  String get skippedRules => 'Rules skipped';

  @override
  String get skippedRulesDesc =>
      'The current config has no such rule set or sub-rule, so these rules you added have no effect. One that rejects blocks nothing, and the traffic goes on to the rules after it. They return once the config has it again.';

  @override
  String lacksRuleSet(Object name) {
    return 'No rule set $name';
  }

  @override
  String lacksSubRule(Object name) {
    return 'No sub-rule $name';
  }

  @override
  String get unloadedRuleSets => 'Rule sets not loaded';

  @override
  String unloadedRuleSetsDesc(Object names) {
    return 'Rules that use $names have no effect.';
  }

  @override
  String get serviceFaults => 'Services not started';

  @override
  String serviceFaultsCount(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count services did not start',
      one: '1 service did not start',
    );
    return '$_temp0';
  }

  @override
  String get faultAddressInUse => 'The address is already in use.';

  @override
  String get faultAddressNotAvailable =>
      'The address is not available on this device.';

  @override
  String get faultPermissionDenied => 'Permission denied.';

  @override
  String get tunStartFailed =>
      'TUN could not start and will not be tried again in this run.';

  @override
  String get tunnelPermissionNotGranted =>
      'VPN permission was not granted, so the VPN did not start.';

  @override
  String get vpnPermissionNotGranted =>
      'VPN permission was not granted. An always-on VPN set for another app also blocks it.';

  @override
  String get vpnServiceStartFailed => 'The VPN service could not start.';

  @override
  String get requestPath => 'Path';

  @override
  String get statusCode => 'Status code';

  @override
  String get contentKind => 'Type';

  @override
  String get httpRewritten => 'Rewritten';

  @override
  String get httpAnswerReject => 'Rejected';

  @override
  String get httpAnswerRedirect => 'Redirected';

  @override
  String get httpAnswerScript => 'Script response';

  @override
  String get httpBodyText => 'Text';

  @override
  String get httpBodyImage => 'Image';

  @override
  String get regexReplace => 'Regex replace';

  @override
  String get owningConnection => 'Connection';

  @override
  String httpConditionShows(String count) {
    return 'Requests shown: $count';
  }

  @override
  String httpConditionValuesIn(String field) {
    return '$field in the list';
  }

  @override
  String get portableMode => 'Portable mode';

  @override
  String get portableModeDesc =>
      'Keep app data in the data/clash folder next to the app so a moved install keeps its profiles. Switching restarts the app.';

  @override
  String get portableModeEnableConfirm =>
      'Enable portable mode? Data will live in the data/clash folder next to the app. If that folder has no data yet, it is copied from the system directory once. The app restarts to apply this.';

  @override
  String get portableModeDisableConfirm =>
      'Disable portable mode? After the restart the app uses the system data directory again. Data already in the app folder is left in place.';

  @override
  String get portableModeFailed =>
      'Couldn\'t switch portable mode. The app folder may not be writable.';

  @override
  String get enableTailscale => 'Enable Tailscale';

  @override
  String get tailnetProxy => 'Upstream proxy';

  @override
  String get tailnetProxyNoProfile => 'Select a profile to set a proxy.';

  @override
  String get tailnetSettings => 'Tailscale settings';

  @override
  String get tailnetViewStatus => 'View Tailscale status';

  @override
  String get tailnetThisDevice => 'This device';

  @override
  String get tailnetWaiting => 'Waiting for service';

  @override
  String get tailnetLoginFailed => 'Sign-in failed';

  @override
  String get tailnetNewLink => 'Get a new link';

  @override
  String get tailnetStartHint =>
      'It connects automatically when FlClash starts.';

  @override
  String get tailnetSuspendedDesc =>
      'It connects automatically when FlClash is no longer paused.';

  @override
  String get tailnetFailureHint =>
      'Check your network connection and control server address.';

  @override
  String get tailnetWatchFailed => 'Could not read the network status';

  @override
  String get tailnetEmpty => 'No other devices';

  @override
  String get tailnetPeerGone => 'This device is no longer available.';

  @override
  String get tailnetCurrentExit => 'Current exit';

  @override
  String get tailnetExitOption => 'Can be an exit';

  @override
  String tailnetRouteCount(Object count) {
    return 'Subnet routes ($count)';
  }

  @override
  String get tailnetNoExit => 'No exit node';

  @override
  String get tailnetUnavailable => 'Unavailable';

  @override
  String get tailnetNoCandidates => 'No available devices';

  @override
  String tailnetSwitching(Object name) {
    return 'Switching to $name…';
  }

  @override
  String tailnetSavedExit(Object name) {
    return 'Saved exit node: $name';
  }

  @override
  String get tailnetCheckExit =>
      'Check the current exit node before trying again.';

  @override
  String get tailnetRouting => 'Routing';

  @override
  String get tailnetInboundPorts => 'Inbound ports';

  @override
  String get tailnetInboundPortsNote =>
      'Devices on your tailnet can reach these ports of this device through its Tailscale address.';

  @override
  String get tailnetInboundPortInvalid =>
      'Enter ports from 1 to 65535, separated by commas.';

  @override
  String get tailnetInboundTcpReserved => 'TCP port 1 is used by Tailscale.';

  @override
  String get tailnetOfficial => 'Tailscale';

  @override
  String get tailnetBrowser => 'Sign in with a browser';

  @override
  String get tailnetChange => 'Change Tailscale settings?';

  @override
  String get tailnetTurnOff => 'Turn off Tailscale?';

  @override
  String get tailnetReconnect => 'Change and reconnect';

  @override
  String get tailnetReconnectTip => 'Tailscale will disconnect and reconnect.';

  @override
  String get tailnetMayInterrupt =>
      'This may interrupt the current Tailscale connection.';

  @override
  String get tailnetJoinAgain =>
      'You may need to sign in or request approval again.';

  @override
  String get tailnetStopTip => 'Any active Tailscale connection will end.';

  @override
  String get tailnetSignInAgain => 'You may need to sign in again.';

  @override
  String get tailnetSend => 'Sent';

  @override
  String get tailnetReceive => 'Received';

  @override
  String get tailnetOff => 'Off';

  @override
  String get tailnetIdle => 'Connects once started';

  @override
  String get needsSignIn => 'Sign-in needed';

  @override
  String get needsApproval => 'Awaiting approval';

  @override
  String get tailnetFailed => 'Error';

  @override
  String get meshTunOffNote =>
      'Without TUN, only apps that use the proxy can reach this network.';

  @override
  String get signIn => 'Sign in';

  @override
  String get exitNode => 'Exit node';

  @override
  String get acceptSubnetRoutes => 'Accept subnet routes';

  @override
  String get meshDevices => 'Devices';

  @override
  String onlineOfTotal(Object online, Object total) {
    return '$online/$total online';
  }

  @override
  String get meshExitNodeNote =>
      'The exit node only carries traffic that rules or proxy groups send to TAILSCALE.';

  @override
  String get meshNoExitNodeNote =>
      'Rules and proxy groups can only pick TAILSCALE once an exit node is selected.';

  @override
  String get deviceName => 'Device name';

  @override
  String get controlServer => 'Control server';

  @override
  String get authKey => 'Auth key';

  @override
  String optionalUsesNamed(Object name) {
    return 'Optional, empty uses $name';
  }

  @override
  String get optionalUsesOfficialControl =>
      'Optional, empty uses official Tailscale';

  @override
  String get ephemeralDevice => 'Ephemeral device';

  @override
  String get signOut => 'Sign out';

  @override
  String get signOutTailscaleTip =>
      'This device leaves the tailnet until you sign in again.';

  @override
  String get signOutTailscaleKeyKept => 'The auth key is kept.';

  @override
  String onlineDevices(Object count) {
    return 'Online $count';
  }

  @override
  String offlineDevices(Object count) {
    return 'Offline $count';
  }

  @override
  String lastSeenAt(Object time) {
    return 'Last seen $time';
  }

  @override
  String get subnetRoutes => 'Subnet routes';

  @override
  String get keyExpiry => 'Key expiry';

  @override
  String get ping => 'Ping';

  @override
  String pingRelayed(Object via) {
    return 'Relayed via $via';
  }

  @override
  String get tailnetConnectedTitle => 'Tailscale connected';

  @override
  String get tailnetConnectingTitle => 'Connecting to Tailscale';

  @override
  String get tailnetSignInTitle => 'Sign in to Tailscale';

  @override
  String get tailnetSignInDesc =>
      'It connects once you finish signing in in the browser.';

  @override
  String get tailnetSignInPending => 'Getting sign-in link…';

  @override
  String get tailnetSignInWithKey => 'Sign in with auth key';

  @override
  String get tailnetApprovalTitle => 'Waiting for admin approval';

  @override
  String get tailnetApprovalDesc =>
      'You are signed in. It connects once an admin approves this device.';

  @override
  String get tailnetFailedTitle => 'Tailscale could not connect';

  @override
  String get notSignedIn => 'Not signed in';

  @override
  String thisDeviceAddress(Object address) {
    return 'This device $address';
  }

  @override
  String exitNodeNamed(Object name) {
    return 'Exit node: $name';
  }

  @override
  String get trustSubscription => 'Trust this subscription';

  @override
  String get trustSubscriptionDesc =>
      'A trusted subscription keeps its inbounds, which may be open to your local network without authentication.';

  @override
  String ignoredInbounds(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count inbounds of this subscription were ignored. You can trust the subscription in its settings.',
      one:
          '1 inbound of this subscription was ignored. You can trust the subscription in its settings.',
    );
    return '$_temp0';
  }

  @override
  String get profileResources => 'Profile resources';

  @override
  String get resourcesBasic => 'Basic';

  @override
  String get resourcesAdvanced => 'Advanced';

  @override
  String get coreGroup => 'Core';

  @override
  String get mitmTrustUnknown => 'Status unknown';

  @override
  String get certificate => 'Certificate';

  @override
  String get mitmNoCertificateTip =>
      'Decrypting HTTPS needs a root certificate that FlClash generates on this device.';

  @override
  String get mitmRunStaleTip =>
      'The VPN may still be using the old certificate. Restart the VPN.';

  @override
  String get mitmIosInstallSteps =>
      'A Safari page opens and asks whether to download a profile. Allow it, then close the page.';

  @override
  String mitmIosRemainingSteps(Object name) {
    return '1. On the first page of Settings, tap Profile Downloaded and install $name within 8 minutes.\n2. In Settings › General › About › Certificate Trust Settings, turn on full trust for $name.\n\nWith Stolen Device Protection on, install it at a familiar location.';
  }

  @override
  String get mitmIosSettingsBackNote =>
      'If Settings opens at this app\'s page, go back to its first page.';

  @override
  String mitmIosRemoveSteps(Object name) {
    return 'If you installed $name, open it in Settings › General › VPN & Device Management and remove it there.';
  }

  @override
  String get mitmIosDownloadFailed =>
      'The Safari page did not download the certificate. Try again, or export it and open the file in Files.';

  @override
  String mitmOhosInstallSteps(Object fileName) {
    return '1. Save $fileName where you can find it.\n2. The system\'s certificate page opens. Tap CA certificate and confirm; if it asks for a file, pick that one.';
  }

  @override
  String mitmOhosRemoveSteps(Object name) {
    return 'Open the system\'s certificate page and delete $name there.';
  }

  @override
  String mitmOhosPageFailed(Object fileName) {
    return 'The system\'s certificate page did not open. Search for “certificate” in Settings and install $fileName from there.';
  }

  @override
  String mitmOhosRemovePageFailed(Object name) {
    return 'The system\'s certificate page did not open. Search for “certificate” in Settings and delete $name there.';
  }

  @override
  String get generate => 'Generate';

  @override
  String get mitmTrustNotGenerated => 'Not generated';

  @override
  String get notificationLiveUpdate => 'Live update notification';

  @override
  String tunnelAddressRefused(Object address) {
    return 'The VPN address “$address” in the settings cannot be used. Change it to a valid address and prefix.';
  }

  @override
  String tunnelRoutesExceeded(int limit, int count) {
    return 'The system takes at most $limit VPN routes, but the settings need $count';
  }

  @override
  String get vpnStopTimedOut =>
      'The VPN did not stop in time and is still running.';

  @override
  String get coreTitle => 'Core';

  @override
  String get inEffect => 'In effect';

  @override
  String get notInEffect => 'Not in effect';

  @override
  String get turningOn => 'Turning on';

  @override
  String get starting => 'Starting';

  @override
  String get stopped => 'Stopped';

  @override
  String get systemProxyDown => 'System proxy failed';

  @override
  String get tunDown => 'TUN not started';

  @override
  String get systemProxyOnDesc =>
      'Apps that follow the system proxy go through FlClash';

  @override
  String get systemProxyOffDesc =>
      'Once on, apps that follow the system proxy go through FlClash';

  @override
  String get systemProxyPendingDesc => 'Changing the system’s network settings';

  @override
  String get systemProxyAdminDesc =>
      'This Mac asks for an administrator password to change network settings';

  @override
  String get tunOnDesc =>
      'Traffic of every app on this computer goes through FlClash';

  @override
  String get tunOffDesc =>
      'Once on, traffic of every app on this computer goes through FlClash';

  @override
  String get tunPendingDesc => 'Waiting for the system to authorize it';

  @override
  String get tunRefusedDesc =>
      'Authorization was refused, so TUN is not used in this run';

  @override
  String get tunHelperMissingDesc =>
      'The Helper service is unavailable. Reinstall FlClash.';

  @override
  String get tunNotOwnDataDesc =>
      'The portable folder does not belong to this Windows account';

  @override
  String get authorizeAgain => 'Authorize again';

  @override
  String get onAfterStartDesc => 'On. Takes effect once started';

  @override
  String get onWhilePausedDesc => 'On. Paused on this network';

  @override
  String get onWithoutConfigDesc => 'On. Takes effect once the profile works';

  @override
  String coreMemoryUsed(Object size) {
    return 'Using $size of memory';
  }

  @override
  String get corePausedDesc =>
      'This network is set to pause. Runs again once you leave';

  @override
  String get coreWithoutConfigDesc =>
      'The profile cannot be used, so every connection is refused';

  @override
  String get currentWifi => 'Current Wi-Fi';

  @override
  String get currentNetwork => 'Current network';

  @override
  String get appsThrough => 'Apps';

  @override
  String forceRestartDrops(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count connections will drop',
      one: '1 connection will drop',
    );
    return '$_temp0';
  }

  @override
  String get asnNotDownloaded =>
      'Not downloaded. Downloaded by itself once a rule uses ASN';

  @override
  String get geoFileMissing =>
      'File missing. Downloaded by itself once it is needed';

  @override
  String get updateFailedTap => 'Update failed. Tap to view';

  @override
  String get addProxyProvider => 'Add proxy provider';

  @override
  String get editProxyProvider => 'Edit proxy provider';

  @override
  String get selectProfile => 'Choose a profile';

  @override
  String get unused => 'Unused';

  @override
  String get unaddedProfiles => 'Profiles not added';

  @override
  String get noProfileToAddTip => 'Add a profile on the Profiles page first';

  @override
  String confirmDeleteProxyProvider(Object name) {
    return 'Delete “$name”? Whatever uses it will change too.';
  }

  @override
  String get providerSourceMissing => 'The source profile no longer exists';

  @override
  String get mcpAllowLan => 'Allow LAN access';

  @override
  String get mcpAllowTailscale => 'Allow Tailscale access';

  @override
  String get mcpLocalNote => 'Only apps on this device can connect.';

  @override
  String get mcpLanNote =>
      'The connection is not encrypted, so turn this on only in networks you trust.';

  @override
  String get mcpNote =>
      'While it is off, an assistant can still view access records, start and stop FlClash, and switch proxies, profiles and the mode.';

  @override
  String get mcpNoteTunnel =>
      'While it is off, an assistant can still view access records, stop FlClash, and switch proxies, profiles and the mode.';

  @override
  String get trustedSource => 'Trusted source';

  @override
  String get trustedSourceDesc =>
      'Can edit profiles, and view keys and HTTP captures';

  @override
  String get privacy => 'Privacy';

  @override
  String get hide => 'Hide';

  @override
  String get copyToken => 'Copy token';

  @override
  String get mcpNeedsVpn => 'It answers only while the VPN is on.';

  @override
  String get mcpLanRefused =>
      'Allowing LAN access needs the Nearby devices permission. Turn it on in the app\'s settings.';

  @override
  String get mcpNoLanAddress =>
      'There is no LAN address, so other devices cannot connect. Connect to Wi-Fi.';

  @override
  String get mcpTailscaleOff =>
      'Tailscale is off, so other devices cannot connect through it.';

  @override
  String get mcpTailscaleNeedsLogin =>
      'Tailscale needs you to log in, so other devices cannot connect through it.';

  @override
  String get mcpTailscaleNeedsApproval =>
      'This device is waiting for approval by a Tailscale admin, so other devices cannot connect through it.';

  @override
  String get mcpTailscaleFailed =>
      'Tailscale has failed, so other devices cannot connect through it.';

  @override
  String get mcpConnect => 'Connect a client';

  @override
  String get mcpLan => 'LAN';

  @override
  String get mcpComputer => 'Computer\'s system';

  @override
  String get mcpOpenUp =>
      'Only apps on this device can connect. To use it from a computer, first turn on \"Allow LAN access\" or \"Allow Tailscale access\".';

  @override
  String get mcpSaveToken => '1. Save the token';

  @override
  String get mcpSaveTokenNote =>
      'Run it in a terminal and paste the token once Token appears. Only you will be able to read the file it is saved in. Do this again after regenerating the token.';

  @override
  String get mcpSaveTokenNotePowerShell =>
      'Run it in PowerShell and paste the token once Token appears. Do this again after regenerating the token.';

  @override
  String mcpAddTo(Object client) {
    return '2. Add to $client';
  }

  @override
  String mcpAddToNote(Object client) {
    return 'Run it in a new terminal window, and start $client from such a window from now on.';
  }

  @override
  String mcpAddToNotePowerShell(Object client) {
    return 'Run it in a new PowerShell window, and start $client from such a window from now on.';
  }

  @override
  String get mcpByHand => 'Enter by hand';

  @override
  String get mcpConfigFile => 'Write to a configuration file';

  @override
  String get mcpConfigFileNote =>
      'First save the token as in step 1 for Claude Code or Codex. How a variable is written is up to the client, see its documentation.';

  @override
  String get mcpKeepsOn =>
      'It still answers after the window is closed, and stops when you exit FlClash.';

  @override
  String get mcpNoLanAddressHere =>
      'There is no LAN address, so other devices cannot connect. Check the network connection.';

  @override
  String get mcpCalls => 'Access statistics';

  @override
  String get mcpCallsTotal => 'Total calls';

  @override
  String mcpSucceeded(Object percent) {
    return '$percent% succeeded';
  }

  @override
  String mcpCallsToday(Object calls) {
    return '$calls';
  }

  @override
  String mcpCallsTodayFailed(Object calls, Object failures) {
    return '$calls, $failures failed';
  }

  @override
  String get mcpNoCallsToday => 'No calls';

  @override
  String get mcpClients => 'Clients';

  @override
  String get mcpClient => 'Client';

  @override
  String mcpAddresses(Object count) {
    return 'Addresses: $count';
  }

  @override
  String get mcpTopTools => 'Most used tools';

  @override
  String get mcpTools => 'Tools';

  @override
  String mcpFailed(Object count) {
    return 'Failed: $count';
  }

  @override
  String get mcpFailures => 'Why calls failed';

  @override
  String get mcpAverageTime => 'Average time';

  @override
  String get mcpLongestTime => 'Longest time';

  @override
  String get mcpNotTrusted => 'Source not trusted';

  @override
  String get mcpWrongArguments => 'Wrong arguments';

  @override
  String get mcpNotAccepted => 'Did not pass the check';

  @override
  String get mcpChangedMeanwhile => 'Changed in the meantime';

  @override
  String get mcpWrongToken => 'Wrong token';

  @override
  String get mcpWrongTokenNote =>
      'Requests with a wrong token are refused and not counted as calls.';

  @override
  String get regenerateToken => 'Regenerate token';

  @override
  String get regenerateTokenTip =>
      'The current token stops working at once. Every assistant that uses it needs the new one.';

  @override
  String portTaken(Object port) {
    return 'Port $port is already in use. Choose another one.';
  }

  @override
  String portNotOpened(Object port) {
    return 'Port $port could not be opened. Choose another one.';
  }

  @override
  String get mcpPermissionDenied =>
      'Without the Nearby devices permission, other devices cannot connect.';

  @override
  String get profileProxiesSharedTip =>
      'Removing one only affects this profile.';

  @override
  String get installed => 'Installed';

  @override
  String get notInstalled => 'Not installed';

  @override
  String get install => 'Install';

  @override
  String cliNameTaken(Object path) {
    return '$path belongs to another program, so flc cannot be installed.';
  }

  @override
  String cliInstallTip(Object path) {
    return 'It is installed at $path. After that you can use flc in a terminal.';
  }

  @override
  String cliRemoveTip(Object path) {
    return 'Installed at $path. Remove it?';
  }

  @override
  String cliPackaged(Object path) {
    return 'Installed at $path with FlClash itself.';
  }

  @override
  String get cliReopenTerminal => 'Open a new terminal to use it.';

  @override
  String get cliAddToPath =>
      'If the terminal can\'t find flc, add this to the shell\'s configuration';

  @override
  String get addDnsServer => 'Add server';

  @override
  String get editDnsServer => 'Edit server';

  @override
  String get addDomain => 'Add domain';

  @override
  String get editDomain => 'Edit domain';

  @override
  String get systemDns => 'System DNS';

  @override
  String get usedDnsServers => 'Servers in use';

  @override
  String dnsServersCount(Object first, Object count) {
    return '$first and others ($count)';
  }

  @override
  String get dnsFollowRules => 'By rules';

  @override
  String get dnsExitUnusable =>
      'The name contains & or =, which DNS can\'t use';

  @override
  String get dnsAddressDesc =>
      'Addresses that start with https://, tls:// or quic:// work too.';

  @override
  String get dnsServerWholeDesc =>
      'This can\'t be split into fields. It is saved as written.';

  @override
  String get dnsAddressInvalid =>
      'Servers are separated by commas, spaces and semicolons here, so the address can\'t contain any';

  @override
  String dnsOpeningUnknown(Object opening) {
    return 'The address can\'t start with $opening. Use tcp://, tls://, https:// or quic://, or just an IP address.';
  }

  @override
  String get dnsServerIpOnly => 'Use an IP address';

  @override
  String get dnsParamsInvalid =>
      'Write each parameter as name=value and join them with &';

  @override
  String get dnsSpecifiedDomains => 'Specified domains';

  @override
  String get dnsOtherDomains => 'Other domains';

  @override
  String get dnsSpecifiedSeparately => 'Set separately';

  @override
  String get dnsPolicyOrderDesc =>
      'Matched from top to bottom. Among adjacent domains, the more specific one wins.';

  @override
  String get dnsParallelDesc =>
      'All are asked at once and the first answer is used.';

  @override
  String get dnsNoServersDesc =>
      'With none added, the core\'s own servers are used.';

  @override
  String get dnsNoServersKept => 'With none added, nothing is overridden.';

  @override
  String get dnsDirectDomains => 'Direct domains';

  @override
  String get dnsProxyServerDomains => 'Proxy server domains';

  @override
  String get dnsServerDomains => 'DNS server domains';

  @override
  String get dnsProxyServerLoopTip =>
      'Nothing is set to resolve proxy server domains. They go through a proxy too, so nodes may fail to connect.';

  @override
  String get dnsProxyServerRequiredTip =>
      'Nothing is set to resolve proxy server domains, so the profile can\'t be loaded.';

  @override
  String get dnsSpecify => 'Set';

  @override
  String get dnsFollowRulesDesc =>
      'With Respect rules on, servers without an exit go by the rules.';

  @override
  String get advancedSettings => 'Advanced';

  @override
  String get otherSettings => 'Other settings';

  @override
  String get notSpecified => 'Not set';

  @override
  String get landing => 'Exit proxy';

  @override
  String get landingEmpty => 'Not set up yet';

  @override
  String landingRowLabel(Object via, Object exit) {
    return 'Upstream $via, exit proxy $exit';
  }

  @override
  String get landingLoop => 'Leads back to itself';

  @override
  String get landingDeleted => 'Deleted';

  @override
  String get landingGone => 'No longer in the subscription';

  @override
  String landingFrontBroken(Object name) {
    return 'Upstream of $name is broken';
  }

  @override
  String get landingRuleStuck => 'Rules cannot be rewritten';

  @override
  String landingNoUdp(Object name) {
    return '$name does not support UDP';
  }

  @override
  String get landingCannotFollow => 'Cannot go through another proxy';

  @override
  String get landingVia => 'Upstream';

  @override
  String landingPairedWith(Object name) {
    return 'Paired with $name';
  }

  @override
  String get landingNotWithProxy => 'Not together with a proxy';

  @override
  String get landingNotWithGroup => 'Not together with a group';

  @override
  String get landingNotLocal => 'Not with a local proxy';

  @override
  String get landingNotSelf => 'Cannot go through itself';

  @override
  String get landingHasFront => 'Exit proxy already has an upstream';

  @override
  String get landingIgnoresFront => 'Its own upstream is not used';

  @override
  String landingOwnFront(Object name) {
    return 'Comes with upstream $name';
  }

  @override
  String get landingFromProfile => 'From the subscription';

  @override
  String get landingRefused => 'Connections are refused, never sent direct';

  @override
  String get landingGlobalMode => 'Not used in Global mode';

  @override
  String get landingTest => 'Test';

  @override
  String get landingWholePath => 'Whole path';

  @override
  String get landingSite => 'Website';

  @override
  String get landingViewPath => 'View path';

  @override
  String landingNoneFor(Object name) {
    return '$name, no exit proxy';
  }
}
