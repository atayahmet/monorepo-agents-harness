#!/usr/bin/env bash
# Memory-gate — the HARD enforcement of the plan/spec/memory/verify workflow. Agent-agnostic.
#
# Task artifact convention: <workspace>/.agents/artifacts/task_<YYYY_MM_DD>_<slug>/ where
# <workspace> is any directory of the repo: the ones detect-monorepo-framework.sh --workspace-dirs lists
# (the project's .agents/workspaces.txt, else the detected framework), the repo root, and every other
# place git can see a task dir in. A task is never skipped because of where it lives.
#
# Artifact order (per the AI-native SDLC): 1_spec.md (what) -> 2_plan.md (how) -> 3_memory.md ->
# 4_verify.md. The title file is the SPEC, named 1_spec.md. Backcompat: a legacy task directory
# created under the old naming (where the spec was 2_spec.md and the plan was 1_plan.md) exposes its
# spec as 2_spec.md only, so when 1_spec.md is absent the gate falls back to 2_spec.md as the spec.
#
# Two modes, one contract:
#   default (git pre-commit / CI):  exit 1 when a task dir that reached the BUILD stage is missing
#                                   its spec (1_spec.md, or legacy 2_spec.md), 3_memory.md, or
#                                   (when required) 4_verify.md. Works with ANY agent — or none.
#   --json (Claude Code Stop hook): print a {"decision":"block",...} JSON object under those same
#                                   conditions; silent exit 0 otherwise. Other checkouts are not
#                                   scanned here (issue #144).
#                                   Reads the hook's own input and stands down silently when
#                                   `stop_hook_active` is true, so a block can never repeat itself.
#
# The gate only asks about tasks that REACHED THE BUILD STAGE. `/monorepo-harness-spec` and
# `/monorepo-harness-plan` stop at a stage boundary by design, so a spec-only or plan-only task is
# not "missing memory" — it is not finished being built. The stage is read from one place
# (task-state.sh stage), which answers `build` exactly when the task's plan carries the
# `build_started` field that `/monorepo-harness-build` writes before it implements anything.
#
# Other checkouts of the repository (issue #91): a build-stage task there that is missing memory or
# verify is a WARNING, never a block — another session may own that checkout, and its own commit and
# stop gates block there. It goes to stderr in default mode only; the --json Stop hook does not scan.
#
# 4_verify.md (Feedback Loop enforcement) is only required when the spec's "## Test /
# verification plan" section is not N/A — mirrors the existing research-only exemption for
# tasks with nothing verifiable to check.
#
# Where the helpers come from (issue #103): harness-common.sh, task-state.sh and
# detect-monorepo-framework.sh are loaded from the bundle that holds this script file, following
# symlinks. A symlinked pre-commit hook therefore runs one bundle, the main checkout's, for a commit
# in any worktree. Task dirs, the workspace list and knowledge/ are read from the checkout in the
# current directory. A copy of this file outside a core/scripts/ folder uses that checkout's bundle.
#
# Depends only on git + coreutils; --json mode additionally needs jq (fail-open without it).
# This is the universal replacement for agent-specific stop-hooks on agents that cannot block
# their own stop — wire the default mode as a git pre-commit hook and/or CI step.
#
#   git pre-commit:  ln -s ../../.agents/monorepo-agents-harness/core/scripts/memory-gate.sh .git/hooks/pre-commit
#   CI:              bash .agents/monorepo-agents-harness/core/scripts/memory-gate.sh
#   Claude Stop hook: see adapters/claude-code/.claude/settings.json

set -euo pipefail

JSON_MODE=0
[ "${1:-}" = "--json" ] && JSON_MODE=1

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

