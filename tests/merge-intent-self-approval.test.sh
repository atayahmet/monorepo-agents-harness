#!/usr/bin/env bash
# Tests for the self-approval path of `task-state.sh check-intent-approved` and `merge-intent-pr`
# (issue #135): a PR with no approving review is accepted only when forge.sh says the project opted
# in and the PR author is the logged-in user, nobody asked for changes, and the intent's own
# `## Review` section says `Notes: self-approved`. Every other PR still needs a real approving review.
#
# Repo-local on purpose: this file is NOT listed in core/install-manifest.txt.
#
# The fixture copies task-state.sh next to a stub forge.sh. Env the stub honours:
#   FORGE_STATE          OPEN (default) | MERGED | UNREADABLE
#   FORGE_REVIEWS        rows the `reviews` subcommand prints, default empty
#   FORGE_REVIEWS_EXIT   exit code of `reviews`, default 0 (3 = the board cannot be read)
#   FORGE_SELF           ok (default) | no | unreadable - the answer of `self-approval`
#   FORGE_OPTIN          ok (default) | no - the answer of `self-approval --opt-in-only`
#   FORGE_MERGE_EXIT     exit code of a real merge, default 0
#
# Run it from anywhere:  bash tests/merge-intent-self-approval.test.sh

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
FIXTURE="$(mktemp -d "${TMPDIR:-/tmp}/harness-mis-test.XXXXXX")"
trap 'rm -rf "$FIXTURE"' EXIT

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n     %s\n' "$1" "$2"; }
is()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected '$3', got '$2'"; fi; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "expected output to mention '$3', got: $2" ;; esac; }
not_says() { case "$2" in *"$3"*) bad "$1" "output must not mention '$3', got: $2" ;; *) ok "$1" ;; esac; }

TS_SRC="$REPO/core/scripts/task-state.sh"

# new_fixture <status> <review> — review: self | self-note | plain | none | misplaced
new_fixture() {
  local status="${1:-approved}" review="${2:-self}"
  rm -rf "$FIXTURE"; mkdir -p "$FIXTURE"
  cp "$TS_SRC" "$FIXTURE/task-state.sh"
  cat > "$FIXTURE/forge.sh" <<'STUB'
#!/usr/bin/env bash
set -uo pipefail
log="${FORGE_LOG:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.forge-log}"
printf '%s\n' "$1" >> "$log"
printf '%s\n' "$*" >> "$log.args"
sub="${1:-}"; shift || true
case "$sub" in
  state)
    case "${FORGE_STATE:-OPEN}" in
      UNREADABLE) echo "forge: cannot reach this PR" >&2; exit 3 ;;
      MERGED) echo "state=MERGED" ;;
      CLOSED) echo "state=CLOSED" ;;
      *) echo "state=OPEN" ;;
    esac ;;
  reviews)
    [ "${FORGE_REVIEWS_EXIT:-0}" -eq 0 ] || { echo "forge: cannot read the board" >&2; exit "$FORGE_REVIEWS_EXIT"; }
    printf '%s' "${FORGE_REVIEWS:-}" ;;
  resolve)
    case "${1:-}" in
      *garbage*) echo "forge: not a PR ref" >&2; exit 2 ;;
      *) echo "forge=github id=42 project=acme/web" ;;
    esac ;;
  self-approval)
    case " $* " in *" --opt-in-only "*)
      [ "${FORGE_OPTIN:-ok}" = ok ] && { echo "forge: self-approval opt-in ok"; exit 0; }
      echo "forge: self-approval refused - this project forbids it" >&2; exit 1 ;;
    esac
    case "${FORGE_SELF:-ok}" in
      ok) echo "forge: self-approval ok author=alice viewer=alice" ;;
      no) echo "forge: self-approval refused - bob is not the author" >&2; exit 1 ;;
      *)  echo "forge: cannot read the PR author" >&2; exit 3 ;;
    esac ;;
  merge)
    for a in "$@"; do
      [ "$a" = "--explain" ] && { echo "merge commit into main"; exit 0; }
    done
    echo "merged"
    exit "${FORGE_MERGE_EXIT:-0}" ;;
  *) echo "forge-stub: unexpected subcommand '$sub'" >&2; exit 99 ;;
