#!/usr/bin/env bash
#
# audit-install.sh - post-install/post-update reliability check for the agent harness.
#
# Compares the consumer project's installed state against a bundle-source tree (a fresh clone, or
# the original install source) to catch files that should have landed but didn't — the failure
# class behind real bugs like a missing adapter command or a missing core/root-REVIEW.md.
#
# The expected state is read from the same manifests the installers execute — the bundle whitelist
# core/install-manifest.txt and each adapters/<agent>/manifest.txt — so this check and the install
# can never disagree about what "complete" means.
#
# Usage:
#   audit-install.sh [--against <bundle-source-dir>] [--json]
#
# <bundle-source-dir> defaults to the installed bundle (.agents/monorepo-agents-harness), which
# answers "does my project match the harness I have installed?" — the useful question after an
# install. Point it at a fresh clone (.agents/.harness-update-v<latest>) to instead ask "did this
# update land completely?".
#
# Exit codes: 0 = everything in sync, 1 = at least one gap found, 2 = usage error.
# Dependencies: git + coreutils only. Read-only — never writes or deletes anything.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/harness-common.sh"

ROOT="$(harness_root)"
BUNDLE_DIR="${BUNDLE_DIR:-$ROOT/.agents/monorepo-agents-harness}"
DETECT_SCRIPT="${DETECT_SCRIPT:-$BUNDLE_DIR/core/scripts/detect-monorepo-framework.sh}"

against=""
json=0
while [ $# -gt 0 ]; do
  case "$1" in
    --against) against="${2:-}"; shift 2 ;;
    --json) json=1; shift ;;
    *) echo "audit-install: unknown argument: $1" >&2; exit 2 ;;
  esac
done

[ -n "$against" ] || against="$BUNDLE_DIR"
if [ ! -d "$against" ]; then
  echo "audit-install: no bundle to compare against: $against" >&2
  exit 2
fi

gaps=()
add_gap() { gaps+=("$1"); }
# Worth saying, but not an incomplete install: never changes the exit code.
warnings=()
add_warning() { warnings+=("$1"); }

# --- Check 1: bundle sync — every core/install-manifest.txt row, via harness-update.sh verify-copy ---
check_bundle_sync() {
  local manifest="$against/core/install-manifest.txt" row src dst out rc
  if [ ! -f "$manifest" ]; then
    add_gap "bundle: core/install-manifest.txt missing from $against (not a harness bundle?)"
    return
  fi
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    src="$against/$row"
    dst="$BUNDLE_DIR/$row"
    if [ ! -e "$src" ]; then
      add_gap "bundle: manifest row missing from the source: $row"
      continue
    fi
    if [ ! -e "$dst" ]; then
      add_gap "bundle: not installed: $row"
      continue
    fi
    if [ -d "$src" ]; then
      out="$(bash "$SCRIPT_DIR/harness-update.sh" verify-copy "$src" "$dst" 2>&1)"
      rc=$?
      if [ "$rc" -ne 0 ]; then
        while IFS= read -r line; do
          case "$line" in
            *"missing after copy:"*) add_gap "bundle ($row): ${line#*missing after copy: }" ;;
          esac
        done <<<"$out"
      fi
    elif ! cmp -s "$src" "$dst"; then
      add_gap "bundle stale: $row"
    fi
  done < <(harness_manifest_rows "$manifest")
}

# --- Check 2: adapter entry points, driven by adapters/<agent>/manifest.txt ---
# copy/link rows must exist and match; a retire row's file must be gone. merge/tmpl rows are
# user-owned config — their *absence* is a gap (the adapter is not wired), but their content is
# never compared, because a project is supposed to customize them.
check_adapter_entrypoints() {
  local agent="$1" adapter_dir="$against/adapters/$1" manifest verb path target
  [ -d "$adapter_dir" ] || return 0
  manifest="$adapter_dir/manifest.txt"
  if [ ! -f "$manifest" ]; then
    add_gap "adapter ($agent): manifest.txt missing from $adapter_dir"
    return
  fi
  while read -r verb path target; do
    [ -n "${verb:-}" ] || continue
    case "$verb" in
      copy)
        if [ ! -e "$ROOT/$path" ]; then
          add_gap "entrypoint missing ($agent): $path"
        elif ! cmp -s "$adapter_dir/$path" "$ROOT/$path"; then
          add_gap "entrypoint stale ($agent): $path"
        fi
        ;;
      link)
        if [ ! -e "$ROOT/$path" ]; then
          add_gap "entrypoint missing ($agent, symlink): $path"
        elif [ ! -L "$ROOT/$path" ]; then
          add_gap "entrypoint should be a symlink into the bundle ($agent): $path"
        fi
        ;;
      merge|tmpl)
        [ -e "$ROOT/$path" ] || add_gap "config missing ($agent): $path"
        ;;
      retire)
        if [ -e "$ROOT/$path" ] || [ -L "$ROOT/$path" ]; then
          add_gap "retired entrypoint still present ($agent): $path"
        fi
        ;;
      pointer)
        # A project that has no .agents/pointers.txt gets CLAUDE.md by default, so only a list that
        # exists and leaves the adapter's pointer out is a gap (the adapter's agent would not see it).
        if [ -f "$ROOT/.agents/pointers.txt" ] && ! grep -qxF -- "$path" "$ROOT/.agents/pointers.txt"; then
          add_gap "pointer missing ($agent): .agents/pointers.txt does not list $path — add a line '$path' (agents-tree.sh would not link it)"
        fi
        ;;
      *) add_gap "adapter ($agent): unknown manifest verb '$verb'" ;;
    esac
  done < <(harness_manifest_rows "$manifest")
}