# Where this script really is. The installer wires pre-commit as a SYMLINK to this file, and git runs
# that hook for a commit in any worktree: the helpers come from the bundle the link points into, never
# from the checkout being committed, which may hold a branch nobody reviewed.
SELF="${BASH_SOURCE[0]}"
while [ -L "$SELF" ]; do
  link="$(readlink "$SELF")" || break
  case "$link" in /*) SELF="$link" ;; *) SELF="$(dirname "$SELF")/$link" ;; esac
done
SCRIPT_DIR="$(unset CDPATH; cd -P "$(dirname "$SELF")" && pwd)"
# Folders are compared, not path text: a disk that ignores letter case may spell core/scripts another
# way, and a miss here would fall back to the committing checkout's bundle.
if [ "$SCRIPT_DIR" -ef "$SCRIPT_DIR/../../core/scripts" ]; then
  OWN_BUNDLE="${SCRIPT_DIR%/*/*}"
else
  OWN_BUNDLE="$ROOT/.agents/monorepo-agents-harness"   # a copy of the gate outside a bundle
fi
RUNTIME_DIR="${RUNTIME_DIR:-$OWN_BUNDLE}"
BUNDLE_DIR="${BUNDLE_DIR:-$RUNTIME_DIR}"
DETECT_SCRIPT="${DETECT_SCRIPT:-$RUNTIME_DIR/core/scripts/detect-monorepo-framework.sh}"
[ -f "$DETECT_SCRIPT" ] || DETECT_SCRIPT="$BUNDLE_DIR/core/scripts/detect-monorepo-framework.sh"

# The task-dir order is shared with hook-arm-build.sh, so the two scripts cannot disagree about which
# dir of the day is the newest one. Sourced when present and optional on purpose: without it the gate
# loses the report ORDER and the repo-wide scan, and still enforces every listed workspace and the repo
# root — a library that is missing must never be able to switch this gate off.
# A copy of this file (in .git/hooks, say) has no library beside it: RUNTIME_DIR is the second place.
for lib in "$SCRIPT_DIR" "$RUNTIME_DIR/core/scripts" "$BUNDLE_DIR/core/scripts"; do
  if [ -f "$lib/harness-common.sh" ]; then
    . "$lib/harness-common.sh"
    break
  fi
done

# The directories that may hold a task tree, literal paths. Without a detector the two conventional
# parents stand in, so a partial install still enforces what it always did.
workspace_dirs=("$ROOT")
if [ -f "$DETECT_SCRIPT" ]; then
  while IFS= read -r p; do
    [ -n "$p" ] && workspace_dirs+=("$p")
  done < <(bash "$DETECT_SCRIPT" --workspace-dirs 2>/dev/null || true)
else
  for p in "$ROOT"/apps/*/ "$ROOT"/packages/*/; do
    [ -d "$p" ] && workspace_dirs+=("${p%/}")
  done
fi

# Every candidate task dir: the ones in those workspaces, plus the ones git can see anywhere else.
list_task_dirs() {
  local ws d
  for ws in "${workspace_dirs[@]}"; do
    for d in "$ws"/.agents/artifacts/task_*; do
      if [ -d "$d" ]; then printf '%s\n' "$d"; fi
    done
  done
  if declare -F harness_scan_task_dirs >/dev/null 2>&1; then harness_scan_task_dirs "$ROOT"; fi
}

# The stage reader is task-state.sh, and it is the only implementation of "which stage is this
# task in" — the gate asks, it never re-reads the plan itself.
TASK_STATE="${TASK_STATE:-$RUNTIME_DIR/core/scripts/task-state.sh}"
[ -f "$TASK_STATE" ] || TASK_STATE="$BUNDLE_DIR/core/scripts/task-state.sh"

# Newest first BY THE DATE IN ITS NAME (see harness_sort_task_dirs — not by file mtime, which a checkout
# or a rebase moves). Without the library the order is the listing order, which changes what is
# reported first and nothing else. Reads literal paths on stdin, one per line.
order_task_dirs() {
  if declare -F harness_sort_task_dirs >/dev/null 2>&1; then harness_sort_task_dirs; else cat; fi
}

