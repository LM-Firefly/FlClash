SHELL := /bin/bash
.DEFAULT_GOAL := help

##> TEST=paths     test: files or directories to run instead of all of test/
##> ARGS=...       test: flutter test arguments; package, run: extra tool arguments; ohos: a flutter command
##> FILES=paths    comment-density: files to measure instead of the uncommitted changes
##> ARCH=a,b       package: arm64, armv7, amd64 or universal; on Linux and Windows another arch needs DRY=1
##> FORM=a,b       package: exe, zip, dmg, deb, rpm, appimage, apk, ipa or hap
##> DRY=1          package: print artifact names and steps, build nothing
##> APP_ENV=name   package: dev, pre (default) or stable
##> TAG=vX.Y.Z     package: release tag to name the build after
##> DEVICE=id      run: flutter device to run on
##> KIND=name      release-plan: pre (default) or stable

CARGO := env -u all_proxy -u ALL_PROXY CARGO_INCREMENTAL=0 cargo
# In bytes; keep it equal to CORE_MAX_BYTES in concord/.github/workflows/ci.yaml.
CORE_MAX_BYTES ?= 55000000
# concord/.agents/commands.md lists the same crates: the members that declare default features.
CORE_FEATURE_CRATES := concord-common concord-engine concord-mitm
KIND ?= pre

PACKAGE := dart tool/package.dart
PACKAGE_FLAGS = $(if $(ARCH),--arch $(ARCH)) $(if $(FORM),--targets $(FORM)) \
	$(if $(filter 1,$(DRY)),--dry-run) $(if $(APP_ENV),--env $(APP_ENV)) $(if $(TAG),--tag $(TAG)) $(ARGS)
COMMENT_FILES = $(or $(FILES),$(shell git diff HEAD --name-only --diff-filter=d; git ls-files --others --exclude-standard))

.PHONY: help setup submodules ca-bundle pub-get doctor hooks worktrees \
	gen gen-watch l10n icons status-icons frb system-api site \
	fmt fmt-check analyze test coverage lint hooks-test comment-density plugins-check setup-hooks-check ohos-test \
	rust-check rust-check-fmt rust-check-helper rust-check-host rust-check-tunnel rust-check-bridge rust-check-jni \
	changelog-verify check precommit \
	core-build core-fmt core-check core-test core-sent-config core-release-check core-gate core-schema \
	package package-android package-ios package-ohos package-windows package-macos package-linux package-dry ohos ohos-install manifest \
	run release-plan clean clean-core

help: ## List every target and variable
	@awk 'BEGIN { FS = ":.*## " } \
		/^##@ / { printf "\n%s\n", substr($$0, 5) } \
		/^[a-z0-9-]+:.*## / { printf "  %-18s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)
	@printf '\nVariables\n'
	@sed -n 's/^##> /  /p' $(MAKEFILE_LIST)

##@ Environment

setup: submodules pub-get ## Fetch submodules and Dart packages

submodules: ## Update git submodules (Concord core, prism_ui)
	git submodule update --init --recursive

ca-bundle: ## Fill the Core's root certificates, which a build for an iPhone needs; never commit them
	bash concord/tool/fetch_ca_bundle.sh

pub-get: ## flutter pub get
	flutter pub get

doctor: ## Report missing toolchains: Flutter, cargo, the pinned Rust, NDK, JDK, packaging tools
	bash tool/doctor.sh

hooks: ## Install the pre-commit and commit-msg git hooks
	pre-commit install --hook-type pre-commit --hook-type commit-msg

worktrees: ## List worktrees with their owner tool and dirty state
	bash tool/worktrees.sh list

##@ Generate

gen: ## Run build_runner once (freezed, json, riverpod, drift)
	dart run build_runner build --delete-conflicting-outputs

gen-watch: ## Run build_runner in watch mode
	dart run build_runner watch --delete-conflicting-outputs

l10n: ## Regenerate lib/l10n from the ARB files
	flutter gen-l10n

icons: ## Regenerate the app icons, the running gradient and every tray icon
	dart run tool/generate_app_icons.dart

status-icons: ## Regenerate the tray icons only
	dart run tool/generate_status_icons.dart

frb: ## Regenerate the flutter_rust_bridge bindings of plugins/bridge
	cd plugins/bridge && flutter_rust_bridge_codegen generate

