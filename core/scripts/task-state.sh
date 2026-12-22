#!/usr/bin/env bash
# task-state — validation of the per-SDLC-stage artifact chain, and the one write the build stage
# needs. Agent-agnostic.
#
# The stage commands (/monorepo-harness-spec, -plan, -build) call this before acting so a stage can
# never be run against a stale or unwarranted input. It mirrors the frontmatter-parsing style of
# memory-gate.sh (plain grep/sed, no dependencies).
#
# `stage` (a read) and `mark-build` (the only write) are the two halves of one question — "has this
# task reached the build stage?" — and they live here so there is exactly one answer to it.
#
# Subcommands (each prints a reason on stdout and exits 1 on failure, 0 on success):
#   check-intent-approved <intent.md> [--pr <pr-ref>]
#                                        — file exists AND, when a PR is named, that PR carries an
#                                          approving review. The PR is the human decision and is
#                                          read through forge.sh, so the forge may be GitHub,
#                                          GitLab, Bitbucket or Gitea and the read may come from
#                                          that platform's CLI or from REST. The intent file is
#                                          consulted ONLY when there is no PR to read; an approval
#                                          that cannot be read is UNKNOWN and is refused, never
#                                          replaced by the file's own `status: approved`. On success
#                                          the source is named, with the reviewer and date from the
#                                          PR review so the caller can record them without
#                                          inventing them.
#   check-intent-self-approvable <intent.md> [--pr <pr-ref>]
#                                        — read-only, for an intent marked `self_approval: true`
#                                          (issue #141). Run it BEFORE writing the approval, so a
#                                          refused PR never leaves a file that says approved. It
#                                          checks the intent (pending or approved, no other `## Review`),
#                                          the opt-in, and on a PR: its state, the review board, the
#                                          author and the changed files (intents only), all through
#                                          forge.sh. Without --pr it uses the
#                                          intent's own `pr:`; an intent with no PR needs the opt-in
#                                          only. Exit 0 = allowed, 1 = refused, 3 = cannot tell.
#   check-spec <spec.md>               — file exists AND frontmatter has `phase: spec`.
#   check-plan <plan.md>               — file exists AND frontmatter has `phase: plan`. Also prints an
#                                        advisory (never a failure) when the plan's `## Related prior
#                                        work` section carries no `- KB:` line — the record that the
#                                        knowledge base was queried before the plan (issue #32).
#   check-chain <plan.md>              — the plan's task dir also has a `1_spec.md`; and, when the
#                                        task was seeded by an intent (a `0_intent.md` reference stub
#                                        is present), that stub's `source:` link resolves to a real
#                                        file and THAT file (the actual intent, never a local copy)
#                                        is approved. Ad-hoc tasks (no `0_intent.md`) are exempt from
#                                        the intent requirement.
#   check-adr <spec.md>                — advisory (no gate): validates the ADRs the spec's
#                                        `## Architectural decisions` section references — each
#                                        linked `adr/NNNN-<title>.md` must exist and carry
#                                        `phase: adr` frontmatter. `N/A` and specs without the
#                                        section pass (backcompat, no ADRs expected).
#   check-red-evidence <task_dir>      — advisory (ALWAYS exits 0, including a missing dir): reads
#                                        the tier from the spec's `## Test / verification plan`
#                                        (`Tier: red-first` or `Tier: evidence-only`; no tier is a
#                                        legacy task and stays silent). For a red-first task, warns
#                                        when `4_verify.md` is missing, when `## Red evidence` is
#                                        missing, or when it is empty / only `N/A`. An unknown
#                                        non-empty tier gets an advisory but is never treated as
#                                        red-first. This checks presence, never test order: a hard
#                                        gate here would reward a filled but empty section.
#   check-kb <task_dir> [--path <kb>]   — gates a task's knowledge-base coverage: when the task has
#                                        `3_memory.md`, the KB must be seeded (knowledge/index.md +
#                                        schema.md present) and the pages the task's memory/verify/ADR
#                                        imply must be cataloged in knowledge/index.md (sources/<slug>,
#                                        decision-records/NNNN-* for each adr, verified-facts/<slug>
#                                        when 4_verify.md exists). Exit 0 when nothing to gate
#                                        (research-only / N/A task, no memory) or fully covered;
#                                        exit 1 (in non-advisory mode) on gaps.
#   stage <task_dir>                     — prints the task's stage and exits 0, always:
#                                          none   — no spec in the dir (nothing to enforce)
#                                          spec   — spec, no plan (the spec stage is waiting)
#                                          plan   — plan, no `build_started` on it (research-only
#                                                   or plan stage; the build has not started)
#                                          build  — the plan carries `build_started`, so the
#                                                   task is being implemented and memory/verify
#                                                   are owed. A dir that does not exist is `none`;
#                                          this subcommand never fails the caller.
#   mark-build <plan.md>                 — the one write: record `build_started: <ISO-8601>` in the
#                                          plan's frontmatter. Refuses anything that is not
#                                          `phase: plan`, and is write-once — a re-run leaves the
#                                          first timestamp, so the record of when the build
#                                          started cannot be rewritten by a later one.
#   sync-commits <memory.md> [--ref <ref>] [--write]
#                                        — repair the `commits:` list of a 3_memory.md after the
#                                          branch was rebased, squashed or force-pushed. A sha is
#                                          the name a commit has ON ONE BRANCH; the change itself
#                                          has an identity that survives the rewrite, its
#                                          `git patch-id --stable`. A sha that is still reachable
#                                          from <ref> is kept as is; one that is not is matched by
#                                          patch-id against the commits on <ref> and rewritten to
#                                          the sha that carries the same change. The frontmatter is
#                                          normalized to the template's shape: `commits: [a, b]`
#                                          plus `patch_ids: [p1, p2]`, the durable join key for
#                                          tools. <ref> defaults to origin/HEAD, then main, then
#                                          master, and the ref actually used is always printed.
#                                          DRY RUN by default; --write applies. A sha that cannot
#                                          be mapped is left in place, named in the report, and the
#                                          command exits 1 — a mapping this script could not read is
#                                          not a mapping it may invent (ADR: a task's commit identity
#                                          is its patch-id). Exit 3 means NOT DONE: the ref itself
#                                          does not resolve, so nothing was compared.
#   merge-intent-pr <intent.md> [--pr <ref>] [--yes] [--reject]
#                                        — merge the intent's own PR, but only on an explicit answer
#                                          and only when the PR itself carries an approving review.
#                                          Reads `pr:` from the intent when --pr is absent; every
#                                          spelling of a ref, on every supported forge, is read by
#                                          forge.sh so the two commands cannot disagree. Without
#                                          --yes it prints what it would do and exits 0 (a dry run
#                                          the caller shows before asking). With --yes it runs the
#                                          forge's merge: a MERGE COMMIT and nothing else, never
#                                          --admin (bypassing branch protection is a human's call),
#                                          never --delete-branch, never
#                                          --squash/--rebase/--auto. An already-merged PR is
#                                          reported and exits 0, so a re-run is harmless; a closed or
#                                          conflicting PR fails. Exit 3 means NOT DONE - the harness
#                                          could not read the PR, so it could not verify anything and
#                                          merged nothing.
#                                          --reject swaps the gate for the REJECT path
#                                          (/monorepo-harness-intent --reject): a PR approval is
#                                          expected to be absent and is never read; the consent is
#                                          the developer's in-turn --yes plus the intent file's own
#                                          `status: rejected` (refused when the file says anything
#                                          else). Everything else — state-first already-merged
#                                          no-op, the forge merge, exit semantics — is unchanged.
#
# Web usage (from the shared bundle root in a consumer project):
#   bash .agents/monorepo-agents-harness/core/scripts/task-state.sh check-intent-approved \
#        apps/api/.agents/intents/intent_2026_08_27_add_auth.md --pr 12
#   bash .agents/monorepo-agents-harness/core/scripts/task-state.sh merge-intent-pr \
#        apps/api/.agents/intents/intent_2026_08_27_add_auth.md --yes
#   bash .agents/monorepo-agents-harness/core/scripts/task-state.sh check-chain \
#        apps/api/.agents/artifacts/task_2026_08_27_add_auth/2_plan.md
#   bash .agents/monorepo-agents-harness/core/scripts/task-state.sh check-adr \
#        apps/api/.agents/artifacts/task_2026_08_27_add_auth/1_spec.md
#   bash .agents/monorepo-agents-harness/core/scripts/task-state.sh check-red-evidence \
#        apps/api/.agents/artifacts/task_2026_08_27_add_auth
#   bash .agents/monorepo-agents-harness/core/scripts/task-state.sh stage \
#        apps/api/.agents/artifacts/task_2026_08_27_add_auth
#   bash .agents/monorepo-agents-harness/core/scripts/task-state.sh mark-build \
#        apps/api/.agents/artifacts/task_2026_08_27_add_auth/2_plan.md
#   bash .agents/monorepo-agents-harness/core/scripts/task-state.sh sync-commits \
#        apps/api/.agents/artifacts/task_2026_08_27_add_auth/3_memory.md --ref main --write