esac
STUB
  chmod +x "$FIXTURE/forge.sh"
  {
    printf -- '---\nstatus: %s\n%s\n%s\n---\n\n# Intent\n\nA test intent.\n' "$status" "${PR_LINE-pr: 42}" "${MARK-}"
    case "$review" in
      self)      printf '\n## Review\n- Decision: approved\n- Reviewer: alice\n- Date: 2026-12-09\n- Notes: self-approved\n' ;;
      self-note) printf '\n## Review\n- Decision: approved\n- Reviewer: alice\n- Date: 2026-12-09\n- Notes: self-approved; scope is fine\n' ;;
      plain)     printf '\n## Review\n- Decision: approved\n- Reviewer: alice\n- Date: 2026-12-09\n- Notes:\n' ;;
      misplaced) printf '\n## Review\n- Decision: approved\n- Notes:\n\n## Other\n- Notes: self-approved\n' ;;
      none)      : ;;
    esac
  } > "$FIXTURE/intent.md"
  : > "$FIXTURE/.forge-log"
}
ts()      { ( cd "$FIXTURE" && FORGE_LOG="$FIXTURE/.forge-log" bash ./task-state.sh "$@" 2>&1 ); }
ts_code() { ( cd "$FIXTURE" && FORGE_LOG="$FIXTURE/.forge-log" bash ./task-state.sh "$@" >/dev/null 2>&1 ); echo $?; }
forge_asked() { if grep -qx "$1" "$FIXTURE/.forge-log"; then echo yes; else echo no; fi; }
MERGE=(merge-intent-pr intent.md --pr 42)
CHECK=(check-intent-approved intent.md --pr 42)

# --- merge-intent-pr: the accepted case ---------------------------------------------------------------
new_fixture approved self
out="$(ts "${MERGE[@]}" --yes)"
is "self-approved PR merges with --yes" "$(ts_code "${MERGE[@]}" --yes)" "0"
says "the merge names the self-approval" "$out" "self-approved by alice"
is "the merge subcommand ran" "$(forge_asked merge)" "yes"

new_fixture approved self
out="$(ts "${MERGE[@]}")"
says "the dry run names the self-approval" "$out" "self-approved by alice"
says "the dry run says nothing merged" "$out" "nothing merged"
is "the dry run only asked the merge plan (one --explain call)" "$(grep -c '^merge$' "$FIXTURE/.forge-log")" "1"
not_says "the dry run did not merge" "$out" "merged PR"
is "without --yes it is a dry run, exit 0" "$(ts_code "${MERGE[@]}")" "0"

new_fixture approved self-note
is "a note after the marker still counts" "$(ts_code "${MERGE[@]}" --yes)" "0"

# --- merge-intent-pr: every refusal -------------------------------------------------------------------
new_fixture approved self; export FORGE_SELF=no
out="$(ts "${MERGE[@]}" --yes)"
is "opt-in off or another author refuses" "$(ts_code "${MERGE[@]}" --yes)" "1"
says "the refusal keeps its wording" "$out" "no approving review"
is "nothing merged on the refusal" "$(forge_asked merge)" "no"
unset FORGE_SELF

new_fixture approved self; export FORGE_SELF=unreadable
is "an unreadable author refuses" "$(ts_code "${MERGE[@]}" --yes)" "1"
unset FORGE_SELF

new_fixture pending self
is "a pending intent refuses" "$(ts_code "${MERGE[@]}" --yes)" "1"
new_fixture approved plain
is "a Review section without the marker refuses" "$(ts_code "${MERGE[@]}" --yes)" "1"
new_fixture approved none
is "no Review section refuses" "$(ts_code "${MERGE[@]}" --yes)" "1"
new_fixture approved misplaced
is "the marker outside the Review section refuses" "$(ts_code "${MERGE[@]}" --yes)" "1"

new_fixture approved self
export FORGE_REVIEWS="$(printf 'bob\tCHANGES_REQUESTED\t2026-12-09T10:00:00Z\n')"
is "a reviewer who asked for changes still blocks" "$(ts_code "${MERGE[@]}" --yes)" "1"
unset FORGE_REVIEWS