system-api: ## Regenerate the platform channels of plugins/system
	cd plugins/system && dart run tool/generate.dart

site: ## Build the website into build/site
	bash tool/build_site.sh

##@ Check

fmt: ## Format Dart sources in place
	dart format lib test tool plugins

fmt-check: ## Fail on unformatted Dart sources, as CI does
	dart format --output=none --set-exit-if-changed lib test tool plugins

analyze: ## flutter analyze
	flutter analyze

test: ## Run tests through tool/test.dart; TEST=paths, ARGS=flutter test arguments
	dart run tool/test.dart $(TEST) $(if $(ARGS),-- $(ARGS))

coverage: ## Run every test with coverage and hold it to CI's 75% floor
	dart run tool/test.dart -- --reporter expanded --coverage
	dart run tool/check_coverage.dart coverage/lcov.info 75

lint: ## Run the repository lint suite in test/lint
	flutter test test/lint

hooks-test: ## Test the git hook scripts in tool/hooks
	bash tool/hooks/test.sh

comment-density: ## Hold uncommitted changes, or FILES=paths, to the comment cap
	@files='$(strip $(COMMENT_FILES))'; \
	if [ -z "$$files" ]; then echo 'comment-density: nothing to measure'; \
	else tool/hooks/comment_density.sh $$files; fi

plugins-check: ## Analyze and test every plugin package, as CI does
	bash tool/check_plugins.sh

setup-hooks-check: ## Analyze and test the setup_hooks package, as CI does
	cd plugins/setup/setup_hooks && dart pub get && dart analyze && dart test

ohos-test: ## Test the HarmonyOS extension's logic with node and a C++17 compiler
	cd ohos/test && node --import ./resolve.mjs --test '*.test.ts'
	mkdir -p build/ohos
	$(CXX) -std=c++17 -Wall -Wextra -Werror -pthread -I ohos/entry/src/main/cpp \
		ohos/entry/src/main/cpp/alive.cpp ohos/entry/src/main/cpp/exclusion.cpp ohos/test/cpp/native_test.cpp \
		-o build/ohos/native_test
	build/ohos/native_test

rust-check: rust-check-fmt rust-check-helper rust-check-host rust-check-tunnel rust-check-bridge rust-check-jni ## Format check and test our crates; CI runs each of the parts as a job

rust-check-fmt: ## Format check the Helper, `door`, `cli`, `host`, `mcp`, `query`, `tunnel`, `bridge` and Android JNI glue crates
	$(CARGO) fmt --manifest-path services/helper/Cargo.toml -- --check
	$(CARGO) fmt --manifest-path services/door/Cargo.toml -- --check
	$(CARGO) fmt --manifest-path services/cli/Cargo.toml -- --check
	$(CARGO) fmt --manifest-path services/host/Cargo.toml -- --check
	$(CARGO) fmt --manifest-path services/mcp/Cargo.toml -- --check
	$(CARGO) fmt --manifest-path services/query/Cargo.toml -- --check
	$(CARGO) fmt --manifest-path services/tunnel/Cargo.toml -- --check
	$(CARGO) fmt --manifest-path plugins/bridge/rust/Cargo.toml -- --check
	$(CARGO) fmt --manifest-path android/core/jni/Cargo.toml -- --check

rust-check-helper: ## Test the Helper, `door` and `cli`
	$(CARGO) test --manifest-path services/helper/Cargo.toml
	cd services/door && $(CARGO) test
	cd services/cli && $(CARGO) test

rust-check-host: ## Test `host`
	cd services/host && $(CARGO) test

rust-check-tunnel: ## Test `tunnel`
	cd services/tunnel && $(CARGO) test

rust-check-bridge: ## Test `bridge`, which on Linux needs GTK 3
	$(CARGO) test --manifest-path plugins/bridge/rust/Cargo.toml

rust-check-jni: ## Test the Android JNI glue
	$(CARGO) test --manifest-path android/core/jni/Cargo.toml --lib

changelog-verify: ## Check changelog.json and CHANGELOG.md against the commits
	dart run tool/changelog.dart verify

check: hooks-test ohos-test pub-get fmt-check analyze coverage ## Run CI's dart job: hooks, HarmonyOS logic, format, analyze, tests with coverage