set -euo pipefail

cmd="${1:-}"
[ -n "$cmd" ] || { echo "usage: task-state.sh <check-intent-approved|check-intent-self-approvable|check-spec|check-plan|check-chain|check-adr|check-red-evidence|check-kb|stage|mark-build|sync-commits|merge-intent-pr> <path> [--pr <pr-ref>] [--yes] [--reject] [--path <kb>] [--ref <branch>] [--write]" >&2; exit 2; }
path="${2:-}"
[ -n "$path" ] || { echo "usage: task-state.sh $cmd <path>" >&2; exit 2; }
shift 2 2>/dev/null || true
# `stages` takes any number of dirs: the first is $path, the rest come through the loop below.
stage_dirs=(); [ "$cmd" = stages ] && stage_dirs=("$path")

# Options, each allowed only by the subcommands that read it. --pr is the PR that carries the human
# approval; --yes is the developer's in-turn answer to "merge it now?"; --reject is merge-intent-pr's
# reject-mode gate swap (the intent file's own `status: rejected` replaces the approving review);
# --path relocates the KB; --ref / --write belong to sync-commits alone. Any option a subcommand does
# not read is refused rather than ignored, so a typo in a gate argument can never read as "no PR,
# check the file only" and pass, nor "--yes" silently become a merge, nor a dry run silently become
# a write.
pr_ref=""; merge_now=0; reject_mode=0; kb_path=""; commit_ref=""; commit_write=0
opt_err() {
  echo "task-state: $cmd — '$1' is not a supported option for this subcommand" >&2
  exit 2
}
while [ $# -gt 0 ]; do
  case "$1" in
    --pr)
      case "$cmd" in check-intent-approved|check-intent-self-approvable|merge-intent-pr) ;; *) opt_err "$1" ;; esac
      [ -n "${2:-}" ] || { echo "usage: task-state.sh $cmd <path> --pr <pr-ref>" >&2; exit 2; }
      pr_ref="$2"; shift 2 ;;
    --yes)
      case "$cmd" in merge-intent-pr) merge_now=1; shift ;; *) opt_err "$1" ;; esac ;;
    --reject)
      case "$cmd" in merge-intent-pr) reject_mode=1; shift ;; *) opt_err "$1" ;; esac ;;
    --path)
      case "$cmd" in check-kb) ;; *) opt_err "$1" ;; esac
      [ -n "${2:-}" ] || { echo "usage: task-state.sh $cmd <path> --path <kb>" >&2; exit 2; }
      kb_path="$2"; shift 2 ;;
    --ref)
      case "$cmd" in sync-commits) ;; *) opt_err "$1" ;; esac
      [ -n "${2:-}" ] || { echo "usage: task-state.sh $cmd <path> --ref <branch>" >&2; exit 2; }
      commit_ref="$2"; shift 2 ;;
    --write)
      case "$cmd" in sync-commits) commit_write=1; shift ;; *) opt_err "$1" ;; esac ;;
    *) if [ "$cmd" = stages ]; then stage_dirs+=("$1"); shift; else opt_err "$1"; fi ;;
  esac
done

# frontmatter_field <file> <key> — print the value of a top-level frontmatter key (`key: value`),
# or nothing if the file or key is absent. Only the first fenced `---` block is treated as
# frontmatter; regex-anchored so `key:` values are not matched mid-block.
frontmatter_field() {
  local file="$1" key="$2"
  [ -f "$file" ] || return 1
  awk -v k="$key" '
    NR==1 && $0 !~ /^---[[:space:]]*$/ { exit }
    NR==1 { in_fm=1; next }
    in_fm && $0 ~ /^---[[:space:]]*$/ { exit }
    in_fm && match($0, "^[[:space:]]*" k "[[:space:]]*:[[:space:]]*") {
      print substr($0, RSTART+RLENGTH); exit
    }
  ' "$file"
}

fail() { echo "task-state: $cmd — $1" >&2; exit 1; }

# stage_of <dir> — the one answer to "which stage is this task in": build, plan, spec or none. Used by
# `stage` (one dir) and `stages` (many dirs in one process, for the gate). Exits 0 whatever it finds.
stage_of() {
  local dir="$1" spec plan
  if [ ! -d "$dir" ]; then printf 'none\n'; return 0; fi
  # Legacy layout backcompat, same as the gate: a pre-rename task dir exposes its spec as
  # 2_spec.md and its plan as 1_plan.md.
  spec="$dir/1_spec.md"; [ -f "$spec" ] || spec="$dir/2_spec.md"
  plan="$dir/2_plan.md"; [ -f "$plan" ] || plan="$dir/1_plan.md"
  # The marker is asked first, and it is the only signal that counts on its own. A build whose
  # spec was deleted afterwards is still a build — and the gate must be able to say so, rather
  # than read the dir as "nothing started".
  if [ -f "$plan" ] && [ -n "$(frontmatter_field "$plan" build_started || true)" ]; then
    printf 'build\n'
  elif [ -f "$spec" ]; then
    if [ -f "$plan" ]; then printf 'plan\n'; else printf 'spec\n'; fi
  else
    printf 'none\n'
  fi
}


# prior_art_warning <plan.md> — advisory, never a failure. The plan's `## Related prior work` section
# records whether the knowledge base was queried before the plan, as a `- KB:` line naming the pages
# it returned or the explicit `- KB: no relevant pages` for no hits. That line is the trace issue #32
# asks for: a skipped prior-art step otherwise leaves none, and the stage gates check shape only.
# Missing section, or a section without a `KB:` line, prints one advisory line on stdout and changes
# no exit code — the same fail-open contract as check-adr, so an in-flight plan written before this
# convention is never blocked. The advisory is printed through the same `task-state: <cmd> —` prefix
# as every other message, so a reader sees a warning, not a gate result.
prior_art_warning() {
  local file="$1" section=""
  [ -f "$file" ] || return 0
  section="$(awk '
    /^## Related prior work[[:space:]]*$/ { f=1; next }
    f && /^## / { exit }
    f { print }
  ' "$file" 2>/dev/null || true)"
  if [ -z "$(printf '%s' "$section" | tr -d '[:space:]')" ]; then
    echo "task-state: $cmd — advisory: '$file' has no '## Related prior work' section — record the knowledge base query with a '- KB:' line (a citation, or '- KB: no relevant pages')"
    return 0
  fi
  printf '%s\n' "$section" | grep -qiE '^[[:space:]]*[-*][[:space:]]*KB:[[:space:]]*[^[:space:]]' || \
    echo "task-state: $cmd — advisory: '$file' has '## Related prior work' but no '- KB:' line naming the knowledge base query or its 'no relevant pages' result"
  return 0
}

