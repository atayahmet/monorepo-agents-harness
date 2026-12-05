#!/usr/bin/env bash
#
# install-harness.sh - Phase 1 (core) install of the agent harness, deterministically.
#
# Executes core/install-manifest.txt instead of asking an agent to interpret prose copy steps —
# the failure class behind every "a file never reached the consumer project" bug so far.
# Idempotent: safe to re-run. Never deletes anything; replaced content is moved into
# .agents/.harness-trash/<timestamp>_<pid>/ (purge it yourself with cleanup-harness-trash.sh).
#
# Usage (run from the TARGET repo root):
#   git clone --depth 1 https://github.com/atayahmet/monorepo-agents-harness .agents/.harness-install
#   bash .agents/.harness-install/core/scripts/install-harness.sh
#
#   install-harness.sh [--from <dir>] [--project-name <name>] [--adapter <agent>]... [--no-git-hook] [--sync-only]
#
#   --from <dir>        bundle source to install from (default: this script's own bundle root)
#   --adapter <agent>   also run install-adapter.sh <claude-code|codex|opencode> after the core install
#                       (repeatable). One combined "Needs you:" list, then audit-install.sh; any step that
#                       fails exits 1. An unknown name exits 2 before anything is installed.
#   --project-name <n>  value for {{PROJECT_NAME}} (default: package.json .name, else repo dir name)
#   --no-git-hook       do not wire core/scripts/memory-gate.sh as .git/hooks/pre-commit
#   --sync-only         sync the bundle files only; skip AGENTS.md, workspace scaffolding, project
#                       rules and the git hook. This is the mode a harness UPDATE uses.
#
# Exit codes: 0 = installed and verified, 1 = something did not land (never claims success),
# 2 = usage error. Dependencies: git + coreutils.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
. "$SCRIPT_DIR/harness-common.sh"

SRC="$(cd "$SCRIPT_DIR/../.." && pwd -P)"
PROJECT_NAME=""
WIRE_GIT_HOOK=1
SYNC_ONLY=0
ADAPTERS=()

while [ $# -gt 0 ]; do
  case "$1" in
    --from)         SRC="${2:-}"; shift 2 ;;
    --project-name) PROJECT_NAME="${2:-}"; shift 2 ;;
    --adapter)      [ -n "${2:-}" ] || { echo "install-harness: --adapter needs a name (claude-code, codex or opencode)" >&2; exit 2; }
                    ADAPTERS+=("$2"); shift 2 ;;
    --no-git-hook)  WIRE_GIT_HOOK=0; shift ;;
    --sync-only)    SYNC_ONLY=1; shift ;;
    -h|--help)      sed -n '3,26p' "$0"; exit 0 ;;
    *) echo "install-harness: unknown argument: $1" >&2; exit 2 ;;
  esac
done

ROOT="$(harness_root)"
DEST="$ROOT/.agents/monorepo-agents-harness"
MANIFEST="$SRC/core/install-manifest.txt"

[ -d "$SRC" ] || { echo "install-harness: source dir not found: $SRC" >&2; exit 2; }
SRC="$(cd "$SRC" && pwd -P)"
[ -f "$MANIFEST" ] || { echo "install-harness: not a harness bundle (no core/install-manifest.txt): $SRC" >&2; exit 2; }

