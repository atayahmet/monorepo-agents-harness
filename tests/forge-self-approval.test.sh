#!/usr/bin/env bash
# Tests for `forge.sh self-approval` — the read-only answer to "may this PR be self-approved?"
# (issue #135): the project opted in by hand AND the PR author is the logged-in forge user.
#
# Repo-local on purpose: this file is NOT listed in core/install-manifest.txt, so it never reaches a
# consumer bundle.
#
# The fixture is a throwaway git repo with a fake gh / glab / curl on PATH. State the stubs honour:
#   AUTHOR / VIEWER      the PR author's login and the logged-in user's login (default alice / alice)
#   AUTHOR_EXIT          non-zero: reading the PR author fails
#   VIEWER_EXIT          non-zero: reading the logged-in user fails
#
# Run it from anywhere:  bash tests/forge-self-approval.test.sh

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
FIXTURE="$(mktemp -d "${TMPDIR:-/tmp}/harness-selfappr-test.XXXXXX")"
trap 'rm -rf "$FIXTURE"' EXIT

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n     %s\n' "$1" "$2"; }
is()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected '$3', got '$2'"; fi; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "expected output to mention '$3', got: $2" ;; esac; }

FORGE_SRC="$REPO/core/scripts/forge.sh"

# new_fixture <origin-url> [<tracker.md body>] — repo, copy of the script, stubs, optional tracker.md.
new_fixture() {
  local origin="$1" tracker="${2:-}"
  rm -rf "$FIXTURE"; mkdir -p "$FIXTURE/bin" "$FIXTURE/emptybin" "$FIXTURE/.agents"
  cp "$FORGE_SRC" "$FIXTURE/forge.sh"
  git -C "$FIXTURE" init -q
  git -C "$FIXTURE" remote add origin "$origin"
  [ -z "$tracker" ] || printf '%s\n' "$tracker" > "$FIXTURE/.agents/tracker.md"
  cat > "$FIXTURE/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${CALL_LOG:?}"
case "${1:-}" in
  auth) exit 0 ;;
  pr) case " $* " in
        *" --json author "*) [ "${AUTHOR_EXIT:-0}" -eq 0 ] || exit 1; printf '%s\n' "${AUTHOR:-alice}" ;;
        *" --json state,"*) printf 'state=OPEN title=T mergeable=MERGEABLE status=CLEAN\n' ;;
      esac ;;
  api) [ "${VIEWER_EXIT:-0}" -eq 0 ] || exit 1; printf '%s\n' "${VIEWER:-alice}" ;;
esac
exit 0
STUB
  cat > "$FIXTURE/bin/glab" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${CALL_LOG:?}"
case "${1:-}" in
  auth) exit 0 ;;
  mr) [ "${AUTHOR_EXIT:-0}" -eq 0 ] || exit 1; printf '{"author":{"username":"%s"}}\n' "${AUTHOR:-alice}" ;;
  api) [ "${VIEWER_EXIT:-0}" -eq 0 ] || exit 1; printf '{"username":"%s"}\n' "${VIEWER:-alice}" ;;
esac
exit 0
STUB
  cat > "$FIXTURE/bin/curl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${CALL_LOG:?}"
case "$*" in
  *"/pulls/42"*) [ "${AUTHOR_EXIT:-0}" -eq 0 ] || exit 1; printf '{"user":{"login":"%s"}}\n' "${AUTHOR:-alice}" ;;
  *"/user"*)     [ "${VIEWER_EXIT:-0}" -eq 0 ] || exit 1; printf '{"login":"%s"}\n' "${VIEWER:-alice}" ;;
esac
exit 0
STUB
  chmod +x "$FIXTURE/bin/"*
  : > "$FIXTURE/calls.log"
}

# run <path-dir> [env...] — run `forge.sh self-approval 42` with the given bin dir first on PATH.
run() {
  local bindir="$1"; shift
  (
    cd "$FIXTURE" || exit 99
    env -u GITHUB_TOKEN -u GITLAB_TOKEN -u BITBUCKET_TOKEN -u GITEA_TOKEN -u HARNESS_FORGE "$@" \
      PATH="$bindir:/usr/bin:/bin" CALL_LOG="$FIXTURE/calls.log" \
      bash ./forge.sh self-approval 42 2>&1
  )
}
GH='https://github.com/acme/web.git'
OPT_IN=$'---\nself_approval: true\n---'