# frontmatter_list <file> <key> — print a frontmatter list field's values, one per line, for BOTH
# shapes the same field arrives in: the template's inline flow (`commits: [a, b]`) and the block list
# an agent writes by hand (`commits:` then `  - a`). frontmatter_field cannot read either: it takes
# the first line and stops at the newline.
#
# Only the first fenced `---` block is frontmatter, and a block list ends at the first line that is
# neither blank nor a `- ` item — so `patch_ids:` after `commits:` is never swallowed as part of it.
frontmatter_list() {
  local file="$1" key="$2"
  [ -f "$file" ] || return 1
  awk -v k="$key" '
    function trim(s) { gsub(/^[ \t\r]+|[ \t\r]+$/, "", s); return s }
    NR==1 && $0 !~ /^---[ \t]*$/ { exit }
    NR==1 { in_fm=1; next }
    in_fm && $0 ~ /^---[ \t]*$/ { exit }
    in_fm && !seen && match($0, "^[ \t]*" k "[ \t]*:[ \t]*") {
      seen=1
      v=trim(substr($0, RSTART+RLENGTH))
      if (v != "" && v != "[]") {
        gsub(/^\[/, "", v); gsub(/\]$/, "", v)
        n=split(v, parts, ",")
        for (i=1;i<=n;i++) { s=trim(parts[i]); gsub(/^["'\'']|["'\'']$/, "", s); if (s != "") print s }
      }
      block=1
      next
    }
    block && match($0, "^[ \t]*-[ \t]*") {
      s=trim(substr($0, RSTART+RLENGTH))
      gsub(/^["'\'']|["'\'']$/, "", s)
      if (s != "") print s
      next
    }
    block && $0 ~ /^[ \t]*$/ { next }
    block { exit }
  ' "$file"
}

# section_bodies <file> <heading> — print the bodies of every `## <heading>` section, without the
# heading line and without the following section. Heading and lines are trimmed of CR, so a file
# written with CRLF is read the same as one written with LF. Text before the first heading and text
# under any other heading are never printed: the red-first check reads the tier and the evidence
# from their own sections only, so the same words elsewhere cannot make the advisory fire.
section_bodies() {
  local file="$1" heading="$2"
  [ -f "$file" ] || return 0
  awk -v target="$heading" '
    function trim(s) { gsub(/^[ \t\r]+|[ \t\r]+$/, "", s); return s }
    {
      line=$0
      sub(/\r$/, "", line)
      if (line ~ /^## /) {
        in_section = (trim(substr(line, 4)) == target)
        next
      }
      if (in_section) print
    }
  ' "$file" 2>/dev/null || true
}

# section_present <file> <heading> — 0 when the file has a `## <heading>` section, even if empty.
# Paired with section_bodies so the check can tell "the section was never written" from "the section
# was written and left empty" — the two get different advice.
section_present() {
  local file="$1" heading="$2"
  [ -f "$file" ] || return 1
  awk -v target="$heading" '
    function trim(s) { gsub(/^[ \t\r]+|[ \t\r]+$/, "", s); return s }
    { line=$0; sub(/\r$/, "", line) }
    line ~ /^## / && trim(substr(line, 4)) == target { found=1; exit }
    END { exit(found ? 0 : 1) }
  ' "$file" 2>/dev/null
}

# red_tier <spec.md> — print the tier declared by the spec's `## Test / verification plan` section:
# `red-first`, `evidence-only`, `unknown`, or nothing (no tier line, empty value, or no section).
# Only the first tier line counts. Matching is case-insensitive and tolerates a rationale after the
# value (`Tier: red-first — bug fix`), so prose can explain the choice without breaking the check.
red_tier() {
  local spec="$1" value word
  value="$(section_bodies "$spec" "Test / verification plan" \
    | sed -n 's/^[[:space:]]*[Tt][Ii][Ee][Rr][[:space:]]*:[[:space:]]*//p' \
    | head -1 | tr -d '\r' | sed 's/[[:space:]]*$//')"
  [ -n "$value" ] || return 0
  word="$(printf '%s' "$value" | tr '[:upper:]' '[:lower:]' | sed -n 's/^\([a-z][a-z-]*\).*/\1/p')"
  case "$word" in
    red-first|evidence-only) printf '%s' "$word" ;;
    *) printf 'unknown' ;;
  esac
}

# has_red_evidence <verify.md> — 0 when any `## Red evidence` section holds content other than
# whitespace or an `N/A` statement. Multiple sections are all read, so a filled second occurrence
# still counts. An `N/A — reason` line is not evidence: on a red-first task it means the red run was
# not captured, which is exactly what the advisory exists to surface.
has_red_evidence() {
  local file="$1" body meaningful
  [ -f "$file" ] || return 1
  body="$(section_bodies "$file" "Red evidence")"
  meaningful="$(printf '%s\n' "$body" | sed 's/\r$//' | sed '/^[[:space:]]*$/d')"
  [ -n "$meaningful" ] || return 1
  printf '%s\n' "$meaningful" | grep -qvE '^[[:space:]]*N/A([[:space:]]|$|[-—–])' || return 1
  return 0
}

# --- The PR review reader, shared by the gate and the merge -------------------------------------
# Two subcommands answer "is this PR approved?", so the answer is one reader. 0.4.0-rc.5 had this
# inline in check-intent-approved and filtered on state itself after a test showed that trusting
# gh's jq filter let a CHANGES_REQUESTED review through. A second copy of that filter for the merge
# could disagree with the first about the same PR, which is the one bug class a gate cannot have.
#
# 0.4.0-rc.7 moved the read to forge.sh, which is the harness's answer to "where does this project's
# code live and how can a tool reach it". The PR may be on GitHub, GitLab, Bitbucket or Gitea, be
# reached by that platform's CLI or by REST, or be reachable only through a mechanism this shell
# cannot drive (a project MCP server or skill) - and in that last case the answer is that the
# approval is UNKNOWN, not that it is absent. Reading it here would have kept a second, GitHub-only
# copy of that logic, and would have kept inventing an answer on projects this harness cannot see.
FORGE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/forge.sh"

# latest_reviews <pr-ref> — print "<login>\t<state>\t<submittedAt>" for each reviewer's LATEST
# review. Return 1 (reason on stderr) when no read path can be probe-verified or the PR is
# unreadable. The caller then reports the approval as unknown, which is not the same as "not
# approved" and is never replaced by the intent file's own claim.
latest_reviews() {
  bash "$FORGE" reviews "$1" 2>&1
}

