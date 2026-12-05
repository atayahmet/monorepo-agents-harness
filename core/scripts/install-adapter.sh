#!/usr/bin/env bash
#
# install-adapter.sh - Phase 2 (per-agent) install of the agent harness, deterministically.
#
# Executes adapters/<agent>/manifest.txt instead of asking an agent to interpret prose copy,
# symlink and jq-merge steps. Idempotent: safe to re-run.
#
# Usage (run from the TARGET repo root, after install-harness.sh):
#   bash .agents/monorepo-agents-harness/core/scripts/install-adapter.sh claude-code
#
#   install-adapter.sh <claude-code|codex|opencode> [--refresh] [--project-name <name>]
#                      [--followups-file <path>]
#
#   --refresh           run only the copy/link/retire rows; never touch config files (merge/tmpl rows).
#                       This is the mode a harness UPDATE uses: re-running a config merge would
#                       duplicate hook entries, re-running a copy/symlink cannot.
#   --project-name <n>  value for {{PROJECT_NAME}} (default: package.json .name, else repo dir name)
#   --followups-file <p> append the `Needs you:` lines to <p> instead of printing the block, so a caller
#                       (install-harness.sh --adapter) can show one combined list
#
# A `pointer <name>` row adds <name> to .agents/pointers.txt (the pointer files agents-tree.sh links next
# to each AGENTS.md) when absent. It is a config row: skipped in --refresh, never reorders or removes a line.
#
# An existing config file is NEVER modified: the adapter's version is written next to it as
# <file>.harness-proposed and reported, so you (or your agent) merge it deliberately. When the
# template carries an `@<path>` import (e.g. CLAUDE.md importing AGENTS.md) and the existing file
# lacks it, a `Needs you:` line names the exact one-line fix — that import is how the agent sees the
# root AGENTS.md at all.
#
# A `retire` row removes a file an earlier version shipped (a renamed or dropped command). It is moved
# to the trash dir only when its sha256 matches one of the row's hashes; a file with local edits is
# left in place and reported under `Needs you:`.
#
# Exit codes: 0 = every copy/link row satisfied, 1 = at least one did not land, 2 = usage error.
# Dependencies: git + coreutils.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
. "$SCRIPT_DIR/harness-common.sh"

BUNDLE="$(cd "$SCRIPT_DIR/../.." && pwd -P)"
AGENT=""
REFRESH=0
PROJECT_NAME=""
FOLLOWUPS_FILE=""

while [ $# -gt 0 ]; do
  case "$1" in
    --refresh)      REFRESH=1; shift ;;
    --project-name) PROJECT_NAME="${2:-}"; shift 2 ;;
    --followups-file) FOLLOWUPS_FILE="${2:-}"
                    [ -n "$FOLLOWUPS_FILE" ] || { echo "install-adapter: --followups-file needs a path" >&2; exit 2; }
                    shift 2 ;;
    -h|--help)      sed -n '3,25p' "$0"; exit 0 ;;
    -*) echo "install-adapter: unknown argument: $1" >&2; exit 2 ;;
    *)  [ -z "$AGENT" ] || { echo "install-adapter: only one agent per run" >&2; exit 2; }
        AGENT="$1"; shift ;;
  esac
done

ROOT="$(harness_root)"
ADAPTER="$BUNDLE/adapters/$AGENT"
MANIFEST="$ADAPTER/manifest.txt"

if [ -z "$AGENT" ]; then
  echo "install-adapter: which agent? one of: $(ls "$BUNDLE/adapters" 2>/dev/null | tr '\n' ' ')" >&2
  exit 2
fi
[ -f "$BUNDLE/VERSION" ] || { echo "install-adapter: core not installed — run install-harness.sh first" >&2; exit 2; }
[ -f "$MANIFEST" ] || { echo "install-adapter: no manifest for '$AGENT' at $MANIFEST" >&2; exit 2; }

TRASH=""
followups=()
problems=0
applied=0

ensure_trash() { [ -n "$TRASH" ] || TRASH="$(harness_trash_dir "$ROOT")"; }
note() { followups+=("$1"); }
fail() { echo "install-adapter: $1" >&2; problems=$((problems + 1)); }