# --- the case the issue is about: author and reviewer are the same account -------------------------
new_fixture "$GH" "$OPT_IN"
out="$(run "$FIXTURE/bin")"; code=$?
is "opt-in and author == viewer exits 0" "$code" "0"
says "it names both logins" "$out" "self-approval ok author=alice viewer=alice"

new_fixture "$GH" "$OPT_IN"
out="$(run "$FIXTURE/bin" AUTHOR=Alice VIEWER=alice)"; code=$?
is "logins compare case-insensitively" "$code" "0"

# --- every refusal ------------------------------------------------------------------------------------
new_fixture "$GH" "$OPT_IN"
out="$(run "$FIXTURE/bin" AUTHOR=alice VIEWER=bob)"; code=$?
is "another author exits 1" "$code" "1"
says "it says the viewer is not the author" "$out" "not the author"

new_fixture "$GH"
out="$(run "$FIXTURE/bin")"; code=$?
is "no tracker.md exits 1" "$code" "1"
says "it names the opt-in" "$out" "self_approval: true"

new_fixture "$GH" $'---\nself_approval: false\n---'
out="$(run "$FIXTURE/bin")"; code=$?
is "self_approval: false exits 1" "$code" "1"

new_fixture "$GH" $'---\nself_approval: yes\n---'
out="$(run "$FIXTURE/bin")"; code=$?
is "only the word true opts in" "$code" "1"

new_fixture "$GH" $'---\nforge: github\n---'
out="$(run "$FIXTURE/bin")"; code=$?
is "a tracker.md without the key exits 1" "$code" "1"

# The opt-in is read before the forge is asked anything: an opted-out project makes no forge call.
new_fixture "$GH"
run "$FIXTURE/bin" >/dev/null
is "opt-in off: the forge was not asked" "$(grep -c 'pr view\|api user' "$FIXTURE/calls.log")" "0"

# --- an unreadable identity is neither a yes nor a no --------------------------------------------------
new_fixture "$GH" "$OPT_IN"
out="$(run "$FIXTURE/bin" AUTHOR_EXIT=1)"; code=$?
is "unreadable author exits 3" "$code" "3"
new_fixture "$GH" "$OPT_IN"
out="$(run "$FIXTURE/bin" VIEWER_EXIT=1)"; code=$?
is "unreadable viewer exits 3" "$code" "3"
new_fixture "$GH" "$OPT_IN"
out="$(run "$FIXTURE/emptybin")"; code=$?
is "no mechanism exits 3" "$code" "3"

# --- it only reads ------------------------------------------------------------------------------------
new_fixture "$GH" "$OPT_IN"
before="$(cat "$FIXTURE/.agents/tracker.md")"
run "$FIXTURE/bin" >/dev/null
is "no review, merge or comment was sent" "$(grep -c 'review\|merge\|comment\| -X ' "$FIXTURE/calls.log")" "0"
is "tracker.md is untouched" "$(cat "$FIXTURE/.agents/tracker.md")" "$before"

# --- other rungs and forges ---------------------------------------------------------------------------
new_fixture "https://gitlab.com/acme/web.git" "$OPT_IN"
out="$(run "$FIXTURE/bin")"; code=$?
is "GitLab through glab: same account exits 0" "$code" "0"
new_fixture "https://gitlab.com/acme/web.git" "$OPT_IN"
out="$(run "$FIXTURE/bin" VIEWER=bob)"; code=$?
is "GitLab through glab: other account exits 1" "$code" "1"

new_fixture "$GH" "$OPT_IN"
rm -f "$FIXTURE/bin/gh"
out="$(run "$FIXTURE/bin" GITHUB_TOKEN=t)"; code=$?
is "GitHub through REST: same account exits 0" "$code" "0"
new_fixture "$GH" "$OPT_IN"
rm -f "$FIXTURE/bin/gh"
out="$(run "$FIXTURE/bin" GITHUB_TOKEN=t VIEWER=bob)"; code=$?
is "GitHub through REST: other account exits 1" "$code" "1"

new_fixture "https://bitbucket.org/acme/web.git" "$OPT_IN"
out="$(run "$FIXTURE/bin" BITBUCKET_TOKEN=t)"; code=$?
is "a forge the script cannot read exits 3" "$code" "3"
says "it says the real review rule stays" "$out" "approving review"