# approval_from_pr <pr-ref> — 0 and prints "<reviewer>\t<date>" when the PR is approved; 1 when it is
# not (an approval is required AND no reviewer may be asking for changes); 2 when the PR could not be
# read at all. DISMISSED and COMMENTED are neither an approval nor a block.
#
# The 2 is load-bearing: 0.4.0-rc.6 used to fold "unreadable" into 1, and the file fallback turned
# that into consent. An approval nobody can verify is not an approval.
approval_from_pr() {
  local rows
  if ! rows="$(latest_reviews "$1")"; then
    echo "$rows" >&2
    return 2
  fi
  if [ -z "$rows" ]; then return 1; fi
  # forge.sh already reduces each reviewer to their latest review, so the board this gate reads is
  # the same board the merge gate reads.
  blockers="$(printf '%s\n' "$rows" | awk -F'\t' '$2 == "CHANGES_REQUESTED" || $2 == "REQUEST_CHANGES" { print $1 }')"
  if [ -n "$blockers" ]; then
    blockers="$(printf '%s\n' "$blockers" | tr '\n' ',' | sed 's/,$//')"
    echo "task-state: PR '$1' is not approved — reviewer(s) ${blockers} requested changes" >&2
    return 1
  fi
  ok="$(printf '%s\n' "$rows" | awk -F'\t' '$2 == "APPROVED"' | head -1)"
  [ -n "$ok" ] || return 1
  printf '%s\t%s\n' "$(printf '%s' "$ok" | cut -f1)" "$(printf '%s' "$ok" | cut -f3 | cut -c1-10)"
}

# review_self_approved <intent.md> — 0 when the intent's own `## Review` section has a `Notes:` line that
# starts with "self-approved". A line under any other heading does not count.
review_self_approved() {
  awk '
    /^##[[:space:]]+Review[[:space:]]*$/ { in_r = 1; next }
    /^##[[:space:]]/ { in_r = 0 }
    in_r && /^[-*][[:space:]]*Notes:[[:space:]]*self-approved/ { found = 1 }
    END { exit found ? 0 : 1 }
  ' "$1"
}

# self_approval_from_pr <pr-ref> <intent.md> — 0 and prints the author's login when a PR with NO approving
# review may stand on the developer's own decision (issue #135). Every lock must hold:
#   - the board is readable and no reviewer's latest review requests changes,
#   - forge.sh says self-approval is allowed (the project opted in by hand, or this intent is marked and
#     the project does not forbid it) and the PR author is the logged-in forge user,
#   - the intent says `status: approved` and its `## Review` section says `Notes: self-approved`.
# The file lines alone are never enough - they are written by the agent - so they only confirm what the
# opt-in and the forge's identity already allow. Callers reach this only after approval_from_pr said 1.
self_approval_from_pr() {
  local rows out login
  rows="$(latest_reviews "$1")" || return 1
  if printf '%s\n' "$rows" | awk -F'\t' '$2 == "CHANGES_REQUESTED" || $2 == "REQUEST_CHANGES" { f = 1 } END { exit f ? 0 : 1 }'; then
    return 1
  fi
  [ "$(frontmatter_field "$2" status || true)" = "approved" ] || return 1
  review_self_approved "$2" || return 1
  out="$(bash "$FORGE" self-approval "$1" --intent "$2" 2>/dev/null)" || return 1
  login="$(printf '%s' "$out" | sed -n 's/.*author=\([^ ]*\) .*/\1/p')"
  [ -n "$login" ] || return 1
  printf '%s' "$login"
}

# resolve_gate <pr-ref> <intent.md> — the one answer both subcommands use. Sets gate_kind (real|self) and
# gate_who/gate_date and returns 0 when the PR may be merged; 1 when it may not; 2 when the board could not
# be read (UNKNOWN: the self-approval is never tried then).
gate_kind=""; gate_who=""; gate_date=""
resolve_gate() {
  local st=0 a
  a="$(approval_from_pr "$1")" || st=$?
  case "$st" in
    0) gate_kind="real"; gate_who="$(printf '%s' "$a" | cut -f1)"; gate_date="$(printf '%s' "$a" | cut -f2)"; return 0 ;;
    1) if gate_who="$(self_approval_from_pr "$1" "$2")"; then gate_kind="self"; gate_date=""; return 0; fi
       return 1 ;;
    *) return "$st" ;;
  esac
}

# pr_ref_from_intent <file> — the intent's own `pr:` field, passed through forge.sh's ref reader so
# the value is understood the same way in both places. The template ships the field as a placeholder,
# and a PR URL may name a different repository than the current one. Returns 1 when there is no PR to
# merge (absent or the template placeholder) and 2 when there is a value we cannot parse - the caller
# says which, because "no pr: field" and "a pr: field I cannot read" are different mistakes.
#
# 0.4.0-rc.6 did this normalisation here, with a GitHub-shaped parser: it accepted owner/name#42 and
# /pull/42 and nothing else. A GitLab '!' ref, a Bitbucket /pull-requests/ URL or a self-hosted host
# was a parse failure here even though forge.sh could read it fine - so the harness refused a PR it
# was about to be handed. One reader, one answer.
pr_ref_from_intent() {
  local raw ref
  raw="$(frontmatter_field "$1" pr || true)"
  # The field is hand-written YAML, so quoting is the common case: pr: "42", pr: '42', and a quoted
  # URL all mean the ref without the quotes. Strip one layer of matching surrounding quotes after the
  # placeholder angle brackets, which the template itself ships as pr: <optional PR URL or #number>.
  raw="$(printf '%s' "$raw" | sed -e 's/[[:space:]]*$//' -e 's/^["'\'']//' -e 's/["'\'']$//')"
  raw="${raw//[<>]/}"
  [ -n "$raw" ] || return 1
  # An unexpanded template value is not a malformed ref, it is no ref at all: the intent template
  # ships pr: <optional PR URL or #number>, and agents that fill the field by hand just as easily
  # write {{PR_URL}} or {{pr_url}}. Return the same "no PR" answer as an absent field, so the caller
  # asks for --pr instead of being told to fix a field that was never filled in on purpose.
  case "$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]')" in
    "optional pr url or #number"|none|"{{"*"}}") return 1 ;;
  esac
  # forge.sh owns the spelling of a ref on every platform. It prints "<n> <ref>" and exits 2 on a
  # ref it cannot read, which is this function's "2".
  ref="$(bash "$FORGE" resolve "$raw" 2>/dev/null | sed -n 's/.* id=\([0-9][0-9]*\) .*/\1/p')" || return 2
  if [ -n "$ref" ]; then printf '%s' "$raw"; return 0; fi
  # No id could be extracted: either the value names no pull request, or forge could not resolve it.
  # Ask forge directly which of the two it is rather than guessing here.
  resolved="$(bash "$FORGE" resolve "$raw" 2>&1)" || return 2
  case "$resolved" in
    *"id=<none>"*) printf '%s' "$raw"; return 0 ;;
    *) return 2 ;;
  esac
}

