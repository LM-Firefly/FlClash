# Agent Configuration Model

Use the smallest durable surface that matches the job.

## Surfaces

- `AGENTS.md`: repository entry point. Keep it small and reserve it for always-on rules, routing, and high-priority expectations.
- No `CLAUDE.md`: Claude Code v2.1.277+ loads `AGENTS.md` at startup only while no `CLAUDE.md`, `.claude/CLAUDE.md`, or `CLAUDE.local.md` sits in the working directory or above it, so adding one silently replaces `AGENTS.md` for Claude. Sessions that cannot load `AGENTS.md` directly (third-party providers, telemetry disabled) need an uncommitted `CLAUDE.local.md` containing `@AGENTS.md`. Subdirectories hold no `AGENTS.md` or `CLAUDE.md` of their own: the root `AGENTS.md` is the only entry point. A
  submodule that is a repository of its own, such as `concord`, keeps its own.
- `.agents/*.md`: human- and agent-readable reference docs linked from `AGENTS.md`. Use these for detailed project context, commands, architecture, and conventions.
- `.agents/skills/*/SKILL.md`: repo skills shared by Codex and Claude Code. Use these for repeatable workflows that should be discoverable by name and description; `.claude/skills/` holds one symlink per skill so Claude Code finds the same files.
- `.codex/config.toml`: trusted project Codex settings such as MCP, hooks, sandbox, approval, or model defaults.
- `.codex/rules/*.rules`: command permission rules for running commands outside the sandbox. None exist yet. Do not mix these with coding conventions in `.agents/rules.md`.
- `.codex/hooks.json` or `.codex/config.toml` hooks: lifecycle automation such as prompt checks, command validation, or final verification gates.

## Placement Rules

- Put stable team conventions in `AGENTS.md` only when every task must see them without opening another file.
- Put detailed explanations in `.agents/*.md` and link them from `AGENTS.md`.
- Put reusable task workflows in `.agents/skills/<skill-name>/SKILL.md`.
- Put mechanical enforcement in linters, tests, hooks, or `.codex/rules`; do not rely on prose when tooling can enforce the rule.
- Split a rule into the part that can be counted and the part that cannot, and enforce them differently. A rule resting entirely on judgment gets decided at the keyboard, at the moment the exception looks most justified; the comment policy is the worked example, where "is this comment useful" stays prose and review while "are these comments too frequent" became a measured gate. Find the countable half before writing more prose.
- Restate the one-line form of a rule in every context that must obey it, and keep its explanation in one `.agents/*.md` file that the others link to. Prefer a runnable check to either: a gate an agent trips before reporting done outperforms a paragraph asking it to have been careful.
- State a gate's real force. Enforcement differs per tool, and a rule that claims uniform coverage it does not have is worse than one that names the gap.
- Keep user-specific preferences out of the repository. They belong in user-level Codex configuration or user-level skills.

## Repo Skills

Repo skills live under `.agents/skills/*/SKILL.md`, where Codex discovers them directly. Claude Code discovers them
through the symlinks in `.claude/skills/`, one per skill, pointing back at the `.agents/skills/` directory. Both tools
match a task against the skill `name` and `description`, then load the full instructions only when it matches.

## Skill Authoring Rules

- Use lowercase hyphenated names.
- Add a new skill as `.agents/skills/<skill-name>/SKILL.md` plus the matching `.claude/skills/<skill-name>` symlink;
  remove both when retiring a skill.
- Git stores the symlinks as links only where the checkout supports them. A Windows checkout needs
  `core.symlinks=true` and Developer Mode, otherwise the links become plain files and Claude Code loads no repo
  skill there; Codex is unaffected because it reads `.agents/skills/` directly.
- Start descriptions with `Use when...`.
- Describe trigger conditions in the description, not the workflow.
- Keep `SKILL.md` lean; link to `.agents/*.md` for large reference material.
- Add scripts only when deterministic behavior is needed repeatedly.

## Worktrees

Claude Code, Codex, and Gemini each create git worktrees. `tool/worktrees.sh` lists them with their owning tool and
prunes the clean ones (see Worktree Tooling in `.agents/commands.md`). `.claude/worktrees/` is ignored by git;
`.claude/settings.json` is tracked.

In a linked worktree:

- Run `flutter pub get` before committing: without `.dart_tool/package_config.json` the dart-format hook formats with
  the wrong language version and fails the commit.
- A new worktree has empty submodules: `flutter pub get` fails without `plugins/prism_ui` and `flutter test` without
  `concord`. Initialise each path in `.gitmodules` with
  `git submodule update --init --reference <main checkout>/.git/modules/<name> <path>`, which borrows the main
  checkout's objects. Without `--reference` the clone fetches the pinned commit from the remote and fails with
  `not our ref` when the remote does not have it; the failed attempt leaves
  `.git/worktrees/<worktree>/modules/<name>` behind in the main checkout, and a retry fails the same way until that
  directory and the submodule's `.git` file are removed.
- The submodule's git directory lives under `.git/worktrees/<worktree>/modules/`, so initialising leaves the main
  checkout alone. `git submodule deinit` does not: it deletes the `submodule.<name>` section from the `.git/config`
  every worktree shares, and the main checkout's submodules turn uninitialised. Never deinit in a linked worktree;
  `git worktree remove --force` removes one with its submodules initialised.
