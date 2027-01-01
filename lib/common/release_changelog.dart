// tool/changelog.dart imports this on the plain Dart VM: no Flutter imports.

const changelogSchemaVersion = 2;

const releaseBeginMarker = '<!-- flclash:changelog:begin -->';
const releaseEndMarker = '<!-- flclash:changelog:end -->';

/// Opens the HTML comment that carries the structured entries to the app. The
/// update dialog reads them from the release GitHub already returns, so the
/// notes cost no request of their own and stay invisible on the release page.
const releaseJsonBeginMarker = '<!-- flclash:changelog:json';
const releaseJsonEndMarker = '-->';