new_fixture approved self
export FORGE_REVIEWS_EXIT=3
is "an unreadable board is not read as 'no review'" "$(ts_code "${MERGE[@]}" --yes)" "1"
is "the self-approval is not even asked then" "$(forge_asked self-approval)" "no"
unset FORGE_REVIEWS_EXIT

new_fixture approved self; export FORGE_MERGE_EXIT=1
is "a forge merge refusal exits 1" "$(ts_code "${MERGE[@]}" --yes)" "1"
unset FORGE_MERGE_EXIT

# --- a real approval wins and the self path is not consulted -------------------------------------------
new_fixture approved plain
export FORGE_REVIEWS="$(printf 'carol\tAPPROVED\t2026-12-09T10:00:00Z\n')"
out="$(ts "${MERGE[@]}" --yes)"
is "a real approving review still merges" "$(ts_code "${MERGE[@]}" --yes)" "0"
says "it names the real approver" "$out" "approved by carol"
is "self-approval was not asked" "$(forge_asked self-approval)" "no"
unset FORGE_REVIEWS

# --- reject mode never reads it ------------------------------------------------------------------------
new_fixture rejected self
ts "${MERGE[@]}" --reject --yes >/dev/null
is "reject mode does not ask self-approval" "$(forge_asked self-approval)" "no"

# --- check-intent-approved (the gate dispatch uses) ---------------------------------------------------
new_fixture approved self
out="$(ts "${CHECK[@]}")"
is "the gate accepts a self-approved PR" "$(ts_code "${CHECK[@]}")" "0"
says "the gate names the source" "$out" "self-approved by alice"

new_fixture approved self; export FORGE_SELF=no
is "the gate refuses when forge says no" "$(ts_code "${CHECK[@]}")" "1"
unset FORGE_SELF
new_fixture pending self
is "the gate refuses a pending intent" "$(ts_code "${CHECK[@]}")" "1"
new_fixture approved plain
out="$(ts "${CHECK[@]}")"
is "the gate refuses a Review without the marker" "$(ts_code "${CHECK[@]}")" "1"
says "the gate keeps its wording" "$out" "no approving review"
new_fixture approved self
export FORGE_REVIEWS="$(printf 'bob\tCHANGES_REQUESTED\t2026-12-09T10:00:00Z\n')"
is "the gate refuses when changes were requested" "$(ts_code "${CHECK[@]}")" "1"
unset FORGE_REVIEWS
new_fixture approved self; export FORGE_REVIEWS_EXIT=3
out="$(ts "${CHECK[@]}")"
is "the gate keeps UNKNOWN for an unreadable board" "$(ts_code "${CHECK[@]}")" "1"
says "it says UNKNOWN" "$out" "UNKNOWN"
unset FORGE_REVIEWS_EXIT

# Without --pr the file stays the source only when there is no PR; self-approval never applies.
new_fixture approved self
ts check-intent-approved intent.md >/dev/null
is "no --pr: self-approval is not asked" "$(forge_asked self-approval)" "no"

# --- the gates pass the intent to forge.sh (issue #141) -----------------------------------------------
new_fixture approved self
ts "${CHECK[@]}" >/dev/null
says "check-intent-approved passes --intent" "$(cat "$FIXTURE/.forge-log.args")" "self-approval 42 --intent intent.md"
new_fixture approved self
ts "${MERGE[@]}" --yes >/dev/null
says "merge-intent-pr passes --intent" "$(cat "$FIXTURE/.forge-log.args")" "self-approval 42 --intent intent.md"

# --- check-intent-self-approvable: every lock, before anything is written (issue #141) -----------------
PRE=(check-intent-self-approvable intent.md)
export MARK='self_approval: true'
# pre <label> <status> <review> <expected exit>   (env for the stub is taken from the caller)
pre() {
  new_fixture "$2" "$3"
  local before; before="$(cat "$FIXTURE/intent.md")"
  out="$(ts "${PRE[@]}")"; code=$?
  is "$1" "$code" "$4"
  is "$1: the intent is not written" "$(cat "$FIXTURE/intent.md")" "$before"
  is "$1: nothing merged" "$(forge_asked merge)" "no"
}
pre "pending marked intent is allowed" pending none 0
says "it says allowed" "$out" "allowed"
says "it names the author" "$out" "author alice"
says "it passes --intent" "$(cat "$FIXTURE/.forge-log.args")" "self-approval 42 --intent intent.md"