# plan_may_be_build <dir> — a process-free prefilter, never a second stage reader. `task-state.sh stage`
# answers `build` only for a plan (2_plan.md, else legacy 1_plan.md) whose frontmatter carries a
# `build_started` key, so a dir without such a line cannot be one. This only skips: anything it passes
# still goes to `stage`, which stays the one place that decides. It follows frontmatter_field's reading
# (line 1 is `---`, key at line start after optional blanks, stop at the closing `---`), so it can never
# skip what `stage` would call a build. Built-ins only: `read` and `[[ ]]` start no process.
plan_may_be_build() {
  local plan="$1/2_plan.md" content
  [ -f "$plan" ] || plan="$1/1_plan.md"
  [ -f "$plan" ] || return 1
  # One read of the file, then a substring test. A line-by-line `read` loop costs a system call per
  # chunk on every plan (issue #144 follow-up: 18k calls on a 47-worktree checkout). The substring is
  # a superset of the frontmatter key: a plan without the word cannot carry the key, and a body
  # mention only sends the dir to `stage`, which still decides.
  content="$(<"$plan")" || return 1
  [[ "$content" == *build_started* ]]
}

# The task dirs worth enforcing, newest first: the ones that reached the build stage. Picking the
# newest *build* dir rather than the newest dir of the day is what stops a spec written minutes
# later from moving the gate's attention off a build that is still owed memory.
#
# Only a dir whose plan can carry build_started is sorted or handed to the stage reader: both start
# processes per dir, and a checkout with hundreds of finished task dirs paid for every one of them at
# every stop (issue #144). plan_may_be_build is a superset of what `stage` answers `build` for, so the
# result is the same.
build_dirs=()
stage_readable=1
if [ -f "$TASK_STATE" ]; then
  planned_dirs=()
  while IFS= read -r d; do
    if [ -n "$d" ] && plan_may_be_build "$d"; then planned_dirs+=("$d"); fi
  done < <(list_task_dirs)
  ordered_dirs=()
  while IFS= read -r d; do
    if [ -n "$d" ]; then ordered_dirs+=("$d"); fi
  done < <(printf '%s\n' ${planned_dirs[@]+"${planned_dirs[@]}"} | order_task_dirs)
  if [ "${#ordered_dirs[@]}" -gt 0 ]; then
    # One reader process for every candidate, not one per dir: a process per dir dominated the stop
    # on macOS (issue #144). The answers come back one per line, in argument order.
    stages_out=()
    while IFS= read -r s; do stages_out+=("$s"); done < <(bash "$TASK_STATE" stages ${ordered_dirs[@]+"${ordered_dirs[@]}"} 2>/dev/null || true)
    if [ "${#stages_out[@]}" -ne "${#ordered_dirs[@]}" ]; then stage_readable=0; fi
    for i in "${!ordered_dirs[@]}"; do
      [ "$stage_readable" -eq 1 ] || break
      case "${stages_out[$i]:-}" in
        build) build_dirs+=("${ordered_dirs[$i]}") ;;
        none|spec|plan) : ;;
        *) stage_readable=0 ;;   # the reader is missing or unusable
      esac
    done
  fi
else
  stage_readable=0   # no reader file: the fallback below decides, as it always did
fi
if [ "$stage_readable" -eq 0 ]; then
  # No reader means no way to tell a waiting task from a running one. Enforcing the newest dir is
  # what this gate did before and is the safe direction: a gate that cannot read its own stage
  # must not decide there is nothing to enforce. Only here is the whole list sorted.
  newest=()
  while IFS= read -r d; do
    if [ -n "$d" ]; then newest+=("$d"); fi
  done < <(list_task_dirs | order_task_dirs)
  if [ "${#newest[@]}" -gt 0 ]; then build_dirs=("${newest[0]}"); fi
fi
# No build in flight → the day is a spec, a plan or a research task, and there is nothing to enforce
# here (issue #17: a spec-only task must be allowed to end). Other checkouts are still reported.

