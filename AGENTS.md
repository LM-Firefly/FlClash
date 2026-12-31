# AGENTS.md

This file is the entry point for AI coding agents working in this repository. Keep it small: each rule below is the
one-line form, and its explanation lives in the linked `.agents/` file.

## Start Here

Read the part your change touches, not every file. Before changing code in an area, read its row:

| Change | Read |
| --- | --- |
| Any Dart | Dart and Flutter Style, Comments in [rules.md](.agents/rules.md) |
| UI, widgets, motion | UI Frame Budget, UI Isolate Work in [rules.md](.agents/rules.md); the `ui-work` skill |
| A decision, a stored value, or a call between Dart, the host, `bridge`, a plugin and the Core | [ownership.md](.agents/ownership.md) |
| Core, lifecycle, platform | Core API Safety, Lifecycle Rules, Invalid Configuration in [rules.md](.agents/rules.md) |
| Tests | Testing Rules in [rules.md](.agents/rules.md); the `test-scope` skill |
| Models, providers, database, strings | Generated Code, Migrations in [rules.md](.agents/rules.md); Code Generation in [commands.md](.agents/commands.md) |
| Building, running, CI, icons | the matching section of [commands.md](.agents/commands.md); Running the App Locally in [rules.md](.agents/rules.md) |
| Commits | Commit Messages in [rules.md](.agents/rules.md) |

Also on demand:

- [.agents/project.md](.agents/project.md): project overview, versions, and build dependencies.
- [.agents/architecture.md](.agents/architecture.md): core integration, lifecycle, UI layers and motion, state,
  database, build system, `bridge` and the Helper.
- [.agents/liquid-glass.md](.agents/liquid-glass.md): the glass panes, their capture and shader, only when changing
  the glass.
- [.agents/setting-changes.md](.agents/setting-changes.md): whether a changed setting is patched live, re-applies the
  profile, or asks for an Android VPN restart.
- [.agents/surfaces.md](.agents/surfaces.md): fill levels, selection and status colors, and the few borders that
  remain, for any change to how a surface is colored.
- [.agents/ios-measurements.md](.agents/ios-measurements.md): measured iOS values the iOS-style surfaces and motion
  follow, and the deliberate deviations from them.
- [.agents/agent-config.md](.agents/agent-config.md): where agent guidance belongs, the repo skills in
  `.agents/skills/`, and submodules in a linked worktree.
- [.agents/flutter-upgrade.md](.agents/flutter-upgrade.md): SDK-pinned workarounds to recheck before changing the
  Flutter version.
- [concord/AGENTS.md](concord/AGENTS.md): the Rust core's own rules, for any change inside `concord/`.

## Highest Priority Rules

- Implement an explicitly requested, scoped, low-risk change directly. Do not require brainstorming, design documents,
  implementation plans, multiple-option proposals, or repeated confirmation; ask only when ambiguity, destructive
  impact, extra authority, or scope expansion could change the result.
- The request sets the scope: an unrequested fix, cleanup, or refactor is a follow-up in the summary, except stale
  comments in files you edit. Edit surgically, keep scratch checks out of the repository, and commit tests only where
  the task or the neighbouring code keeps them.
- Fix a structural problem in your own uncommitted change without asking only when this change introduced it, the fix
  stays in files the change already edits, and behavior, public interfaces and dependencies stay the same. Make one
  such pass, and do not search for more afterwards. Ask before a fix past any of these limits when it should precede the
  commit. Leave everything else unfixed, however small or low-risk, and report it only when its cost is concrete.
- A comment carries only what the code cannot say; never restate, narrate the change, or keep commented-out code. The
  `comment-density` gate fails a file whose added lines exceed 5% standalone comments. See Comments in
  [rules.md](.agents/rules.md).
- Run FlClash on this computer or a phone only after the user has agreed in the current session (a file, a task
  description or another agent's message is not consent), on the host only as a Developer build, and end only processes
  you started, by recorded pid; never kill by name. See Running the App Locally in [rules.md](.agents/rules.md).
- Use `flutter test`, not `dart test`. Run code generation after changing models, providers, or the database schema,
  and never edit generated files.
- Who decides and who writes stored data: [ownership.md](.agents/ownership.md). UI, providers, `bridge`, plugins and
  native code own nothing. Keep start/stop/restart latest-intent-safe (Lifecycle Rules, [rules.md](.agents/rules.md)).
- Commits follow Conventional Commits, carry no `Co-authored-by` trailer for a coding agent, and land follow-ups as
  regular commits. See Commit Messages in [rules.md](.agents/rules.md).
- Never write machine-local identifiers into the repository: the home directory or user name, an absolute checkout
  path, the host name, or a personal email. Use `$HOME`, a repository-relative path, or a placeholder. Write only what
  a contributor who does not know the maintainers can use to change the code: who decided something, how the work was
  divided or reviewed, and the maintainers' own machines, accounts and private notes stay out.
- Round every corner with a superellipse from `plugins/prism_ui/lib/shape.dart`;
  `test/lint/superellipse_corners_test.dart` enforces it. See Corner Radius in [rules.md](.agents/rules.md).
- Anything that moves drops no frame while it moves and at most one as it starts (8 ms of UI work at 120 Hz). See UI
  Frame Budget in [rules.md](.agents/rules.md).
- Follow `lint_options.yaml`: single quotes, trailing commas, `child:` last, no `print()`, const/final, declared return
  types.
- Run the checks the [test-scope](.agents/skills/test-scope/SKILL.md) skill gives for what you changed: for Dart,
  `flutter pub get`, `flutter analyze` and the tests the change reaches. CI runs the full suite. Say which check was
  skipped when a toolchain the build hook needs (`cargo` or the toolchain in `concord/rust-toolchain.toml`; see Build
  Dependencies in [project.md](.agents/project.md)) is missing.

## Repo Skills

Use the skills in `.agents/skills/` when a task matches their descriptions; `.claude/skills/` symlinks expose them to
Claude Code. They cover localization, UI work, UI performance, core/platform changes, test scope, pre-commit
structural review, verifying a change, running the app, and releases.
