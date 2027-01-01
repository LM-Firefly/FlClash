---
name: release
description: Use when cutting a stable or prerelease FlClash release, editing changelog.json or release notes, changing release asset names or the build matrix, or changing the GitHub Pages site under `site/`.
---

# Release

## Changelog

The changelog is derived from Conventional Commits by `tool/changelog.dart` and written to two committed files:
`CHANGELOG.md` for readers and `changelog.json` for the renderers. See `.agents/rules.md` for the `Changelog:` trailers
that decide the wording.

The app ships no changelog of its own. `render release` appends the released version as JSON inside an HTML comment
(`<!-- flclash:changelog:json … -->`), so the release body GitHub already returns to the host's update check
carries the notes shown in the update dialog. `parseReleaseChangelog` reads that block and falls back to the English
bullets when a release predates it.

```bash
dart run tool/changelog.dart verify                  # what CI checks
dart run tool/changelog.dart release --version X.Y.Z
dart run tool/changelog.dart build --unreleased      # changelog.json only, includes untagged work
dart run tool/changelog.dart markdown                # CHANGELOG.md from changelog.json after a hand edit
dart run tool/changelog.dart render release --out release.md
```

The tag decides the version, not a commit. A release tag is `vX.Y.Z`, `vX.Y.Z-pre.N`, or `vX.Y.Z-pre.N+M`, where `+M`
rebuilds prerelease N after a fix; the `version` job rejects any other `v*` tag. It writes `X.Y.Z` from the tag into
`pubspec.yaml` for the build and upload jobs, with a build number of the tag run's UTC `YYYYMMDDHH`, raised above the
committed one when that is not already larger, because Android refuses an update with a lower versionCode. The app's
version name stays `X.Y.Z` for a prerelease too, so the packager hands the build its tag as `RELEASE_TAG`, and the
update check compares that tag, not the version name. The build number in
`pubspec.yaml` stays fixed; a local build that must install over a CI one passes its own
`--build-number`.

Push the tag by name. Every release tag here is lightweight, and `--follow-tags` carries annotated tags only: it skips a
lightweight one silently, so the branch lands, the tag does not, and the release workflow never fires.

`tool/release.sh` drives both paths so the ordering below cannot be got wrong by hand. It resolves the version (bumping
the patch when pubspec still names an already tagged one), prints the notes the tag would ship, and only pushes with
`--push`:

```bash
tool/release.sh pre --dry-run            # plan and notes, changes nothing
tool/release.sh pre --push               # tag vX.Y.Z-pre.N on HEAD, push; no commit
tool/release.sh pre --rebuild --push     # tag vX.Y.Z-pre.N+M on HEAD after a fix
tool/release.sh stable --push            # changelog, pause for edits, chore(release) commit, tag, push
```

`--push` goes to `origin`; `--remote NAME` pushes to another remote instead. Without `--push` the script prints the push
commands at the end.

The release commit comes before the tag on purpose: the generated wording is reviewable in the diff before it ships, and
the tag is what `render release` reads. CI never writes back to the repository; it only runs `verify`.

The generated notes are a draft. `release.sh stable` stops after `release` so the new version in `changelog.json` can be
edited, then rewrites `CHANGELOG.md` with `markdown` and runs `verify` before it commits; a failed `verify` stops
again for another edit. `--yes` skips the stop and commits the generated notes. In the version being released:

- Reword an entry's `text` or `scope`, or write an entry for a commit git would not collect, such as a `refactor`
  users notice; its `id` is any commit in the range.
- `"merges": ["<id>", …]` on an entry folds those commits into it, so they need no entry of their own.
- `"omit": ["<id>", …]` on the version leaves commits out of its notes: internal fixes, or work behind a flag the
  release ships off.

`verify` holds every commit git derives to an entry in its group, a merge or an omission, and every id, merge and
omission to the version's range. It also checks the newest version before its tag exists, so the release commit is
checked before it is tagged. `release` and `build` keep every stable version `changelog.json` already records as
written and derive only the new one, so an edit outlives later releases.

Entries at or below `v0.8.96` are frozen: they predate the pipeline, live under the `<!-- changelog:frozen -->` marker
in `CHANGELOG.md`, and are never regenerated.

`verify` compares a version only when its tag is reachable from `HEAD`, because that is the same scope the builder walks
(`git tag --merged`). A branch cut before the newest release cannot derive that version at all, so `verify` names it as
skipped and moves on instead of reporting drift that does not exist.

Prerelease tags (`v0.8.96-pre.N[+M]`) skip the release commit, and CI renders their notes with `build --unreleased`.
They publish a GitHub release marked as a prerelease and never as latest, with the same files as a stable one, and the
update check offers them only on the prerelease update channel. `build --unreleased` reads the
version from `pubspec.yaml`, which the upload job has already set from the tag, and refuses to collect anything while
`v<that version>` is tagged, so a prerelease tag must name the next, untagged `X.Y.Z`. The changelog builder walks
stable tags only and ignores a `+M` tag.

