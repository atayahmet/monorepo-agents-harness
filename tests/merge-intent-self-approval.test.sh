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
sub="${1:-}"; shift || true
case "$sub" in
  state)
    case "${FORGE_STATE:-OPEN}" in
      UNREADABLE) echo "forge: cannot reach this PR" >&2; exit 3 ;;
      MERGED) echo "state=MERGED" ;;
      *) echo "state=OPEN" ;;
    esac ;;
  reviews)
    [ "${FORGE_REVIEWS_EXIT:-0}" -eq 0 ] || { echo "forge: cannot read the board" >&2; exit "$FORGE_REVIEWS_EXIT"; }
    printf '%s' "${FORGE_REVIEWS:-}" ;;
  self-approval)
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
    printf -- '---\nstatus: %s\npr: 42\n---\n\n# Intent\n\nA test intent.\n' "$status"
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

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