FORGE_SELF=no
export FORGE_SELF
pre "forge says no: refused" pending none 1
says "the forge reason is shown" "$out" "not the author"
export FORGE_SELF=unreadable
pre "unreadable author: cannot tell" pending none 3
unset FORGE_SELF

export FORGE_REVIEWS_EXIT=3
pre "unreadable board: cannot tell" pending none 3
is "forge self-approval not asked then" "$(forge_asked self-approval)" "no"
unset FORGE_REVIEWS_EXIT

export FORGE_REVIEWS="$(printf 'bob\tCHANGES_REQUESTED\t2026-12-09T10:00:00Z\n')"
pre "a change request refuses" pending none 1
says "it names who asked for changes" "$out" "requested changes"
unset FORGE_REVIEWS

pre "a rejected intent is refused" rejected none 1
pre "a Review section without the marker is refused" approved plain 1
pre "an existing self-approved record is allowed" approved self 0

export FORGE_STATE=MERGED
pre "a merged PR is allowed" pending none 0
says "it says the PR is merged" "$out" "merged"
export FORGE_STATE=CLOSED
pre "a closed PR is refused" pending none 1
says "it says closed" "$out" "closed"
export FORGE_STATE=UNREADABLE
pre "an unreadable PR: cannot tell" pending none 3
unset FORGE_STATE

export PR_LINE=""
pre "no pr: field is allowed" pending none 0
says "it says there is no PR" "$out" "no PR"
is "no PR: the board is not read" "$(forge_asked reviews)" "no"
says "no PR: only the opt-in is asked" "$(cat "$FIXTURE/.forge-log.args")" "--opt-in-only --intent intent.md"
export FORGE_OPTIN=no
pre "no PR and the project forbids it" pending none 1
says "it says why" "$out" "forbids"
unset FORGE_OPTIN
export PR_LINE="pr: <optional PR URL or #number>"
pre "the template placeholder is no PR" pending none 0
export PR_LINE="pr: garbage"
pre "an unreadable pr: value is refused, never 'no PR'" pending none 1
unset PR_LINE

new_fixture pending none
out="$(ts "${PRE[@]}" --pr 42)"; code=$?
is "--pr is accepted" "$code" "0"
is "--yes is refused on the pre-check" "$(ts_code "${PRE[@]}" --yes)" "2"

export MARK=''
pre "an intent without the mark is refused" pending none 1
says "it points at --approve" "$out" "--approve"
unset MARK

# --- only real placeholders are "no PR"; a record without a Review is refused (findings 4, nit 2) -------
export MARK='self_approval: true'
for url in https://github.com/acme/optional-kit/pull/7 https://github.com/noneofus/web/pull/7; do
  export PR_LINE="pr: $url"
  new_fixture pending none
  out="$(ts "${PRE[@]}")"
  says "$url is a PR: the board is read" "$(forge_asked reviews)" "yes"
  not_says "$url is not 'no PR'" "$out" "no PR"
done
export PR_LINE="pr: {{PR_URL}}"
pre "{{PR_URL}} is no PR" pending none 0
says "it says there is no PR ({{PR_URL}})" "$out" "no PR"
unset PR_LINE
pre "approved with no Review section is refused" approved none 1
says "it says why (no Review)" "$out" "no ## Review section"
unset MARK