Once the release is up, `tool/publish.dart` posts its title and page to the Telegram channel, then deletes superseded
prereleases of the same line: all but the newest two, and after a stable release every prerelease below it. It deletes
the releases and their files but keeps the tags, since `tool/release.sh` numbers the next prerelease from them. Both
take `--dry-run`, which prints the message or the releases it would delete:

```bash
dart tool/publish.dart --dry-run telegram v0.9.5-pre.1
gh api --paginate 'repos/concord-net/FlClash/releases?per_page=100' | jq -s add > releases.json
dart tool/publish.dart --dry-run prune v0.9.5-pre.1 --releases releases.json
```

The update channel in the general settings picks what the update check offers. Stable asks for `releases/latest`.
Prerelease reads the release list and takes the highest version among `vX.Y.Z` and `vX.Y.Z-pre.N` releases,
counting only releases whose checksum file is uploaded. Once the API's unauthenticated hourly quota is spent, it falls
back to `releases.atom`, which is not counted but carries no notes and lists bare tags too, so a tag counts there only
after a HEAD request finds its checksum file.

The `-rs.N` releases the Concord preview published stay on GitHub. Semver ranks `rs` above `pre`, so the update check,
the packager and the prerelease prune skip every prerelease that is not `pre.N` (`ReleaseVersion.isPublished`; the check
has its own `Version::is_published` in `services/host/src/engine/app_update/release.rs`).

## Release File Names

The site, the release notes, the Homebrew cask and the in-app updater each find a release's files by name, so a change
to `releaseAssetName` or to the build matrix has to reach all of them:

- `site/assets/app.js`: the ids in `buildsFor` and the checksum link.
- `.github/release_template.md`: one link per file.
- `.github/homebrew_cask_template.rb`: the disk image url.
- `asset_name` in `services/host/src/engine/app_update/release.rs`: the APKs, Windows installers and macOS disk images
  the updater downloads and verifies against `FlClash-<version>-SHA256SUMS`. `updaterAssetNames` in
  `tool/src/package/release_contract.dart` lists the same files for the check below.

The ipa and the hap are only in the release notes: the site does not offer them, and an app on iOS or HarmonyOS opens
the release page for an update.

`dart run tool/package.dart check dist` reads the names out of those files and fails when the merged release lacks one
or its checksum file misstates an installer; the upload job runs it before it publishes anything, and
`test/tool/release_contract_test.dart` runs it against the names the packager plans for every row of the build matrix.
Released apps keep looking up the names they shipped with. When the updater cannot find its file, it opens the release
page and says to download the update there.

## Website

`site/` is the GitHub Pages site: a static page that renders `CHANGELOG.md` and the download links in the browser, and
works as is for local previews. `tool/build_site.sh [dir]` assembles it with the preview images, the favicon,
`CHANGELOG.md` read at the latest release tag, and a `release.json` of asset names, sizes and digests fetched through
`gh`. Without `gh` access the page falls back to the newest version in `CHANGELOG.md` and lists the files without sizes.
It then runs `tool/render_site.mjs` (Node), which writes the English page and a `zh/` copy for search engines: page
text, the first changelog releases, canonical and `hreflang` links, JSON-LD and `sitemap.xml`, all from the strings,
changelog parser and release markup in `site/assets/shared.js`, plus the GitHub star count from `release.json` so the
bar does not grow when the page loads. `SITE_URL` overrides the published URL these point at.
On the built site each URL keeps its language: the bar shows both languages, the current one selected, and the other
links to its page carrying the section in view, the chosen platform and the changelog search. Only the English root
sends readers who chose or prefer Chinese on to `zh/`, unless its URL carries `?lang=en`: the English link on `zh/`
carries it, so getting back to English never depends on browser storage. A project site cannot serve the `robots.txt`
that would announce the sitemap.

```bash
tool/build_site.sh && python3 -m http.server -d build/site
```

The page's look is deliberate: flat colour, no glow, glass or soft shadow, and the app icon only in the nav and the
favicon, both drawn from the bare logo glyph (`glyph.svg`) without the app icon's plate; only the apple-touch icon keeps
the plate. The one blur is the backdrop of the floating bar, which a phone draws as a plain fill; the bar hides as the
page scrolls down and comes back on the way up. The rail appears once the hero has passed: an axis of ticks along the
bottom edge, in the colour of the section under it, that names only the section in view and its neighbours. It rests
while a section fills the screen, so the needle stands on the tick of the name it picks, and the ticks behind it fill in
with the reading; anything a pinned section keeps at its bottom has to clear the rail's 44 px. Shapes are Material 3
Expressive ones, corners superellipses where the browser has `corner-shape`. Google Sans Flex and Google Sans Code are
self-hosted in `site/assets/fonts/` under the OFL, subset to Latin; Chinese uses the system font. A `|` in a string of
`site/assets/shared.js` marks where a Chinese heading may break.