# --- Check 3: root AGENTS.md provenance freshness ---
check_agents_md() {
  local agents_file="$ROOT/AGENTS.md" marker_version installed_version
  if [ ! -f "$agents_file" ]; then
    add_gap "AGENTS.md: missing at repo root"
    return
  fi
  marker_version="$(harness_marker_version "$agents_file" root-AGENTS.md)"
  if [ -z "$marker_version" ]; then
    add_gap "AGENTS.md: no provenance marker on line 1 (expected '<!-- monorepo-agents-harness: root-AGENTS.md vX.Y.Z -->')"
    return
  fi
  [ -f "$BUNDLE_DIR/VERSION" ] || return
  installed_version="$(tr -d '[:space:]' <"$BUNDLE_DIR/VERSION")"
  if harness_semver_is_older "$marker_version" "$installed_version" && [ ! -f "$agents_file.harness-proposed" ]; then
    add_gap "AGENTS.md: provenance marker v$marker_version is older than installed v$installed_version, and no AGENTS.md.harness-proposed is present"
  fi
}

# --- Check 4: root REVIEW.md provenance freshness ---
# core/scripts/reconcile-review-md.sh owns the fix. A file that script leaves alone (no marker, or a
# symlink) is a warning here, never a gap: an update could not close it (issue #133).
check_review_md() {
  local review_file="$ROOT/REVIEW.md" marker_version installed_version
  local fix="bash .agents/monorepo-agents-harness/core/scripts/reconcile-review-md.sh"
  if [ ! -f "$review_file" ]; then
    [ -f "$review_file.harness-proposed" ] || add_gap "REVIEW.md: missing at repo root (run: $fix)"
    return
  fi
  marker_version="$(harness_marker_version "$review_file" root-REVIEW.md)"
  if [ -z "$marker_version" ]; then
    add_warning "REVIEW.md: no provenance marker on line 1 — it is your own file, the harness never updates it"
    return
  fi
  [ -f "$BUNDLE_DIR/VERSION" ] || return
  installed_version="$(tr -d '[:space:]' <"$BUNDLE_DIR/VERSION")"
  if harness_semver_is_older "$marker_version" "$installed_version" && [ ! -f "$review_file.harness-proposed" ]; then
    if [ -L "$review_file" ]; then
      add_warning "REVIEW.md: provenance marker v$marker_version is older than installed v$installed_version — it is a symlink, update its target yourself"
    else
      add_gap "REVIEW.md: provenance marker v$marker_version is older than installed v$installed_version, and no REVIEW.md.harness-proposed is present (run: $fix)"
    fi
  fi
}

# --- Check 5: per-workspace scaffold seeds ---
check_workspace_scaffold() {
  local ws dest f n=0 line
  while IFS= read -r ws; do
    [ -n "$ws" ] || continue
    n=$((n + 1))
    dest="$ws/.agents"
    for f in session-log.md lessons.md todo.md artifacts/AGENTS.md artifacts/index.md intents/AGENTS.md; do
      [ -e "$dest/$f" ] || add_gap "workspace scaffold missing: ${dest#"$ROOT"/}/$f"
    done
    # The workspace's own AGENTS.md (a seed at install, issue #115). The repo-root workspace has the root file.
    [ -e "$ws/AGENTS.md" ] || add_gap "workspace scaffold missing: ${ws#"$ROOT"/}/AGENTS.md (run core/scripts/scaffold-workspace-agents.sh)"
  done < <(bash "$DETECT_SCRIPT" --workspace-dirs 2>/dev/null || true)
  # What the detector says on stderr: a line of .agents/workspaces.txt it could not use.
  while IFS= read -r line; do
    [ -n "$line" ] && add_warning "${line#warning: }"
  done < <(bash "$DETECT_SCRIPT" --workspace-dirs 2>&1 >/dev/null || true)
  [ "$n" -gt 0 ] \
    || add_warning "no workspace found — list yours in .agents/workspaces.txt (one path or glob per line, or . for a single-package repo), then run core/scripts/scaffold-workspace-agents.sh"
}