if [ -d "$DEST" ]; then
  dest_real="$(cd "$DEST" && pwd -P)"
  case "$SRC" in
    "$dest_real"|"$dest_real"/*)
      echo "install-harness: refusing to install from the installed bundle itself ($SRC)." >&2
      echo "install-harness: that is an update — see core/skills/harness-update/SKILL.md." >&2
      exit 2 ;;
  esac
fi

# Every --adapter name must be an adapter of the source bundle, checked before anything is written.
for a in ${ADAPTERS[@]+"${ADAPTERS[@]}"}; do
  case "$a" in ''|*[!a-z0-9-]*) a_ok=0 ;; *) [ -f "$SRC/adapters/$a/manifest.txt" ] && a_ok=1 || a_ok=0 ;; esac
  if [ "$a_ok" -ne 1 ]; then
    echo "install-harness: unknown adapter: $a (one of: $(ls "$SRC/adapters" 2>/dev/null | grep -v '\.md$' | tr '\n' ' '))" >&2
    exit 2
  fi
done
[ "$SYNC_ONLY" -eq 0 ] || [ "${#ADAPTERS[@]}" -eq 0 ] || { echo "install-harness: --adapter does not combine with --sync-only (an update refreshes adapters with install-adapter.sh --refresh)" >&2; exit 2; }

TRASH=""
followups=()
problems=0

ensure_trash() { [ -n "$TRASH" ] || TRASH="$(harness_trash_dir "$ROOT")"; }
note()  { followups+=("$1"); }
fail()  { echo "install-harness: $1" >&2; problems=$((problems + 1)); }

# --- 1. Sync every manifest row into the installed bundle -----------------------------------
mkdir -p "$DEST"
rows=0
while IFS= read -r row; do
  [ -n "$row" ] || continue
  src_path="$SRC/$row"
  dst_path="$DEST/$row"
  if [ ! -e "$src_path" ]; then
    fail "manifest row missing from the source bundle: $row"
    continue
  fi
  mkdir -p "$(dirname "$dst_path")"
  if [ -e "$dst_path" ]; then
    ensure_trash
    mv "$dst_path" "$TRASH/${row//\//_}" || { fail "could not move aside: $row"; continue; }
  fi
  cp -R "$src_path" "$dst_path" || { fail "could not copy: $row"; continue; }
  rows=$((rows + 1))
  echo "  + $row"
done < <(harness_manifest_rows "$MANIFEST")

# --- 2. Verify the sync deterministically ---------------------------------------------------
while IFS= read -r row; do
  [ -n "$row" ] || continue
  if [ -d "$SRC/$row" ]; then
    bash "$DEST/core/scripts/harness-update.sh" verify-copy "$SRC/$row" "$DEST/$row" >/dev/null \
      || fail "verify failed for directory row: $row"
  elif [ -f "$SRC/$row" ] && ! cmp -s "$SRC/$row" "$DEST/$row"; then
    fail "verify failed for file row: $row"
  fi
done < <(harness_manifest_rows "$MANIFEST")

if [ "$problems" -ne 0 ]; then
  echo "install-harness: $problems problem(s) — install is INCOMPLETE, not proceeding" >&2
  exit 1
fi

VERSION="$(tr -d '[:space:]' <"$DEST/VERSION" 2>/dev/null || true)"
echo "install-harness: synced $rows manifest row(s) — harness v${VERSION:-unknown}"

# --- 2b. Root .gitignore and .gitattributes: merge the fragments' lines (idempotent) -------------
# Each fragment ships as a manifest row; only its LINES land in the project's own file. Every line
# (comments included) is appended only when absent, so re-running never duplicates anything. A line
# is never removed: a project's own rule for the same path stays as it is (issue #90).
# merge_fragment <fragment, relative to the bundle> <target, relative to the repo root>
merge_fragment() {
  local frag="$DEST/$1" tgt="$ROOT/$2" line added=0
  [ -f "$frag" ] || return 0
  [ -e "$tgt" ] || { : > "$tgt"; echo "  + $2 (created)"; }
  # A target that does not end in a newline gets one first, so the first appended line stays a line.
  if [ -s "$tgt" ] && [ -n "$(tail -c 1 "$tgt")" ]; then printf '\n' >> "$tgt"; fi
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    if ! grep -qxF "$line" "$tgt" 2>/dev/null; then
      printf '%s\n' "$line" >> "$tgt"
      added=$((added + 1))
    fi
  done < "$frag"
  if [ "$added" -gt 0 ]; then
    echo "  + $2 += $added line(s) from $1"
  else
    echo "  = $2 already carries $1"
  fi
}
merge_fragment core/gitignore-fragment.txt .gitignore
merge_fragment core/gitattributes-fragment.txt .gitattributes

if [ "$SYNC_ONLY" -eq 1 ]; then
  [ -n "$TRASH" ] && echo "install-harness: previous copies moved to ${TRASH#"$ROOT"/}"
  exit 0
fi

# --- 3. Root AGENTS.md ----------------------------------------------------------------------
[ -n "$PROJECT_NAME" ] || PROJECT_NAME="$(harness_project_name "$ROOT")"
FRAMEWORK="$(harness_framework "$DEST/core/scripts/detect-monorepo-framework.sh")"

if [ ! -e "$ROOT/AGENTS.md" ]; then
  { printf '<!-- monorepo-agents-harness: root-AGENTS.md v%s -->\n\n' "$VERSION"
    harness_resolve_placeholders "$DEST/core/root-AGENTS.md" "$PROJECT_NAME" "$FRAMEWORK"
  } >"$ROOT/AGENTS.md" || fail "could not write AGENTS.md"
  echo "  + AGENTS.md (project: $PROJECT_NAME, framework: $FRAMEWORK)"
  note "Fill in {{PROJECT_GOTCHAS}} in AGENTS.md (or delete the example item) — only you know your project's rules."
else
  echo "  = AGENTS.md exists — left untouched"
  note "AGENTS.md already existed: reconcile it with core/skills/agents-md-merge/SKILL.md (it keeps 100% of your content and asks before writing)."
fi

if [ ! -e "$ROOT/REVIEW.md" ]; then
  { printf '<!-- monorepo-agents-harness: root-REVIEW.md v%s -->\n\n' "$VERSION"
    harness_resolve_placeholders "$DEST/core/root-REVIEW.md" "$PROJECT_NAME" "$FRAMEWORK"
  } >"$ROOT/REVIEW.md" || fail "could not write REVIEW.md"
  echo "  + REVIEW.md (project: $PROJECT_NAME)"
  note "Fill in {{PROJECT_REVIEW_POLICY}} in REVIEW.md (or delete it) — it customizes /monorepo-harness-review for your project."
else
  echo "  = REVIEW.md exists — left untouched"
fi

# --- 4. Per-workspace state -----------------------------------------------------------------
bash "$DEST/core/scripts/scaffold-workspace-agents.sh" || fail "workspace scaffolding failed"
if [ -z "$(bash "$DEST/core/scripts/detect-monorepo-framework.sh" --workspace-dirs 2>/dev/null)" ]; then
  note "No workspace found: list yours in .agents/workspaces.txt (one path or glob per line, e.g. crates/*, or . for a single-package repo), then run .agents/monorepo-agents-harness/core/scripts/scaffold-workspace-agents.sh."
fi

# --- 4b. Project-root starter rules ---------------------------------------------------------
bash "$DEST/core/scripts/scaffold-project-agents.sh" || fail "project rules seed failed"
bash "$DEST/core/scripts/scaffold-knowledge.sh" || fail "knowledge base seed failed"

# --- 5. Universal hard gate -----------------------------------------------------------------
if [ "$WIRE_GIT_HOOK" -eq 1 ]; then
  chmod +x "$DEST/core/scripts/memory-gate.sh" 2>/dev/null || true
  hook_target="../../.agents/monorepo-agents-harness/core/scripts/memory-gate.sh"
  if [ ! -d "$ROOT/.git/hooks" ]; then
    note "No .git/hooks directory — wire core/scripts/memory-gate.sh into CI instead (INSTALL.md)."
  elif [ -L "$ROOT/.git/hooks/pre-commit" ] && [ "$(readlink "$ROOT/.git/hooks/pre-commit")" = "$hook_target" ]; then
    echo "  = .git/hooks/pre-commit already wired to memory-gate.sh"
  elif [ -e "$ROOT/.git/hooks/pre-commit" ]; then
    # The git common dir, not a relative path: git runs this hook in every worktree, and the main
    # checkout's gate must run there, not the committed branch's copy (issue #103).
    note "A .git/hooks/pre-commit already exists — add this line to it yourself: bash \"\$(git rev-parse --git-common-dir)/../.agents/monorepo-agents-harness/core/scripts/memory-gate.sh\""
  else
    ln -s "$hook_target" "$ROOT/.git/hooks/pre-commit" \
      && echo "  + .git/hooks/pre-commit -> memory-gate.sh" \
      || note "Could not create .git/hooks/pre-commit — wire memory-gate.sh manually."
  fi
fi

# --- 6. Move the temporary clone aside ------------------------------------------------------
case "$SRC" in
  "$ROOT"/.agents/.harness-install*)
    ensure_trash
    mv "$SRC" "$TRASH/harness-install-clone" && echo "  - moved the install clone to trash" ;;
esac

# --- 6b. Adapters (--adapter) ----------------------------------------------------------------
# The same script a separate run would use, from the bundle that was just installed. Its follow-ups
# join this script's one list. The first adapter that does not land stops the run: nothing is improvised.
if [ "${#ADAPTERS[@]}" -gt 0 ]; then
  FU_FILE="$(mktemp "${TMPDIR:-/tmp}/harness-followups.XXXXXX")" || FU_FILE=""
  for a in "${ADAPTERS[@]}"; do
    echo
    echo "install-harness: adapter $a"
    if [ -z "$FU_FILE" ] || ! bash "$DEST/core/scripts/install-adapter.sh" "$a" --project-name "$PROJECT_NAME" --followups-file "$FU_FILE"; then
      fail "adapter $a did not install"
      break
    fi
  done
  if [ -n "$FU_FILE" ]; then
    while IFS= read -r line; do [ -z "$line" ] || note "$line"; done < "$FU_FILE"
    rm -f "$FU_FILE"
  fi
  if [ "$problems" -eq 0 ]; then
    echo
    echo "install-harness: audit"
    bash "$DEST/core/scripts/audit-install.sh" || fail "audit-install found gaps (listed above)"
  fi
fi

# --- 7. Report ------------------------------------------------------------------------------
echo
echo "install-harness: core installed (v${VERSION:-unknown})."
if [ "${#ADAPTERS[@]}" -gt 0 ]; then
  echo "install-harness: adapters: ${ADAPTERS[*]}"
else
  echo "install-harness: next -> bash .agents/monorepo-agents-harness/core/scripts/install-adapter.sh <claude-code|codex|opencode>"
fi
if [ "${#followups[@]}" -gt 0 ]; then
  echo
  echo "Needs you:"
  for f in "${followups[@]}"; do echo "  - $f"; done
fi
if [ -n "$TRASH" ]; then
  echo
  echo "Replaced copies were moved (never deleted) to ${TRASH#"$ROOT"/}"
  echo "Purge whenever you like: bash .agents/monorepo-agents-harness/core/scripts/cleanup-harness-trash.sh"
fi

[ "$problems" -eq 0 ]
