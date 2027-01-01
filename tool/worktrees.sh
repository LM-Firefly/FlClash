#!/usr/bin/env bash

set -euo pipefail

usage() {
  cat <<'USAGE'
usage: tool/worktrees.sh list | prune [--force]

list   Show every worktree with its owner tool and its state:
         dirty    changes or untracked files
         ignored  nothing but ignored files, such as build output or a local configuration
         unknown  git cannot tell
prune  Remove worktrees that are clean, not locked, and not the main checkout. The others are kept,
       each with the command that removes it alone unless it is locked; pass --force to remove all
       but the locked ones.
USAGE
}

owner_of() {
  case "$1" in
    */.claude/worktrees/*) echo claude ;;
    */.codex/worktrees/*) echo codex ;;
    */.gemini/*) echo gemini ;;
    *) echo other ;;
  esac
}

root="$(git rev-parse --show-toplevel)"

each_worktree() {
  git -C "$root" worktree list --porcelain | awk '/^worktree /{print substr($0, 10)}'
}

is_locked() {
  git -C "$root" worktree list --porcelain | awk -v p="$1" '$0=="worktree " p{f=1; next} /^worktree /{f=0} f && /^locked/{found=1} END{exit !found}'
}

# What a repository holds beside its commit, its submodules included: its own status leaves out what
# they ignore, and whatever lies in the directory of one that is not checked out.
files_of() {
  local entry path prefix
  (
    cd "$1" || exit
    git status --porcelain --untracked-files=all --ignored=matching --ignore-submodules=none || exit
    git ls-files -s -z | while IFS= read -r -d '' entry; do
      [[ "$entry" == 160000\ * ]] || continue
      path="./${entry#*$'\t'}"
      [ -d "$path" ] || continue
      prefix="$(git -C "$path" rev-parse --show-prefix)" || exit
      if [ -z "$prefix" ]; then
        files_of "$path" || exit
      else
        find "$path" -mindepth 1 || exit
      fi
    done
  ) 2>/dev/null
}

state_of() {
  local path="$1" files
  if [ ! -d "$path" ]; then
    echo missing
  elif ! files="$(files_of "$path")"; then
    echo unknown
  elif [ -z "$files" ]; then
    echo clean
  elif grep -qv '^!! ' <<<"$files"; then
    echo dirty
  else
    echo ignored
  fi
}

cmd="${1:-list}"
force=0
[ "${2:-}" = "--force" ] && force=1

case "$cmd" in
  list)
    printf '%-8s %-8s %s\n' OWNER STATE PATH
    while IFS= read -r path; do
      printf '%-8s %-8s %s\n' "$(owner_of "$path")" "$(state_of "$path")" "$path"
    done < <(each_worktree)
    ;;
  prune)
    git -C "$root" worktree prune
    while IFS= read -r path; do
      [ "$path" = "$root" ] && continue
      if is_locked "$path"; then
        echo "keep (locked): $path"
        continue
      fi
      state="$(state_of "$path")"
      if [ "$force" -eq 0 ]; then
        case "$state" in
          dirty | ignored | unknown)
            echo "keep ($state): $path"
            printf '  git worktree remove --force %q\n' "$path"
            continue
            ;;
        esac
      fi
      git -C "$root" worktree remove --force "$path" && echo "removed: $path"
    done < <(each_worktree)
    git -C "$root" worktree prune
    ;;
  *)
    usage
    exit 1
    ;;
esac