precommit: ## Run the host checks the staged, unstaged and untracked changes need
	bash tool/check_changed.sh

##@ Concord

core-build: ## Build the desktop Core in debug
	cd concord && $(CARGO) build -p concord-desktop

core-fmt: ## Format the Concord workspace
	cd concord && $(CARGO) fmt

core-check: ## cargo fmt --check, clippy (also each crate without its default features), check-layers and schema --check
	cd concord && $(CARGO) fmt --check
	cd concord && $(CARGO) clippy --workspace --all-targets -- -D warnings
	cd concord && for crate in $(CORE_FEATURE_CRATES); do \
		$(CARGO) clippy -p $$crate --no-default-features --all-targets -- -D warnings || exit 1; done
	cd concord && $(CARGO) xtask check-layers
	cd concord && $(CARGO) xtask schema --check

core-test: ## cargo test --workspace, and each crate without its default features
	cd concord && $(CARGO) test --workspace
	cd concord && for crate in $(CORE_FEATURE_CRATES); do \
		$(CARGO) test -p $$crate --no-default-features || exit 1; done

core-sent-config: ## Load the config each platform sends with concord -t
	env -u all_proxy dart tool/check_sent_config.dart

core-release-check: ## cargo deny, the fuzz targets, the release build and its size budget
	cd concord && $(CARGO) deny check
	cd concord && $(CARGO) check --locked --manifest-path fuzz/Cargo.toml
	cd concord && CFLAGS=-DNDEBUG CXXFLAGS=-DNDEBUG $(CARGO) build --release --locked -p concord-desktop
	cd concord && $(CARGO) xtask check-size target/release/concord $(CORE_MAX_BYTES)

core-gate: core-check core-test core-sent-config core-release-check ## The full Concord gate, as CI's Core job runs it

core-schema: ## Rewrite concord/schema/ after an API or config change
	cd concord && $(CARGO) xtask schema

##@ Package

package: ## Package this host into dist/; ARCH=, FORM=, DRY=1, APP_ENV=, TAG=
	$(PACKAGE) $(PACKAGE_FLAGS)

package-android: ## Package the Android APKs
	$(PACKAGE) android $(PACKAGE_FLAGS)

package-ios: ## Package the iOS ipa, signed with no identity (on macOS, after ca-bundle, elsewhere with DRY=1)
	$(PACKAGE) ios $(PACKAGE_FLAGS)

package-ohos: ## Package the HarmonyOS hap, not signed
	$(PACKAGE) ohos $(PACKAGE_FLAGS)

package-windows: ## Package Windows exe and zip (on Windows, elsewhere with DRY=1)
	$(PACKAGE) windows $(PACKAGE_FLAGS)

package-macos: ## Package the macOS dmg (on macOS, elsewhere with DRY=1)
	$(PACKAGE) macos $(PACKAGE_FLAGS)

package-linux: ## Package Linux deb, rpm and AppImage (on Linux, elsewhere with DRY=1)
	$(PACKAGE) linux $(PACKAGE_FLAGS)

package-dry: ## Print what package would build for this host
	$(PACKAGE) --dry-run $(PACKAGE_FLAGS)

ohos: ## Compile for HarmonyOS in build/ohos; ARGS='build hap --release' runs that instead
	dart tool/ohos.dart $(ARGS)

ohos-install: ## Build, sign and install the HarmonyOS app as ohos/signing.local.json says
	dart tool/ohos.dart install

manifest: ## Print dist/manifest.json
	@cat dist/manifest.json 2>/dev/null || { echo 'no dist/manifest.json: run a package target first' >&2; exit 1; }

##@ Run

run: ## Run a Developer debug build, the only kind allowed on a shared host; DEVICE=, ARGS=
	flutter run $(if $(wildcard env.json),--dart-define-from-file=env.json) --dart-define=DEVELOPER=true \
		$(if $(DEVICE),-d $(DEVICE)) $(ARGS)

##@ Release

release-plan: ## Print the next release tag and its notes without changing anything; KIND=pre|stable
	bash tool/release.sh $(KIND) --dry-run

##@ Clean

clean: ## flutter clean and remove dist/
	flutter clean
	rm -rf dist

clean-core: ## Drop the staged Core and the build hook cache so the next build reruns the hook
	rm -rf libclash .dart_tool/setup_build_cache