# --- the real forge.sh behind the real gates (only gh is a stub) ---------------------------------------
RI=.agents/intents/intent_x.md
RCHECK=(check-intent-approved "$RI" --pr 42)
real_fixture() {  # real_fixture <tracker body> <mark line>
  rm -rf "$FIXTURE"; mkdir -p "$FIXTURE/bin" "$FIXTURE/.agents"
  cp "$TS_SRC" "$REPO/core/scripts/forge.sh" "$FIXTURE/"
  git -C "$FIXTURE" init -q
  git -C "$FIXTURE" remote add origin https://github.com/acme/web.git
  [ -z "$1" ] || printf '%s\n' "$1" > "$FIXTURE/.agents/tracker.md"
  mkdir -p "$FIXTURE/.agents/intents"
  printf -- '---\nstatus: approved\npr: 42\n%s\n---\n\n## Review\n- Decision: approved\n- Notes: self-approved\n' "$2" > "$FIXTURE/$RI"
  : > "$FIXTURE/calls.log"
  cat > "$FIXTURE/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${CALL_LOG:-/dev/null}"
case "${1:-}" in
  auth) exit 0 ;;
  pr) case " $* " in
        *" --json author "*) printf 'alice\n' ;;
        *" --json state,"*) printf 'state=OPEN title=T mergeable=MERGEABLE status=CLEAN\n' ;;
        *" merge "*) echo merged ;;
      esac ;;
  api) case "$*" in
         *"/files"*) printf '[{"filename":"%s"}]\n' "${FILE:-.agents/intents/intent_x.md}" ;;
         *reviews*) : ;;
         *) printf 'alice\n' ;;
       esac ;;
esac
exit 0
STUB
  chmod +x "$FIXTURE/bin/gh"
}
real() { ( cd "$FIXTURE" && env -u GITHUB_TOKEN -u HARNESS_FORGE PATH="$FIXTURE/bin:/usr/bin:/bin" CALL_LOG="$FIXTURE/calls.log" bash ./task-state.sh "$@" 2>&1 ); }
real_fixture "" "self_approval: true"
out="$(real "${RCHECK[@]}")"; is "real scripts: a marked intent passes the gate" "$?" "0"
says "real scripts: the source is self-approval" "$out" "self-approved by alice"
real_fixture "" "author: alice"
real "${RCHECK[@]}" >/dev/null; is "real scripts: an unmarked intent is refused" "$?" "1"
real_fixture $'---\nself_approval: false\n---' "self_approval: true"
real "${RCHECK[@]}" >/dev/null; is "real scripts: project false refuses the mark" "$?" "1"

real_fixture "" "self_approval: true"
out="$(FILE=src/pay.js real merge-intent-pr "$RI" --yes)"; is "real scripts: a code PR is not merged" "$?" "1"
is "real scripts: gh was never asked to merge it" "$(grep -c '^pr merge' "$FIXTURE/calls.log")" "0"
real_fixture "" "self_approval: true"
real merge-intent-pr "$RI" --yes >/dev/null; is "real scripts: an intent-only PR merges" "$?" "0"

# GitLab through glab: the state read must work from JSON, and from the text form (nit 4).
gitlab_stub() {  # gitlab_stub <json|text>
  real_fixture "" "self_approval: true"
  git -C "$FIXTURE" remote set-url origin https://gitlab.com/acme/web.git
  cat > "$FIXTURE/bin/glab" <<STUB
#!/usr/bin/env bash
case "\$1" in
  auth) exit 0 ;;
  mr) case " \$* " in
        *" -F json "*) [ $1 = json ] || exit 1; printf '{"state":"opened","author":{"username":"alice"}}\n' ;;
        *) if [ $1 = json ]; then printf 'title:\tT\nstate:\topen\n'; else printf 'title: T\nStatus: Open\n'; fi ;;
      esac ;;
  api) case "\$*" in
         *diffs*) printf '[{"new_path":".agents/intents/intent_x.md","old_path":".agents/intents/intent_x.md"}]\n' ;;
         *approvals*|*reviewers*|*approval_state*) printf '{}\n' ;;
         *) printf '{"username":"alice"}\n' ;;
       esac ;;
esac
exit 0
STUB
  chmod +x "$FIXTURE/bin/glab"
}
gitlab_stub json
out="$(real "${RCHECK[@]/check-intent-approved/check-intent-self-approvable}")"
says "GitLab: a marked intent passes the pre-check" "$out" "allowed (PR 42 open"
says "GitLab: the state is read from JSON" "$(cd "$FIXTURE" && PATH="$FIXTURE/bin:/usr/bin:/bin" bash ./forge.sh state 42 2>&1)" "state=OPEN "
gitlab_stub text
says "GitLab: the older text form still reads" "$(cd "$FIXTURE" && PATH="$FIXTURE/bin:/usr/bin:/bin" bash ./forge.sh state 42 2>&1)" "state=OPEN "

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