# --- Check 5c: lessons.md travels with the branch (issue #90) ---
# lessons.md is tracked and merged with merge=union (core/gitattributes-fragment.txt). A project rule
# that ignores it keeps a branch's lessons on one checkout, so each ignored workspace lessons.md is a
# warning, not a gap. A file git tracks is never reported: check-ignore reads a tracked file as not
# ignored, even when a rule also matches it.
check_lessons_shared() {
  local ws f
  while IFS= read -r ws; do
    [ -n "$ws" ] || continue
    if [ "$ws" = "$ROOT" ]; then f=".agents/lessons.md"; else f="${ws#"$ROOT"/}/.agents/lessons.md"; fi
    [ -f "$ROOT/$f" ] || continue
    if git -C "$ROOT" check-ignore -q -- "$f" 2>/dev/null; then
      add_warning "$f is git-ignored: its lessons do not travel with the branch (see docs/worktrees.md, Per-workspace state)"
    fi
  done < <(bash "$DETECT_SCRIPT" --workspace-dirs 2>/dev/null || true)
}

# --- Check 5b: project-root starter-rules seed ---
# The bundle manifest cannot express a destination outside .agents/monorepo-agents-harness/, so the
# starter rules under core/project-rules-template/ get their own bespoke presence check. Only a
# missing file is a gap — content is never compared, because rules are the project's to edit.
check_project_rules() {
  local tdir="$against/core/project-rules-template" f base
  [ -d "$tdir" ] || return 0
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    base="$(basename "$f")"
    [ -e "$ROOT/.agents/rules/$base" ] \
      || add_gap "project rules seed missing: .agents/rules/$base (run core/scripts/scaffold-project-agents.sh)"
  done < <(find "$tdir" -maxdepth 1 -type f -name '*.md' | sort)
}

# --- Check 5c: repo-root knowledge base seed ---
# The KB skeleton (core/knowledge-template/) seeds <repo-root>/knowledge/ for the Karpathy-style
# compiled knowledge layer. Presence-only: content is the project's to maintain. A gap reports the
# seed command. Also flags a missing bundle skill row (agent-neutral, shipped via the core row).
check_knowledge_base() {
  local tdir="$against/core/knowledge-template" kdir="$ROOT/knowledge" f rel
  [ -d "$tdir" ] || return 0
  [ -e "$kdir/schema.md" ] \
    || add_gap "knowledge base seed missing: knowledge/ (run core/scripts/scaffold-knowledge.sh)"
  [ -e "$kdir/index.md" ] \
    || add_gap "knowledge base seed missing: knowledge/index.md (run core/scripts/scaffold-knowledge.sh)"
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    rel="${f#"$tdir"/}"
    [ -e "$kdir/$rel" ] \
      || add_gap "knowledge base seed missing: knowledge/$rel (run core/scripts/scaffold-knowledge.sh)"
  done < <(find "$tdir" -type f -name '*.md' | sort)
  [ -f "$against/core/skills/knowledge-base/SKILL.md" ] \
    || add_gap "knowledge-base skill missing from bundle: core/skills/knowledge-base/SKILL.md"
  [ -f "$against/core/scripts/kb-index.sh" ] \
    || add_gap "kb-index script missing from bundle: core/scripts/kb-index.sh"

  # The derived-index ignore lines must reach the project's own .gitignore — the one consumer file
  # no manifest row can express. Every fragment line (comments included) has to be present verbatim.
  local fragment="$against/core/gitignore-fragment.txt" line
  if [ -f "$fragment" ]; then
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      grep -qxF "$line" "$ROOT/.gitignore" 2>/dev/null \
        || add_gap "gitignore fragment line missing from .gitignore: '$line' (re-run install-harness.sh)"
    done < "$fragment"
  fi
}

# --- Check 6: opencode `instructions` coverage (the one merge-row gap nothing else can see) ---
# opencode installs no skill symlinks: the shared SKILL.md files reach the agent ONLY through the
# `instructions` array of the project's own root opencode.jsonc, which is a `merge` manifest row —
# written once at install, never overwritten afterwards. So a harness upgrade that adds a new shared
# skill physically cannot wire it in; the user must add the line by hand from the
# opencode.jsonc.harness-proposed the installer leaves behind. Check 2 cannot catch that, because
# merge rows are existence-checked only (their content is the project's to customize).
#
# Matching is on the `core/skills/<name>/SKILL.md` suffix, not the full path, so a bundle vendored
# under a non-default prefix is not reported as a gap.
check_opencode_instructions() {
  local proposed="$against/adapters/opencode/opencode.jsonc" project="" c rel entry suffix
  [ -f "$proposed" ] || return 0
  for c in opencode.jsonc opencode.json; do
    if [ -f "$ROOT/$c" ]; then project="$ROOT/$c"; break; fi
  done
  if [ -z "$project" ]; then
    add_gap "opencode: no root opencode.jsonc/opencode.json — the harness \`instructions\` entries have nowhere to live"
    return
  fi
  rel="${project#"$ROOT"/}"
  while IFS= read -r entry; do
    [ -n "$entry" ] || continue
    suffix="core/skills/${entry#*core/skills/}"
    grep -qF "$suffix" "$project" \
      || add_gap "opencode: \`instructions\` in $rel is missing \"$suffix\" (merge it from opencode.jsonc.harness-proposed; the manifest \`merge\` row is always opencode.jsonc)"
  done < <(grep -oE '"[^"]*core/skills/[^"]*SKILL\.md"' "$proposed" | tr -d '"')
}