# ../-prefix that walks from <project-path>'s own directory back to the repo root.
rel_prefix() {
  local dir; dir="$(dirname "$1")"
  [ "$dir" = "." ] && return 0
  printf '%s' "$dir" | awk -F/ '{for (i = 1; i <= NF; i++) printf "../"}'
}

[ -f "$ADAPTER/package.json" ] && \
  note "This adapter ships a package.json — run 'npm install' in ${ADAPTER#"$ROOT"/} before first use."

while read -r verb path target; do
  [ -n "${verb:-}" ] || continue
  case "$verb" in
    copy)
      src="$ADAPTER/$path"
      if [ ! -f "$src" ]; then fail "manifest row missing from the adapter: $path"; continue; fi
      if [ -f "$ROOT/$path" ] && cmp -s "$src" "$ROOT/$path"; then
        echo "  = $path"
      else
        mkdir -p "$(dirname "$ROOT/$path")"
        cp "$src" "$ROOT/$path" && { echo "  + $path"; applied=$((applied + 1)); } \
          || fail "could not copy: $path"
      fi
      ;;
    link)
      if [ -z "${target:-}" ]; then fail "link row without a bundle path: $path"; continue; fi
      if [ ! -e "$BUNDLE/$target" ]; then fail "link target missing from the bundle: $target"; continue; fi
      link_to="$(rel_prefix "$path").agents/monorepo-agents-harness/$target"
      if [ -L "$ROOT/$path" ] && [ "$(readlink "$ROOT/$path")" = "$link_to" ] && [ -e "$ROOT/$path" ]; then
        echo "  = $path"
        continue
      fi
      if [ -e "$ROOT/$path" ] && [ ! -L "$ROOT/$path" ]; then
        ensure_trash
        mv "$ROOT/$path" "$TRASH/${path//\//_}" \
          || { fail "a real file/dir is in the way and could not be moved aside: $path"; continue; }
        note "A real path was in the way at $path — the previous copy is in the trash dir below."
      fi
      mkdir -p "$(dirname "$ROOT/$path")"
      ln -sfn "$link_to" "$ROOT/$path" || { fail "could not symlink: $path"; continue; }
      if [ -e "$ROOT/$path" ]; then echo "  + $path -> $link_to"; applied=$((applied + 1))
      else fail "symlink does not resolve: $path -> $link_to"; fi
      ;;
    retire)
      # retire <project-path> <sha256> [<sha256> ...] — the hashes are the shipped versions.
      if [ -z "${target:-}" ]; then fail "retire row without a sha256: $path"; continue; fi
      if [ ! -e "$ROOT/$path" ] && [ ! -L "$ROOT/$path" ]; then echo "  = $path (retired, absent)"; continue; fi
      sum="$(harness_sha256 "$ROOT/$path" 2>/dev/null)"
      if [ -n "$sum" ] && [ ! -L "$ROOT/$path" ] && [ -f "$ROOT/$path" ] && case " $target " in *" $sum "*) true ;; *) false ;; esac; then
        ensure_trash
        mv "$ROOT/$path" "$TRASH/${path//\//_}" || { fail "could not move the retired file aside: $path"; continue; }
        rmdir "$(dirname "$ROOT/$path")" 2>/dev/null || true
        echo "  - $path (retired)"; applied=$((applied + 1))
      else
        note "$path is retired (no longer part of the harness), but it has local edits, so it was left in place — delete it yourself once you have kept what you need."
      fi
      ;;
    pointer)
      [ "$REFRESH" -eq 1 ] && { echo "  . .agents/pointers.txt (config row, skipped in --refresh)"; continue; }
      case "$path" in ''|AGENTS.md|*[!A-Za-z0-9._-]*) fail "pointer row with an invalid file name: $path"; continue ;; esac
      pfile="$ROOT/.agents/pointers.txt"
      if [ ! -e "$pfile" ]; then
        mkdir -p "$ROOT/.agents"
        printf '# Pointer files agents-tree.sh links next to each AGENTS.md: one plain file name per line.\n# No file means CLAUDE.md only. Add GEMINI.md here if you use Gemini.\n%s\n' "$path" >"$pfile" \
          && { echo "  + .agents/pointers.txt ($path)"; applied=$((applied + 1)); } \
          || fail "could not write: .agents/pointers.txt"
      elif grep -qxF -- "$path" "$pfile" 2>/dev/null; then
        echo "  = .agents/pointers.txt lists $path"
      else
        { if [ -s "$pfile" ] && [ -n "$(tail -c 1 "$pfile")" ]; then printf '\n'; fi; printf '%s\n' "$path"; } >>"$pfile" \
          && { echo "  + .agents/pointers.txt += $path"; applied=$((applied + 1)); } \
          || fail "could not update: .agents/pointers.txt"
      fi
      ;;
    merge|tmpl)
      [ "$REFRESH" -eq 1 ] && { echo "  . $path (config row, skipped in --refresh)"; continue; }
      src="$ADAPTER/$path"
      if [ ! -f "$src" ]; then fail "manifest row missing from the adapter: $path"; continue; fi
      if [ "$verb" = "tmpl" ]; then
        [ -n "$PROJECT_NAME" ] || PROJECT_NAME="$(harness_project_name "$ROOT")"
        [ -n "${FRAMEWORK:-}" ] || FRAMEWORK="$(harness_framework "$BUNDLE/core/scripts/detect-monorepo-framework.sh")"
        rendered="$(harness_resolve_placeholders "$src" "$PROJECT_NAME" "$FRAMEWORK")"
      else
        rendered="$(cat "$src")"
      fi
      token="$(printf '%s\n' "$rendered" | grep -m1 -oE '(^|[[:space:]])@[A-Za-z0-9._/-]+' | tr -d '[:space:]' || true)"
      mkdir -p "$(dirname "$ROOT/$path")"
      if [ ! -e "$ROOT/$path" ]; then
        printf '%s\n' "$rendered" >"$ROOT/$path" && { echo "  + $path"; applied=$((applied + 1)); } \
          || fail "could not write: $path"
      elif printf '%s\n' "$rendered" | cmp -s - "$ROOT/$path"; then
        echo "  = $path"
      else
        printf '%s\n' "$rendered" >"$ROOT/$path.harness-proposed" \
          && { echo "  ~ $path (left untouched; proposal written)"
               note "Merge $path yourself — review with: git diff --no-index $path $path.harness-proposed"
               if [ -n "$token" ] && ! grep -qF "$token" "$ROOT/$path" 2>/dev/null; then
                 note "$path does not import $token — without it the root AGENTS.md (checklist, gotchas, KB-first rule) is never loaded. Add a line '$token' to $path (or merge the proposal)."
               fi; } \
          || fail "could not write the proposal for: $path"
      fi
      ;;
    *) fail "unknown manifest verb '$verb' in $MANIFEST" ;;
  esac
done < <(harness_manifest_rows "$MANIFEST")

if [ ! -e "$ROOT/.git/hooks/pre-commit" ]; then
  note "The universal hard gate is not wired: symlink core/scripts/memory-gate.sh as .git/hooks/pre-commit, or run it in CI."
fi

echo
if [ "$problems" -ne 0 ]; then
  echo "install-adapter: $AGENT INCOMPLETE — $problems problem(s) above" >&2
else
  echo "install-adapter: $AGENT ready ($applied file(s) written/updated)."
  echo "install-adapter: confirm with -> bash .agents/monorepo-agents-harness/core/scripts/audit-install.sh"
fi
if [ "${#followups[@]}" -gt 0 ]; then
  if [ -n "$FOLLOWUPS_FILE" ]; then
    printf '%s\n' "${followups[@]}" >>"$FOLLOWUPS_FILE" || fail "could not write the follow-ups to $FOLLOWUPS_FILE"
  else
    echo
    echo "Needs you:"
    for f in "${followups[@]}"; do echo "  - $f"; done
  fi
fi
if [ -n "$TRASH" ]; then
  echo
  echo "Displaced copies were moved (never deleted) to ${TRASH#"$ROOT"/}"
fi

[ "$problems" -eq 0 ]