# 4_verify.md is only required when the spec's "## Test / verification plan" section (resolved from
# 1_spec.md, or legacy 2_spec.md via resolve_spec) says something other than N/A. No spec → nothing
# to require verify against (not this function's job to also flag the missing spec; the callers
# already check that separately).
# Resolve the spec file for a task dir: the canonical 1_spec.md, else the legacy 2_spec.md
# (backcompat so pre-rename task dirs keep passing). Falls back to printing the canonical name so
# callers can flag it as missing when neither exists.
resolve_spec() {
  local dir="$1"
  [ -f "$dir/1_spec.md" ] && { printf '%s\n' "$dir/1_spec.md"; return; }
  [ -f "$dir/2_spec.md" ] && { printf '%s\n' "$dir/2_spec.md"; return; }
  printf '%s\n' "$dir/1_spec.md"
}

verify_required() {
  local dir="$1" spec section
  spec="$(resolve_spec "$dir")"
  [ -f "$spec" ] || return 1
  section="$(awk '/^## Test \/ verification plan/{f=1; next} /^## /{f=0} f' "$spec" 2>/dev/null || true)"
  case "$section" in
    *N/A*) return 1 ;;
    "") return 1 ;;
    *) return 0 ;;
  esac
}

# stop_hook_active — ask the agent's hook input whether this stop is the retry after a block this
# gate already issued. The harness sends the flag; ignoring it is what turned one interruption into
# an unbounded loop. Anything unreadable answers "not a retry": a fix for a blocking loop must never
# double as a way to switch the gate off. stdin is only read when it is a pipe (a hook), never when
# it is a terminal, and never for longer than the timeout below.
stop_hook_active() {
  [ -t 0 ] && return 1
  command -v jq >/dev/null 2>&1 || return 1
  input=""
  while IFS= read -r -t 2 line || [ -n "$line" ]; do
    input="$input$line"
    [ "${#input}" -gt 65536 ] && break
  done
  :   # the loop's last test is a negative one; a function must not return it under `set -e`
  printf '%s' "$input" | jq -e '.stop_hook_active == true' >/dev/null 2>&1
}

# One warning line per unfinished build-stage task in another checkout of this repository. A task this
# checkout has recorded (the other copy is behind), or already enforces itself, is not repeated.
# Without the library or the stage reader there is no warning: this report never decides anything.
#
# This runs at every stop and commit, over every task dir of every other checkout, so keep the cost per
# dir low: finished history stops at the file tests, a spec is read only for a build-stage task, and the
# dirs are not sorted (harness_sort_task_dirs starts several processes per dir, and the order of
# warning lines does not matter; the scan already lists each dir once), and a dir whose plan cannot be
# in the build stage never starts a stage reader (issue #138: a process per dir cost ~25 s a stop).

other_checkout_warnings() {
  declare -F harness_worktree_roots >/dev/null 2>&1 || return 0
  declare -F harness_scan_task_dirs >/dev/null 2>&1 || return 0
  [ -f "$TASK_STATE" ] || return 0
  local wt dir rel missing
  while IFS= read -r wt; do
    [ -n "$wt" ] && [ ! "$wt" -ef "$ROOT" ] || continue
    while IFS= read -r dir; do
      [ -n "$dir" ] || continue
      if [ -f "$dir/3_memory.md" ] && [ -f "$dir/4_verify.md" ]; then continue; fi
      plan_may_be_build "$dir" || continue
      rel="${dir#"$wt"/}"
      [ ! -f "$ROOT/$rel/3_memory.md" ] || continue
      [ "$(bash "$TASK_STATE" stage "$dir" 2>/dev/null || true)" = "build" ] || continue
      missing=""
      [ -f "$dir/3_memory.md" ] || missing="3_memory.md"
      if [ ! -f "$dir/4_verify.md" ] && verify_required "$dir"; then
        missing="${missing:+$missing }4_verify.md"
      fi
      [ -n "$missing" ] || continue
      [ "$(bash "$TASK_STATE" stage "$ROOT/$rel" 2>/dev/null || true)" != "build" ] || continue
      printf 'agent-workflow gate: warning: in the checkout %s, %s is missing: %s. Finish it from a session in that checkout.\n' \
        "$wt" "$rel" "$missing"
    done < <( unset $(git rev-parse --local-env-vars 2>/dev/null)
              harness_scan_task_dirs "$wt" )
  done < <(harness_worktree_roots "$ROOT")
  return 0
}