Each section is a scene in `site/assets/scene.js`: a tall block whose `.pin` sticks. It runs from script, as CSS scroll
timelines stuttered in Android WebView. The `live` class is on the root only when scripts run and motion is allowed;
every rule outside `.live` has to lay the page out without either. Two kinds of scene share that. The hero and the
platform section follow the scroll: `update(p)` draws progress `p`, and `stops` are the `p` a flick comes to rest at.
The core, interface, theme and feature sections show one item at a time: `items` says how many, with a stop for each,
and the scroll only picks the item, the next one from a quarter of the way there, so between two stops a slow scroll
still rests on a whole one. What is drawn then goes there by the clock through the scene's `cues`, each a value with
where it stands at every item. A cue sent elsewhere on its way goes on from where it is at the speed it has, in either
direction, so draw from the values and never from the item changing. Keep cues short enough that an item stands before
the scroll to its stop has ended. A stand's `play` runs by itself once the section has come in, then rests: the rules
one after another, the levels lit in turn and left lit. A scene stops once it is off screen, and further away, outside
`near`, it sleeps and starts over when it is back. Do not tie a cue to the scroll, and keep a new item inside this
mechanism. Only the corner of the interface section follows the scroll within it: its last two items are the arc and the
superellipse, and the way between their stops bends one into the other, the arc left dotted behind it. Without `live` a
scene shows its `still` item, before its `play`.

Stops are native scroll snapping, so what a finger lets go of runs to the next stop at most, and a slow scroll, a wheel
or a key is left alone. Keep them more than a screen apart: `style.css` makes a section 1.07 screens an item from the
`--items` the scene sets, and its last item rests `TAIL` px before the pin leaves. A scene's `pace` is how far, in ms,
what follows the scroll trails it: more feels heavier, and the page eases from one scene's to the next.

The hero's start button is the dashboard's, a circle with play that morphs into the nine-sided cookie with pause, and
opens into the core section, whose field it already has the colour of. `site/assets/dash.js` draws the dashboard in the
platform and theme sections, one set of cards interpolated from the app's mobile view to its desktop view, in the app's
logical pixels with the glyphs of `app_glyphs.dart`; update it with the dashboard's cards. The platform section is that
one change over a screen of scroll: the content is laid out for either end only and moved and scaled in between, since a
layout on every frame drops frames on a phone. The platform, theme and feature sections share one layout, `.split`: the
text on the page, its stage beside it, or below it on a phone. In the theme section a color grows out of its swatch, in
the swatch's shape, until it fills the screen, whether the scroll or the reader picks it: a `.skin` layer holds the
dashboard in each colour of `COLOR_WALK`, those still growing are clipped, and a colour asked for again while the next
one grows over it takes that one back. The feature cards are the app's status deck, with the poses of
`live_status_deck.dart`; update them together. `site/assets/core.js` draws the core section on one canvas: the word
Concord, from the font's outlines so it stays sharp as the view goes through its second o onto the core inside it, then
the paths of the rules, then Concord's figures against the reference as areas of one shape. The figures are `PERF` in
`shared.js`, copied from `concord/README.md`; update them together. The page keeps no other copy: `render_site.mjs`
writes the first ones into it.

Colours are the app's, not tuned for the page. `site/assets/palette.css` is generated: the roles of the app's
`seededColorScheme` for every `defaultPrimaryColors` seed in every style, light and dark, used as `.agents/surfaces.md`
uses them. `data-accent` and `data-style` select one on each `.zone`: a section, the bar or the rail. A section wears
the accent of its `data-accent-step`, or the one before it when it names none, from the start, because changing it on
the way restyles the whole section in the middle of a scroll. Only the theme section changes with its items, and each
part of it wears the colour that has grown over its place (`skinAt`), so text, buttons and ground change together. A
colour the reader picks there goes to the whole page for the rest of the visit, a section out of view changing in a
frame of its own; the items after it take the next ones in the row of swatches, and going back returns to it. Picking
only a style does the same from the colour on show. The tokens are registered `@property` colours, so that change
eases. The levels taken apart in the interface section keep them too: the app's steps are small, so the sheets stand on
a `primary-container` form, leave a flat print where they rest on the level below, and each wears a primary ring from
when it is lit. Wider tones, thick slabs and names on the sheets were tried there and looked worse.
`test/tool/site_palette_test.dart` fails when the file drifts from the app, and `flutter test --update-goldens
test/tool/site_palette_test.dart` rewrites it.

`site/assets/shapes.js` holds the outlines of the `MaterialShapes` the page uses as cubics, which
`site/assets/forms.js` turns into paths and morphs; `test/tool/site_shapes_test.dart` builds them, with Compose's
values for the shapes prism_ui lacks, fails when the file drifts, and `--update-goldens` rewrites it.

`.github/workflows/pages.yaml` deploys it after every successful stable tag build and on pushes to `main` that touch the
site, in the public repository only; its Pages source has to be set to GitHub Actions once. A tag has no branch to
filter on, since a prerelease tag cut from `main` inside a run is not the run's `head_branch`, so the workflow finds the
tag at the built commit with `git ls-remote` and deploys only a stable one. The file names come from the
release matrix in `build.yaml`, so a renamed artifact needs the same change in `buildsFor` in `site/assets/app.js`.