# --- per-intent opt-in (issue #141) -------------------------------------------------------------------
# run_args [env=val...] -- <forge args...>
run_args() {
  local envs=()
  while [ $# -gt 0 ] && [ "$1" != "--" ]; do envs+=("$1"); shift; done
  shift
  (
    cd "$FIXTURE" || exit 99
    env -u GITHUB_TOKEN -u GITLAB_TOKEN -u BITBUCKET_TOKEN -u GITEA_TOKEN -u HARNESS_FORGE ${envs[@]+"${envs[@]}"} \
      PATH="$FIXTURE/bin:/usr/bin:/bin" CALL_LOG="$FIXTURE/calls.log" \
      bash ./forge.sh "$@" 2>&1
  )
}
# intent <frontmatter line> [<body line>]
intent() { printf -- '---\nstatus: pending\n%s\n---\n\n# Intent\n%s\n' "$1" "${2:-}" > "$FIXTURE/intent.md"; }
MARK='self_approval: true'
SA=(-- self-approval 42 --intent intent.md)

# table <label> <tracker body> <intent line> <expected exit>
table() {
  new_fixture "$GH" "$2"; intent "$3"
  run_args "${SA[@]}" >/dev/null; is "$1" "$?" "$4"
}
table "key absent, intent marked: allowed"            ""                                  "$MARK"                        0
table "tracker.md without the key, intent marked"     $'---\nforge: github\n---'          "$MARK"                        0
table "key absent, intent not marked: refused"        ""                                  "author: a"                    1
table "key absent, intent says yes: refused"          ""                                  "self_approval: yes"           1
table "key absent, intent says false: refused"        ""                                  "self_approval: false"         1
table "key absent, quoted and commented mark"         ""                                  'self_approval: "true"  # ok'  0
table "project true, intent not marked: allowed"      "$OPT_IN"                           "author: a"                    0
table "project false forbids a marked intent"         $'---\nself_approval: false\n---'   "$MARK"                        1
table "project yes forbids a marked intent"           $'---\nself_approval: yes\n---'     "$MARK"                        1
table "project empty value forbids a marked intent"   $'---\nself_approval:\n---'         "$MARK"                        1

new_fixture "$GH" $'---\nself_approval: false\n---'; intent "$MARK"
out="$(run_args "${SA[@]}")"
says "the refusal says the project forbids it" "$out" "forbids"

new_fixture "$GH"; intent "author: a" "$MARK"
run_args "${SA[@]}" >/dev/null; is "a mark outside the frontmatter does not count" "$?" "1"

new_fixture "$GH"; intent "$MARK"
out="$(run_args AUTHOR=alice VIEWER=bob "${SA[@]}")"; code=$?
is "marked intent, another author: refused" "$code" "1"
says "it says the viewer is not the author (marked)" "$out" "not the author"
new_fixture "$GH"; intent "$MARK"
run_args AUTHOR_EXIT=1 "${SA[@]}" >/dev/null; is "marked intent, unreadable author exits 3" "$?" "3"

new_fixture "$GH"
run_args "${SA[@]}" >/dev/null; is "--intent with a missing file exits 2" "$?" "2"
new_fixture "$GH"; intent "$MARK"
run_args -- reviews 42 --intent intent.md >/dev/null; is "--intent on another subcommand exits 2" "$?" "2"

# An intent with no PR: only the opt-in is asked.
new_fixture "$GH"; intent "$MARK"
out="$(run_args -- self-approval --opt-in-only --intent intent.md)"; code=$?
is "--opt-in-only: marked intent exits 0" "$code" "0"
says "--opt-in-only says so" "$out" "opt-in ok"
is "--opt-in-only asks the forge nothing" "$(grep -c . "$FIXTURE/calls.log")" "0"
new_fixture "$GH" $'---\nself_approval: false\n---'; intent "$MARK"
run_args -- self-approval --opt-in-only --intent intent.md >/dev/null; is "--opt-in-only: project false exits 1" "$?" "1"
new_fixture "$GH" "$OPT_IN"
run_args -- self-approval --opt-in-only >/dev/null; is "--opt-in-only without --intent exits 2" "$?" "2"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