# --- Check 7: adapter pointer-file imports (template-driven) ---------------------------------
# Some adapters make the agent read the root AGENTS.md through a thin pointer file that imports it
# (claude-code's root CLAUDE.md uses `@AGENTS.md`). That file is a merge/tmpl config row, so an
# existing one is never overwritten — and Check 2 only proves the file exists, never that it still
# imports the single source of truth. A consumer who already had such a file without the import
# silently hides the whole AGENTS.md checklist, the gotchas and the KB-first rule from the agent.
#
# Detection is driven by the shipped template — the first `@<path>` token it carries — never by a
# hardcoded adapter or file name, so a future pointer-based adapter is covered with no change here.
check_pointer_imports() {
  local agent="$1" adapter_dir="$against/adapters/$1" manifest verb path target token
  [ -d "$adapter_dir" ] || return 0
  manifest="$adapter_dir/manifest.txt"
  [ -f "$manifest" ] || return 0
  while read -r verb path target; do
    case "$verb" in tmpl|merge) ;; *) continue ;; esac
    [ -f "$adapter_dir/$path" ] || continue
    token="$(grep -m1 -oE '(^|[[:space:]])@[A-Za-z0-9._/-]+' "$adapter_dir/$path" | tr -d '[:space:]')"
    [ -n "$token" ] || continue
    [ -e "$ROOT/$path" ] || continue   # absent -> Check 2 already reports "config missing"
    grep -qF "$token" "$ROOT/$path" 2>/dev/null \
      || add_gap "$agent: root $path does not import $token — the root AGENTS.md (checklist, gotchas, KB-first rule) never reaches $agent. Add a line '$token' to $path."
  done < <(harness_manifest_rows "$manifest")
}

# An adapter counts as installed once any of its manifest copy rows exists in the project. Derived
# from the manifest rather than a per-agent directory guess, so a project that merely happens to
# have a .claude/ or .agents/skills/ dir is never audited against an adapter it never installed.
adapter_installed() {
  local manifest="$against/adapters/$1/manifest.txt" verb path target
  [ -f "$manifest" ] || return 1
  while read -r verb path target; do
    [ "${verb:-}" = "copy" ] || continue
    [ -e "$ROOT/$path" ] && return 0
  done < <(harness_manifest_rows "$manifest")
  return 1
}

check_bundle_sync

for agent in claude-code opencode codex; do
  adapter_installed "$agent" || continue
  check_adapter_entrypoints "$agent"
  check_pointer_imports "$agent"
  [ "$agent" = "opencode" ] && check_opencode_instructions
done

check_agents_md
check_review_md
check_workspace_scaffold
check_lessons_shared
check_project_rules
check_knowledge_base

# json_array <string>... — a JSON array of strings. Control characters, which JSON forbids raw, become "?".
json_array() {
  local sep="" x
  printf '['
  for x in "$@"; do
    printf '%s"%s"' "$sep" "$(printf '%s' "$x" | LC_ALL=C tr '\000-\037\177' '[?*]' | LC_ALL=C sed 's/\\/\\\\/g; s/"/\\"/g')"
    sep=','
  done
  printf ']'
}

if [ "$json" -eq 1 ]; then
  printf '{"status":"%s","gaps":' "$([ "${#gaps[@]}" -eq 0 ] && echo clean || echo incomplete)"
  json_array ${gaps[@]+"${gaps[@]}"}
  printf ',"warnings":'
  json_array ${warnings[@]+"${warnings[@]}"}
  printf '}\n'
else
  if [ "${#gaps[@]}" -eq 0 ]; then
    echo "audit-install: clean — installed state matches $against"
  else
    echo "audit-install: ${#gaps[@]} gap(s) found against $against" >&2
    for g in "${gaps[@]}"; do
      echo "  - $g" >&2
    done
  fi
  for g in ${warnings[@]+"${warnings[@]}"}; do
    echo "audit-install: warning: $g" >&2
  done
fi

[ "${#gaps[@]}" -eq 0 ]