case "$cmd" in
  check-intent-self-approvable)
    [ -f "$path" ] || fail "intent file '$path' missing"
    value="$(frontmatter_field "$path" self_approval || true)"
    value="$(printf '%s' "$value" | sed -e 's/[[:space:]]*#.*$//' -e 's/[[:space:]]*$//' -e "s/^[\"']//" -e "s/[\"']\$//" | tr '[:upper:]' '[:lower:]')"
    [ "$value" = "true" ] || fail "'$path' is not marked 'self_approval: true' - approve its PR with /monorepo-harness-intent --approve instead"
    value="$(frontmatter_field "$path" status || true)"
    case "$value" in
      pending|approved) ;;
      *) fail "'$path' has status '${value:-<none>}' - only a pending or approved intent can be self-approved" ;;
    esac
    if section_present "$path" "Review"; then
      review_self_approved "$path" || \
        fail "'$path' already has a ## Review section without 'Notes: self-approved' - an intent has one Review section, ever"
    else
      [ "$value" != "approved" ] || \
        fail "'$path' says approved but has no ## Review section - fix the record; a section is never invented for it"
    fi
    if [ -z "$pr_ref" ]; then
      pr_status=0
      pr_ref="$(pr_ref_from_intent "$path")" || pr_status=$?
      [ "$pr_status" -ne 2 ] || fail "the intent's 'pr:' field is '$(frontmatter_field "$path" pr || true)', which names no PR this harness can read - fix it or pass --pr <pr-ref>"
    fi
    if [ -z "$pr_ref" ]; then
      forge_out="$(bash "$FORGE" self-approval --opt-in-only --intent "$path" 2>&1)" || {
        printf '%s\n' "$forge_out" >&2
        fail "'$path' may not be self-approved"
      }
      echo "task-state: $cmd — allowed, no PR on the intent, so no author to check — $path"
      exit 0
    fi
    forge_status=0
    state_line="$(bash "$FORGE" state "$pr_ref" 2>&1)" || forge_status=$?
    if [ "$forge_status" -ne 0 ]; then
      printf '%s\n' "$state_line" >&2
      echo "task-state: $cmd — PR '$pr_ref' could not be read, so this is UNKNOWN - a real approving review is still needed" >&2
      exit 3
    fi
    case "$state_line" in
      *state=MERGED*) pr_word="merged" ;;
      *state=OPEN*) pr_word="open" ;;
      *state=CLOSED*) fail "PR '$pr_ref' is closed without a merge - there is nothing to approve" ;;
      *) echo "task-state: $cmd — PR '$pr_ref' has a state this harness does not know: $state_line" >&2; exit 3 ;;
    esac
    if ! rows="$(latest_reviews "$pr_ref")"; then
      printf '%s\n' "$rows" >&2
      echo "task-state: $cmd — the review board of PR '$pr_ref' could not be read, so this is UNKNOWN" >&2
      exit 3
    fi
    blockers="$(printf '%s\n' "$rows" | awk -F'\t' '$2 == "CHANGES_REQUESTED" || $2 == "REQUEST_CHANGES" { print $1 }' | tr '\n' ',' | sed 's/,$//')"
    [ -z "$blockers" ] || fail "PR '$pr_ref' cannot be self-approved - reviewer(s) ${blockers} requested changes"
    forge_status=0
    forge_out="$(bash "$FORGE" self-approval "$pr_ref" --intent "$path" 2>&1)" || forge_status=$?
    if [ "$forge_status" -ne 0 ]; then
      printf '%s\n' "$forge_out" >&2
      [ "$forge_status" -eq 1 ] && exit 1
      exit 3
    fi
    login="$(printf '%s' "$forge_out" | sed -n 's/.*author=\([^ ]*\) .*/\1/p')"
    echo "task-state: $cmd — allowed (PR $pr_ref $pr_word, author ${login:-<unknown>}) — $path"
    ;;
  check-intent-approved)
    [ -f "$path" ] || fail "intent file '$path' missing"
    # An approving review on the intent's PR *is* the human decision; the file is the record of it.
    # So when a PR exists it is read first, and the file is only consulted when there is no PR to
    # read - which is the direction that cannot invent consent.
    #
    # 0.4.0-rc.7 removed the other half of that rule. rc.6 fell back to the file when the PR could
    # not be READ, and on a non-GitHub project the PR was never readable, so a `status: approved`
    # line in a file the same agent had just written stood in for a human decision that never
    # happened. An unreadable PR is now a refusal: the approval is UNKNOWN, not absent, and UNKNOWN
    # is not a yes. The file is still authoritative for the one case where no PR exists.
    pr_checked="no"
    if [ -n "$pr_ref" ]; then
      pr_checked="yes"
      pr_status=0
      approval="$(approval_from_pr "$pr_ref")" || pr_status=$?
      case "$pr_status" in
        0)
          printf 'task-state: intent approved (source: PR %s, reviewer %s, %s) — %s\n' \
            "$pr_ref" "$(printf '%s' "$approval" | cut -f1)" "$(printf '%s' "$approval" | cut -f2)" "$path"
          exit 0 ;;
        2) fail "the approval on PR '$pr_ref' could not be read, so it is UNKNOWN — not approved and not refused. Answer in this turn, or merge it on the forge yourself; this gate will not read an intent file in place of a human decision" ;;
        *)
          # No approving review. The one other way in is the self-approval path (issue #135): the
          # project opted in and the PR author is the only reviewer. Anything short of that refuses below.
          if self_login="$(self_approval_from_pr "$pr_ref" "$path")"; then
            printf 'task-state: intent approved (source: PR %s, self-approved by %s) — %s\n' "$pr_ref" "$self_login" "$path"
            exit 0
          fi ;;
      esac
    fi
    value="$(frontmatter_field "$path" status || true)"
    if [ "$value" != "approved" ]; then
      if [ "$pr_checked" = "yes" ]; then
        fail "intent '$path' is not approved (status: '${value:-<none>}') and PR '$pr_ref' carries no approving review — both sources were checked"
      fi
      fail "intent '$path' is not approved (status: '${value:-<none>}')"
    fi
    if [ "$pr_checked" = "yes" ]; then
      fail "PR '$pr_ref' carries no approving review, and the intent file is not consulted in its place: an intent is merged on a human decision, not on a line in a file the agent wrote"
    fi
    echo "task-state: intent approved (source: file, no PR to read) — $path"
    ;;
  check-spec)
    [ -f "$path" ] || fail "spec file '$path' missing"
    value="$(frontmatter_field "$path" phase || true)"
    [ "$value" = "spec" ] || fail "'$path' is not a spec (phase: '${value:-<none>}')"
    echo "task-state: spec valid — $path"
    ;;
  check-plan)
    [ -f "$path" ] || fail "plan file '$path' missing"
    value="$(frontmatter_field "$path" phase || true)"
    [ "$value" = "plan" ] || fail "'$path' is not a plan (phase: '${value:-<none>}')"
    echo "task-state: plan valid — $path"
    prior_art_warning "$path"
    ;;
  check-chain)
    dir="$(dirname "$path")"
    [ -f "$path" ] || fail "plan file '$path' missing"
    value="$(frontmatter_field "$path" phase || true)"
    [ "$value" = "plan" ] || fail "'$path' is not a plan (phase: '${value:-<none>}')"
    [ -f "$dir/1_spec.md" ] || fail "task dir '$dir' is missing 1_spec.md"
    if [ -f "$dir/0_intent.md" ]; then
      ref_phase="$(frontmatter_field "$dir/0_intent.md" phase || true)"
      [ "$ref_phase" = "intent-ref" ] || \
        fail "task '$dir' has 0_intent.md but its 'phase:' is not 'intent-ref' (found: '${ref_phase:-<none>}') — it must be a reference stub, never a copy of the intent"
      src="$(frontmatter_field "$dir/0_intent.md" source || true)"
      [ -n "$src" ] || \
        fail "task '$dir' has 0_intent.md but it has no 'source:' frontmatter pointing at the original intent"
      srcpath="$dir/$src"
      [ -f "$srcpath" ] || \
        fail "task '$dir' is intent-seeded but its 0_intent.md source '$src' does not exist"
      ival="$(frontmatter_field "$srcpath" status || true)"
      [ "$ival" = "approved" ] || \
        fail "task '$dir' is intent-seeded (0_intent.md → $src) but that intent is not approved (status: '${ival:-<none>}')"
      echo "task-state: chain valid — spec + plan present, intent approved ($src) — $dir"
    else
      echo "task-state: chain valid — spec + plan present, ad-hoc (no intent required) — $dir"
    fi
    prior_art_warning "$path"
    ;;
  merge-intent-pr)
    [ -f "$path" ] || fail "intent file '$path' missing"
    if [ -z "$pr_ref" ]; then
      pr_status=0
      pr_ref="$(pr_ref_from_intent "$path")" || pr_status=$?
      case "$pr_status" in
        0) : ;;
        2) fail "the intent's 'pr:' field is '$(frontmatter_field "$path" pr || true)' which is neither a PR number, an 'owner/name#number' nor a PR URL — fix the field or pass --pr <pr-ref>" ;;
        *) fail "no PR to merge — pass --pr <pr-ref> or give the intent a 'pr:' field with the PR URL or #number" ;;
      esac
    fi
    # State first, approval second. An already-merged PR is a no-op whatever its reviews say, so
    # reading the board before the gate is what makes this idempotent instead of a second refusal
    # the caller has to interpret. The approval still gates the only write below.
    #
    # forge.sh answers the same question for the merge itself, but the caller needs the answer
    # BEFORE it decides whether to gate at all: refusing an already-merged PR for "no approving
    # review" is a false alarm about work that is already done.
    forge_status=0
    state_line="$(bash "$FORGE" state "$pr_ref" 2>&1)" || forge_status=$?
    case "$forge_status" in
      0) : ;;
      3) forge_problem="the harness could not read PR $pr_ref at all" ;;
      *) forge_problem="$(printf '%s' "$state_line" | tail -1)" ;;
    esac
    if [ "$forge_status" -ne 0 ]; then
      printf '%s\n' "$state_line" >&2
      if [ "$forge_status" -eq 3 ]; then
        echo "task-state: $cmd — nothing merged. Ask the developer to merge PR $pr_ref by hand, or install a CLI/token for the forge it lives on" >&2
        exit 3
      fi
      fail "$forge_problem"
    fi
    case "$state_line" in
      *"state=MERGED"*)
        echo "task-state: $cmd — PR $pr_ref is already merged; nothing to do — $path"
        exit 0 ;;
    esac
    # Reject mode (the /monorepo-harness-intent --reject path): a PR approval is expected to be
    # ABSENT and is never read here. The consent is the developer's in-turn --yes plus the decision
    # already written to the intent file, so the gate is the file's own `status: rejected` —
    # anything else is refused by name. This is not the rc.6 fallback mistake: there the file stood
    # in for a human review that could not be read; here the file IS the human decision, written in
    # the current turn, and no review is consulted on any path.
    if [ "$reject_mode" -eq 1 ]; then
      intent_status="$(frontmatter_field "$path" status || true)"
      if [ "$intent_status" != "rejected" ]; then
        fail "refusing to merge PR '$pr_ref' in reject mode — the intent's status is '${intent_status:-<none>}', not 'rejected'. Record the rejection (status: rejected + a ## Review section) before merging"
      fi
      if [ "$merge_now" -eq 0 ]; then
        forge_out="$(bash "$FORGE" merge "$pr_ref" --explain 2>&1)" || {
          printf '%s\n' "$forge_out" >&2
          printf 'task-state: %s — nothing merged on PR %s. The reason is above; nothing was changed on the forge\n' \
            "$cmd" "$pr_ref" >&2
          exit 3
        }
        printf 'forge: %s\n' "$forge_out"
        printf 'task-state: %s — reject mode: the intent records status: rejected — %s\n' "$cmd" "$path"
        echo "task-state: $cmd — nothing merged. Re-run with --yes only after the developer answers yes in this turn"
        exit 0
      fi
      merge_status=0
      merge_out="$(bash "$FORGE" merge "$pr_ref" 2>&1)" || merge_status=$?
      printf 'forge: %s\n' "$merge_out"
      if [ "$merge_status" -ne 0 ]; then
        printf 'task-state: %s — nothing merged on PR %s. The reason is above; nothing was changed on the forge\n' \
          "$cmd" "$pr_ref" >&2
        [ "$merge_status" -eq 3 ] && exit 3
        exit 1
      fi
      echo "task-state: $cmd — merged PR $pr_ref, reject mode (the intent records status: rejected) — $path"
      exit 0
    fi
    if [ "$merge_now" -eq 0 ]; then
      forge_out="$(bash "$FORGE" merge "$pr_ref" --explain 2>&1)" || {
        printf '%s\n' "$forge_out" >&2
        printf 'task-state: %s — nothing merged on PR %s. The reason is above; nothing was changed on the forge\n' \
          "$cmd" "$pr_ref" >&2
        exit 3
      }
      printf 'forge: %s\n' "$forge_out"
      # The approval the developer is being shown has to be read from the same board, not asserted.
      gate_status=0; resolve_gate "$pr_ref" "$path" || gate_status=$?
      if [ "$gate_status" -ne 0 ]; then
        fail "refusing to plan a merge of PR '$pr_ref' — it carries no approving review. Merging an intent nobody approved is the one mistake this command exists to prevent"
      fi
      if [ "$gate_kind" = "self" ]; then
        printf 'task-state: %s — self-approved by %s (no approving review: the project opted in and the PR author is the only reviewer)\n' "$cmd" "$gate_who"
      else
        printf 'task-state: %s — approved by %s on %s\n' "$cmd" "$gate_who" "$gate_date"
      fi
      echo "task-state: $cmd — nothing merged. Re-run with --yes only after the developer answers yes in this turn"
      exit 0
    fi
    # --yes given: the approval is still re-read here, so a caller cannot pass --yes to skip the gate.
    # forge.sh re-reads the state, refuses a closed or conflicting PR, and reports a REST merge only
    # when the response itself confirms it.
    gate_status=0; resolve_gate "$pr_ref" "$path" || gate_status=$?
    if [ "$gate_status" -ne 0 ]; then
      fail "refusing to merge PR '$pr_ref' — it carries no approving review. Merging an intent nobody approved is the one mistake this command exists to prevent"
    fi
    merge_status=0
    merge_out="$(bash "$FORGE" merge "$pr_ref" 2>&1)" || merge_status=$?
    printf 'forge: %s\n' "$merge_out"
    if [ "$merge_status" -ne 0 ]; then
      printf 'task-state: %s — nothing merged on PR %s. The reason is above; nothing was changed on the forge\n' \
        "$cmd" "$pr_ref" >&2
      [ "$merge_status" -eq 3 ] && exit 3
      exit 1
    fi
    if [ "$gate_kind" = "self" ]; then
      echo "task-state: $cmd — merged PR $pr_ref, self-approved by $gate_who — $path"
    else
      echo "task-state: $cmd — merged PR $pr_ref, approved by $gate_who — $path"
    fi
    ;;
  check-kb)
    dir="$path"
    [ -d "$dir" ] || fail "task dir '$dir' does not exist"
    # Research-only / N/A tasks have no 3_memory.md — nothing to gate.
    [ -f "$dir/3_memory.md" ] || {
      echo "task-state: check-kb — no 3_memory.md (research-only / N/A task), nothing to gate — $dir"
      exit 0
    }
    # --path was parsed into kb_path by the shared option loop above; default <toplevel>/knowledge
    if [ -n "$kb_path" ]; then
      kb="$kb_path"
    else
      top="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
      kb="$top/knowledge"
    fi
    # The KB must be seeded and structurally sound before coverage is claimed.
    [ -f "$kb/index.md" ] || fail "knowledge-base '$kb/index.md' missing — seed it first (core/scripts/scaffold-knowledge.sh)"
    [ -f "$kb/schema.md" ] || fail "knowledge-base '$kb/schema.md' missing — seed it first (core/scripts/scaffold-knowledge.sh)"
    slug="$(basename "$dir")"
    gaps=""
    # Sources synopsis must be cataloged.
    if ! grep -qF "sources/$slug.md" "$kb/index.md"; then
      gaps="$gaps sources/$slug.md not in knowledge/index.md"
    fi
    # One decision-record row per raw adr/NNNN-*.md.
    if [ -d "$dir/adr" ]; then
      for adr in "$dir"/adr/*.md; do
        [ -f "$adr" ] || continue
        base="$(basename "$adr")"
        if ! grep -qF "$base" "$kb/index.md"; then
          gaps="$gaps decision-records/$base not in knowledge/index.md"
        fi
      done
    fi
    # Verified-facts page when 4_verify.md exists.
    if [ -f "$dir/4_verify.md" ]; then
      if ! grep -qF "verified-facts/$slug.md" "$kb/index.md"; then
        gaps="$gaps verified-facts/$slug.md not in knowledge/index.md"
      fi
      if [ ! -f "$kb/verified-facts/$slug.md" ]; then
        gaps="$gaps verified-facts/$slug.md missing"
      fi
    fi
    # Catalog lint (issue #75): within one `### ` section, a second table separator row means a
    # repeated header pair, and a link target cited by two rows means a duplicated page key.
    lint="$(awk '
      /^### / { sec=$0; seps=0; delete seen; next }
      /^#/ { sec=""; next }
      sec == "" || !/^\|/ { next }
      /^\| *-+ *\|/ { if (++seps == 2) printf " repeated table header under %s;", sec; next }
      {
        s=$0
        while (match(s, /\]\([^)]*\)/)) {
          t=substr(s, RSTART + 2, RLENGTH - 3)
          if (seen[t]++ == 1) printf " duplicate row for %s under %s;", t, sec
          s=substr(s, RSTART + RLENGTH)
        }
      }
    ' "$kb/index.md")"
    [ -z "$lint" ] || gaps="$gaps knowledge/index.md catalog damaged:${lint%;} (keep one header pair and one row per page)"
    if [ -n "$gaps" ]; then
      fail "knowledge-base coverage incomplete for '$dir':$gaps — run core/scripts/kb-ingest.sh $dir after the agent adds the pages"
    fi
    echo "task-state: check-kb — knowledge-base coverage complete — $dir → $kb"
    ;;
  check-adr)
    [ -f "$path" ] || fail "spec file '$path' missing"
    value="$(frontmatter_field "$path" phase || true)"
    [ "$value" = "spec" ] || fail "'$path' is not a spec (phase: '${value:-<none>}')"
    dir="$(dirname "$path")"
    section="$(awk '
      /^## Architectural decisions[[:space:]]*$/ { f=1; next }
      f && /^## / { exit }
      f { print }
    ' "$path")"
    [ -n "$section" ] || {
      echo "task-state: check-adr — no '## Architectural decisions' section (pre-existing spec, none expected) — $path"
      exit 0
    }
    refs="$(printf '%s\n' "$section" | grep -oE 'adr/[0-9]{4}-[A-Za-z0-9._-]+\.md' | sort -u || true)"
    if [ -n "$refs" ]; then
      for r in $refs; do
        [ -f "$dir/$r" ] || fail "spec '$path' references '$r' but the file is missing in task dir '$dir'"
        av="$(frontmatter_field "$dir/$r" phase || true)"
        [ "$av" = "adr" ] || fail "adr file '$r' has no 'phase: adr' frontmatter (phase: '${av:-<none>}')"
      done
      echo "task-state: check-adr — $(printf '%s\n' "$refs" | wc -l | tr -d ' ') referenced ADR(s) valid — $path"
      exit 0
    fi
    # No adr/ links: valid only when the section declares N/A (word-boundary match, so incidental
    # "N/A" inside prose is not enough once the section references real files — but here there are none).
    if printf '%s\n' "$section" | grep -qE '(^|[^A-Za-z0-9])N/A([^A-Za-z0-9]|$)'; then
      echo "task-state: check-adr — spec declares no ADRs (N/A), nothing to validate — $path"
      exit 0
    fi
    fail "spec '$path' has '## Architectural decisions' but references no adr/ files — write the ADR(s) or state N/A"
    ;;
  check-red-evidence)
    # Advisory by contract: every path below exits 0. A task with no spec, a missing directory, or a
    # malformed section is not something this check may turn into a blocker — the memory-gate owns
    # blocking, and issue #46 explicitly starts this rule advisory.
    dir="$path"
    [ -d "$dir" ] || exit 0
    spec="$dir/1_spec.md"; [ -f "$spec" ] || spec="$dir/2_spec.md"
    [ -f "$spec" ] || exit 0
    tier="$(red_tier "$spec" || true)"
    case "$tier" in
      "") exit 0 ;;                        # no tier line: legacy task, never nagged
      evidence-only) exit 0 ;;             # red is not expected for this kind of work
      unknown)
        echo "task-state: check-red-evidence — advisory: '$spec' has an unknown tier in '## Test / verification plan' — expected 'Tier: red-first' or 'Tier: evidence-only'; no red evidence is required"
        exit 0 ;;
    esac
    verify="$dir/4_verify.md"
    if [ ! -f "$verify" ]; then
      echo "task-state: check-red-evidence — advisory: red-first task '$dir' has no 4_verify.md — record the pre-implementation failure under '## Red evidence'"
      exit 0
    fi
    if ! has_red_evidence "$verify"; then
      if section_present "$verify" "Red evidence"; then
        echo "task-state: check-red-evidence — advisory: red-first task '$dir' has an empty '## Red evidence' section (or only N/A) — paste the verbatim failure seen before the implementation"
      else
        echo "task-state: check-red-evidence — advisory: red-first task '$dir' has no '## Red evidence' section — add it and paste the verbatim pre-implementation failure"
      fi
      exit 0
    fi
    echo "task-state: check-red-evidence — red-first evidence present — $dir"
    exit 0
    ;;
  stage)
    # The one answer to "which stage is this task in". Exits 0 whatever it finds — a caller asks this
    # to decide what to enforce, and a dir with no spec is a legitimate answer, not an error.
    stage_of "$path"
    ;;
  stages)
    # The same answer for every dir given, one per line in argument order, from the same function.
    # The gate asks once for all its candidates: a process per dir dominated the stop on macOS (#144).
    for d in ${stage_dirs[@]+"${stage_dirs[@]}"}; do stage_of "$d"; done
    ;;
  mark-build)
    [ -f "$path" ] || fail "plan file '$path' missing"
    value="$(frontmatter_field "$path" phase || true)"
    [ "$value" = "plan" ] || fail "'$path' is not a plan (phase: '${value:-<none>}')"
    # Write-once. The field records when the build started; a second call is a re-run of the same
    # build, and letting it move the timestamp would make the record a function of how often the
    # command was repeated.
    existing="$(frontmatter_field "$path" build_started || true)"
    if [ -n "$existing" ]; then
      echo "task-state: build already started — $path (build_started: $existing)"
      exit 0
    fi
    stamped="$(date +%Y-%m-%dT%H:%M:%S%z)"
    # Inserted as a new frontmatter line right after `phase: plan`, so the rest of the file — and any
    # line numbers a tool cached — is untouched. awk rewrites in place through a temp file; a failure
    # leaves the original plan exactly as it was.
    tmp="$path.task-state.$$"
    if ! awk -v ts="$stamped" '
      NR==1 && $0 !~ /^---[[:space:]]*$/ { print; next }
      { print }
      !done && $0 ~ /^[[:space:]]*phase[[:space:]]*:[[:space:]]*plan[[:space:]]*$/ { print "build_started: " ts; done=1 }
    ' "$path" >"$tmp" 2>/dev/null; then
      rm -f "$tmp"
      fail "could not write 'build_started' into '$path'"
    fi
    if ! mv "$tmp" "$path"; then
      rm -f "$tmp"
      fail "could not replace '$path' with the marked plan"
    fi
    echo "task-state: build started — $path (build_started: $stamped)"
    ;;
  sync-commits)
    # Repair the `commits:` list of a 3_memory.md after the branch was rebased, squashed or
    # force-pushed. Nothing here guesses: a sha is kept when it is still reachable from the ref, and
    # otherwise replaced only by a commit that carries byte-identical content (same patch-id).
    [ -f "$path" ] || fail "memory file '$path' missing"
    # The ref is resolved, never assumed, and always printed: mapping shas against the wrong branch
    # would be worse than not mapping them at all.
    if [ -z "$commit_ref" ]; then
      for candidate in refs/remotes/origin/HEAD main master; do
        if git rev-parse --verify --quiet "$candidate" >/dev/null 2>&1; then commit_ref="$candidate"; break; fi
      done
    fi
    [ -n "$commit_ref" ] || {
      echo "task-state: $cmd — none of origin/HEAD, main, master resolve here; nothing was compared. Pass --ref <branch>" >&2
      exit 3
    }

    shas=()
    while IFS= read -r line; do [ -n "$line" ] && shas+=("$line"); done < <(frontmatter_list "$path" commits || true)
    [ "${#shas[@]}" -gt 0 ] || fail "'$path' has no 'commits:' list in its frontmatter — nothing to sync"

    # The patch-id map for the ref, built at most once and only when a sha actually needs it: for a
    # memory whose commits are all still reachable the whole command never walks the history.
    map_file=""
    build_patch_map() {
      [ -n "$map_file" ] && return 0
      map_file="$(mktemp "${TMPDIR:-/tmp}/harness-patch-map.XXXXXX")"
      trap 'rm -f "$map_file"' EXIT
      git log --no-color -p --format='commit %H' "$commit_ref" 2>/dev/null \
        | git patch-id --stable >"$map_file" 2>/dev/null || : >"$map_file"
    }
    patch_of() { git show --format= "$1" 2>/dev/null | git patch-id --stable 2>/dev/null | cut -d' ' -f1 || true; }
    # "" none, a sha, or "ambiguous:<n>" — two commits with the same patch-id (a cherry-pick, or a
    # change and its revert) cannot be told apart by content, so neither is offered as the answer.
    sha_of_patch() {
      local pid="$1" n=0 hit="" p s
      while read -r p s; do
        [ "$p" = "$pid" ] || continue
        n=$((n + 1)); hit="$s"
      done <"$map_file"
      if [ "$n" -eq 1 ]; then printf '%s' "$hit"; else printf 'ambiguous:%s' "$n"; fi
    }

    keep=(); mapped=(); unresolved=(); final=(); pids=()
    for sha in "${shas[@]}"; do
      if git cat-file -e "${sha}^{commit}" 2>/dev/null \
        && git merge-base --is-ancestor "$sha" "$commit_ref" 2>/dev/null; then
        keep+=("$sha"); final+=("$sha"); pids+=("$(patch_of "$sha")")
        continue
      fi
      pid="$(patch_of "$sha")"
      if [ -z "$pid" ]; then
        keep+=("$sha"); final+=("$sha")
        unresolved+=("$sha (no patch-id to match on: not a commit in this repository, or no diff)")
        continue
      fi
      build_patch_map
      hit="$(sha_of_patch "$pid")"
      case "$hit" in
        ambiguous:*) keep+=("$sha"); final+=("$sha"); unresolved+=("$sha ($hit commits on $commit_ref share its patch-id)") ;;
        "")          keep+=("$sha"); final+=("$sha"); unresolved+=("$sha (patch-id $pid is on no commit of $commit_ref)") ;;
        *)           mapped+=("$sha -> $hit"); final+=("$hit"); pids+=("$pid") ;;
      esac
    done

    echo "task-state: sync-commits — $path against $commit_ref"
    for line in "${mapped[@]+"${mapped[@]}"}"; do echo "  remapped  $line"; done
    if [ "${#keep[@]}" -gt 0 ]; then echo "  unchanged ${keep[*]}"; fi
    for line in "${unresolved[@]+"${unresolved[@]}"}"; do echo "  UNMAPPED  $line"; done

    if [ "${#unresolved[@]}" -gt 0 ]; then
      echo "task-state: sync-commits — ${#unresolved[@]} of ${#shas[@]} commit(s) could not be mapped; left exactly as written. Amend the list by hand or pass --ref <branch>"
      exit 1
    fi
    # Dry run by default: a rewrite of a committed artifact is not something a caller should get
    # because it forgot --write, and the report above is the answer on its own.
    [ "$commit_write" -eq 1 ] || { echo "task-state: sync-commits — dry run, nothing written (pass --write to apply)"; exit 0; }

    # One inline `commits:`/`patch_ids:` pair, replacing whatever shape they had. Normalizing is
    # deliberate: after this command the two fields are read by tools, and one shape is easier to
    # read than two.
    flat() { local out="" first=1 v; for v in "$@"; do out="$out$( [ "$first" -eq 1 ] || printf ', ' )$v"; first=0; done; printf '[%s]' "$out"; }
    commits_line="commits: $(flat "${final[@]+"${final[@]}"}")"
    patch_ids_line="patch_ids: $(flat "${pids[@]+"${pids[@]}"}")"
    tmp="$path.task-state.$$"
    if ! awk -v cl="$commits_line" -v pl="$patch_ids_line" '
      NR==1 && $0 !~ /^---[[:space:]]*$/ { print; next }
      NR==1 { in_fm=1; print; next }
      in_fm && $0 ~ /^---[[:space:]]*$/ {
        if (!commits_done) { print cl; print pl; commits_done=1 }
        in_fm=0; print; next
      }
      in_fm && !commits_done && match($0, /^[ \t]*commits[ \t]*:[ \t]*/) {
        v=substr($0, RSTART+RLENGTH); gsub(/^[ \t]+|[ \t]+$/, "", v)
        print cl; print pl; commits_done=1
        if (v == "" || v == "[]") skip=1
        next
      }
      in_fm && match($0, /^[ \t]*patch_ids[ \t]*:[ \t]*/) {
        v=substr($0, RSTART+RLENGTH); gsub(/^[ \t]+|[ \t]+$/, "", v)
        if (v == "" || v == "[]") skip=1
        next
      }
      skip && $0 ~ /^[ \t]*-[ \t]*/ { next }
      skip && $0 ~ /^[ \t]*$/ { next }
      { skip=0; print }
      END { if (in_fm && !commits_done) { print cl; print pl } }
    ' "$path" >"$tmp" 2>/dev/null; then
      rm -f "$tmp"; fail "could not rewrite the frontmatter of '$path'"
    fi
    # Read back before replacing: a rewrite that silently dropped the list would leave a memory that
    # claims no commits, which is worse than the stale shas it replaced.
    if ! grep -Fxq "$commits_line" "$tmp" || ! grep -Fxq "$patch_ids_line" "$tmp"; then
      rm -f "$tmp"; fail "the rewritten frontmatter of '$path' did not contain the synced commits — nothing was changed"
    fi
    if ! mv "$tmp" "$path"; then
      rm -f "$tmp"; fail "could not replace '$path' with the synced memory"
    fi
    echo "task-state: sync-commits — wrote $path"
    ;;
  *)
    echo "task-state: unknown subcommand '$cmd'" >&2
    echo "usage: task-state.sh <check-intent-approved|check-intent-self-approvable|check-spec|check-plan|check-chain|check-adr|check-red-evidence|check-kb|stage|mark-build|sync-commits|merge-intent-pr> <path> [--pr <pr-ref>] [--yes] [--reject] [--path <kb>] [--ref <branch>] [--write]" >&2
    exit 2
    ;;
esac