if [ "$JSON_MODE" -eq 1 ]; then
  # The agent has already been told to finish the task once. Say nothing and let it stop.
  if stop_hook_active; then
    exit 0
  fi
  # Stop-hook mode: gates on 3_memory.md, and on 4_verify.md whenever required (the spec itself is
  # not re-checked here — a build-stage dir always has one, and default mode reports a missing one).
  reason=""
  for dir in ${build_dirs[@]+"${build_dirs[@]}"}; do
    json_missing=()
    [ -f "$dir/3_memory.md" ] || json_missing+=("3_memory.md")
    if verify_required "$dir" && [ ! -f "$dir/4_verify.md" ]; then
      json_missing+=("4_verify.md")
    fi
    [ "${#json_missing[@]}" -eq 0 ] && continue
    reason="agent-workflow: Task is ending but ${dir#"$ROOT"/} is missing: ${json_missing[*]}. Write the missing artifact(s) following the agent-workflow skill templates, then you may stop."
    break
  done
  # The Stop hook does not scan the other checkouts (issue #144): that scan costs a process set per
  # worktree on every stop, and its warning is not a block. Commit and CI (default mode) still report it.
  warnings=""
  [ -n "$reason$warnings" ] || exit 0
  command -v jq >/dev/null 2>&1 || exit 0   # fail-open without jq
  # `|| exit 0` covers a jq that is present but unusable: a Stop hook must never exit non-zero
  # from here, or the agent reports a hook failure instead of a missing artifact.
  jq -n --arg reason "$reason" --arg warnings "$warnings" '
    (if $reason != "" then {decision: "block", reason: $reason} else {} end)
    + (if $warnings != "" then {systemMessage: $warnings} else {} end)' || exit 0
  exit 0
fi

# Default mode, same stage check, same requirements — an agent that cannot block its own stop gets
# the same answer at pre-commit and in CI.
warnings="$(other_checkout_warnings)" || warnings=""
[ -z "$warnings" ] || printf '%s\n' "$warnings" >&2
for dir in ${build_dirs[@]+"${build_dirs[@]}"}; do
  rel="${dir#"$ROOT"/}"
  missing=()
  MISSING_SPEC="$(basename "$(resolve_spec "$dir")")"
  [ -f "$(resolve_spec "$dir")" ] || missing+=("$MISSING_SPEC")
  [ -f "$dir/3_memory.md" ] || missing+=("3_memory.md")
  if verify_required "$dir" && [ ! -f "$dir/4_verify.md" ]; then
    missing+=("4_verify.md")
  fi

  # Knowledge-base coverage gate: once memory exists, the compiled knowledge/ must be current too
  # (kb-ingest.sh is driven by /monorepo-harness-build; task-state.sh check-kb validates the result).
  if [ -f "$dir/3_memory.md" ] && [ -f "$TASK_STATE" ]; then
    if ! bash "$TASK_STATE" check-kb "$dir" >/dev/null 2>&1; then
      missing+=("knowledge-base coverage (check-kb)")
    fi
  fi

  if [ "${#missing[@]}" -gt 0 ]; then
    echo "agent-workflow gate: $rel is missing: ${missing[*]}" >&2
    echo "Write the missing artifact(s) following the agent-workflow skill templates, then retry." >&2
    exit 1
  fi
done

exit 0
