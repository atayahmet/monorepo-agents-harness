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
#   FILES                the PR's changed files, one "<new path>[<TAB><old path>]" per line
#                        (default: the intent file only)
#   FILES_EXIT           non-zero: reading the changed files fails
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
I=apps/web/.agents/intents/intent_x.md
new_fixture() {
  local origin="$1" tracker="${2:-}"
  rm -rf "$FIXTURE"; mkdir -p "$FIXTURE/bin" "$FIXTURE/emptybin" "$FIXTURE/.agents"
  cp "$FORGE_SRC" "$FIXTURE/forge.sh"
  git -C "$FIXTURE" init -q
  git -C "$FIXTURE" remote add origin "$origin"
  [ -z "$tracker" ] || printf '%s\n' "$tracker" > "$FIXTURE/.agents/tracker.md"
  mkdir -p "$FIXTURE/${I%/*}"; printf -- '---\nstatus: pending\nauthor: a\n---\n' > "$FIXTURE/$I"
  cat > "$FIXTURE/bin/files-json" <<'STUB'
#!/usr/bin/env bash
# files-json <github|gitlab> - the FILES list as that forge's API would answer it.
printf '%s' "${FILES-apps/web/.agents/intents/intent_x.md}" | jq -R -s -c --arg p "$1" '
  split("\n") | map(select(length > 0) | split("\t")
  | if $p == "github" then {filename: .[0], previous_filename: (.[1] // null)}
    else {new_path: .[0], old_path: (.[1] // .[0])} end)'
STUB
  cat > "$FIXTURE/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${CALL_LOG:?}"
case "${1:-}" in
  auth) exit 0 ;;
  pr) case " $* " in
        *" --json author "*) [ "${AUTHOR_EXIT:-0}" -eq 0 ] || exit 1; printf '%s\n' "${AUTHOR:-alice}" ;;
        *" --json state,"*) printf 'state=OPEN title=T mergeable=MERGEABLE status=CLEAN\n' ;;
      esac ;;
  api) case "$*" in
         *"/files"*)
           [ "${FILES_EXIT:-0}" -eq 0 ] || exit 1
           q="."; while [ $# -gt 0 ]; do [ "$1" = "-q" ] && q="$2"; shift; done
           "$(dirname "$0")/files-json" github | jq -r "$q" ;;
         *) [ "${VIEWER_EXIT:-0}" -eq 0 ] || exit 1; printf '%s\n' "${VIEWER:-alice}" ;;
       esac ;;
esac
exit 0
STUB
  cat > "$FIXTURE/bin/glab" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${CALL_LOG:?}"
case "${1:-}" in
  auth) exit 0 ;;
  mr) [ "${AUTHOR_EXIT:-0}" -eq 0 ] || exit 1; printf '{"author":{"username":"%s"}}\n' "${AUTHOR:-alice}" ;;
  api) case "$*" in
         *"/diffs"*) [ "${FILES_EXIT:-0}" -eq 0 ] || exit 1; "$(dirname "$0")/files-json" gitlab ;;
         *) [ "${VIEWER_EXIT:-0}" -eq 0 ] || exit 1; printf '{"username":"%s"}\n' "${VIEWER:-alice}" ;;
       esac ;;
esac
exit 0
STUB
  cat > "$FIXTURE/bin/curl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${CALL_LOG:?}"
case "$*" in
  *"/pulls/42/files"*) [ "${FILES_EXIT:-0}" -eq 0 ] || exit 1; "$(dirname "$0")/files-json" github ;;
  *"/merge_requests/42/diffs"*) [ "${FILES_EXIT:-0}" -eq 0 ] || exit 1; "$(dirname "$0")/files-json" gitlab ;;
  *"/merge_requests/42"*) [ "${AUTHOR_EXIT:-0}" -eq 0 ] || exit 1; printf '{"author":{"username":"%s"}}\n' "${AUTHOR:-alice}" ;;
  *"/pulls/42"*) [ "${AUTHOR_EXIT:-0}" -eq 0 ] || exit 1; printf '{"user":{"login":"%s"}}\n' "${AUTHOR:-alice}" ;;
  *"/user"*)     [ "${VIEWER_EXIT:-0}" -eq 0 ] || exit 1; printf '{"login":"%s","username":"%s"}\n' "${VIEWER:-alice}" "${VIEWER:-alice}" ;;
esac
exit 0
STUB
  chmod +x "$FIXTURE/bin/"*
  : > "$FIXTURE/calls.log"
}

# run <path-dir> [env...] — run `forge.sh self-approval 42 --intent $I` with the given bin dir first on PATH.
run() {
  local bindir="$1"; shift
  (
    cd "$FIXTURE" || exit 99
    env -u GITHUB_TOKEN -u GITLAB_TOKEN -u BITBUCKET_TOKEN -u GITEA_TOKEN -u HARNESS_FORGE "$@" \
      PATH="$bindir:/usr/bin:/bin" CALL_LOG="$FIXTURE/calls.log" \
      bash ./forge.sh self-approval 42 --intent "$I" 2>&1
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
intent() { printf -- '---\nstatus: pending\n%s\n---\n\n# Intent\n%s\n' "$1" "${2:-}" > "$FIXTURE/$I"; }
MARK='self_approval: true'
SA=(-- self-approval 42 --intent "$I")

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

new_fixture "$GH"; rm -f "$FIXTURE/$I"
run_args "${SA[@]}" >/dev/null; is "--intent with a missing file exits 2" "$?" "2"
new_fixture "$GH"; intent "$MARK"
run_args -- reviews 42 --intent "$I" >/dev/null; is "--intent on another subcommand exits 2" "$?" "2"

# An intent with no PR: only the opt-in is asked.
new_fixture "$GH"; intent "$MARK"
out="$(run_args -- self-approval --opt-in-only --intent "$I")"; code=$?
is "--opt-in-only: marked intent exits 0" "$code" "0"
says "--opt-in-only says so" "$out" "opt-in ok"
is "--opt-in-only asks the forge nothing" "$(grep -c . "$FIXTURE/calls.log")" "0"
new_fixture "$GH" $'---\nself_approval: false\n---'; intent "$MARK"
run_args -- self-approval --opt-in-only --intent "$I" >/dev/null; is "--opt-in-only: project false exits 1" "$?" "1"
new_fixture "$GH" "$OPT_IN"
run_args -- self-approval --opt-in-only >/dev/null; is "--opt-in-only without --intent exits 2" "$?" "2"

# --- the PR must carry intents only, this one included (review finding 1) -----------------------------
TAB=$'\t'
# files <label> <FILES> <expected exit>
files() {
  new_fixture "$GH" "$OPT_IN"
  out="$(run "$FIXTURE/bin" FILES="$2")"; code=$?
  is "$1" "$code" "$3"
}
files "a code file next to the intent: refused" "$I"$'\n'"src/pay.js" 1
says "it names the other file" "$out" "src/pay.js"
files "a code PR: refused" "src/pay.js" 1
files "only another intent: refused" ".agents/intents/intent_other.md" 1
says "it says this intent is not in the PR" "$out" "does not change"
files "this intent and another one: allowed" "$I"$'\n'".agents/intents/intent_other.md" 0
files "a code file renamed to an intent: refused" "$I"$'\n'".agents/intents/intent_y.md${TAB}src/pay.js" 1
files "no changed file: refused" "" 1
files "a non-intent file under intents/: refused" "$I"$'\n'"apps/web/.agents/intents/AGENTS.md" 1
files "a look-alike folder: refused" "$I"$'\n'"x.agents/intents/intent_a.md" 1
many() { printf '%s\n' "$I"; for n in $(seq 2 "$1"); do printf '.agents/intents/intent_%s.md\n' "$n"; done; }
files "99 files, this intent among them: allowed" "$(many 99)" 0
files "100 or more files: refused" "$(many 100)" 1
new_fixture "$GH" "$OPT_IN"
run "$FIXTURE/bin" FILES_EXIT=1 >/dev/null; is "unreadable file list exits 3" "$?" "3"
new_fixture "$GH" "$OPT_IN"
run_args -- self-approval 42 >/dev/null; is "a ref without --intent exits 2" "$?" "2"
new_fixture "https://gitlab.com/acme/web.git" "$OPT_IN"
run "$FIXTURE/bin" FILES="$I"$'\n'"src/pay.js" >/dev/null; is "GitLab through glab: a code file is refused" "$?" "1"
for origin in "$GH" "https://gitlab.com/acme/web.git"; do
  tok=GITHUB_TOKEN; cli=gh; case "$origin" in *gitlab*) tok=GITLAB_TOKEN; cli=glab ;; esac
  new_fixture "$origin" "$OPT_IN"; rm -f "$FIXTURE/bin/$cli"
  run "$FIXTURE/bin" "$tok=t" >/dev/null; is "$tok REST: an intent-only PR is allowed" "$?" "0"
  run "$FIXTURE/bin" "$tok=t" FILES="src/pay.js" >/dev/null; is "$tok REST: a code PR is refused" "$?" "1"
done

# --- a forbid counts wherever the project wrote it (review finding 2) ----------------------------------
NO=$'---\nself_approval: false\n---'
g() { git -C "$FIXTURE" -c user.email=a@b -c user.name=a "$@"; }
# repo_with_default <tracker body on the default branch> - then switch to a branch cut before it.
repo_with_default() {
  new_fixture "$GH"; intent "$MARK"
  g checkout -q -b main; g add -f "$I"; g commit -qm base
  g branch topic
  printf '%s\n' "$1" > "$FIXTURE/.agents/tracker.md"; g add -f .agents/tracker.md; g commit -qm tracker
  g checkout -q topic
}
repo_with_default "$NO"
out="$(run_args "${SA[@]}")"; is "forbidden on the default branch only: refused" "$?" "1"
says "it says where the forbid is" "$out" "main"
run_args -- self-approval --opt-in-only --intent "$I" >/dev/null; is "--opt-in-only sees it too" "$?" "1"
repo_with_default "$NO"
g update-ref refs/remotes/origin/main refs/heads/main; g branch -q -f main topic
run_args "${SA[@]}" >/dev/null; is "forbidden on origin's default branch only: refused" "$?" "1"
repo_with_default "$OPT_IN"
intent "author: a"
run_args "${SA[@]}" >/dev/null; is "true on another branch does not opt this checkout in" "$?" "1"

new_fixture "$GH"; intent "$MARK"
g checkout -q -b main; g add -f "$I"; g commit -qm base
printf '%s\n' "$NO" > "$FIXTURE/.agents/tracker.md"
g worktree add -q "$FIXTURE/wt" -b wt-branch >/dev/null 2>&1
( cd "$FIXTURE/wt" && PATH="$FIXTURE/bin:/usr/bin:/bin" bash ../forge.sh self-approval --opt-in-only --intent "$I" >/dev/null 2>&1 )
is "a worktree sees the main checkout's uncommitted forbid" "$?" "1"

# --- a badly written forbid still forbids (review finding 3) -------------------------------------------
# forbid_form <label> <tracker.md bytes> <expected exit>
forbid_form() {
  new_fixture "$GH"; intent "$MARK"; printf '%b' "$2" > "$FIXTURE/.agents/tracker.md"
  run_args "${SA[@]}" >/dev/null; is "$1" "$?" "$3"
}
forbid_form "a blank first line"          '\n---\nself_approval: false\n---\n'        1
forbid_form "no --- lines"                'self_approval: false\n'                    1
forbid_form "a byte order mark"           '\xef\xbb\xbfself_approval: false\n' 1
forbid_form "other letter case"           '---\nSelf_Approval: false\n---\n'          1
forbid_form "false below a true line"     '---\nself_approval: true\n---\nself_approval: false\n' 1
forbid_form "a sentence that names it"    '---\nforge: github\n---\nTo block it, set self_approval: false.\n' 0
forbid_form "a commented line"            '---\n# self_approval: false\n---\n'        0

# --- only real placeholders are "no PR" (review finding 4) ---------------------------------------------
new_fixture "$GH"
for url in https://github.com/acme/optional-kit/pull/7 https://github.com/noneofus/web/pull/7; do
  says "resolve reads $url" "$(run_args -- resolve "$url")" "id=7"
done
for ph in '<optional PR URL or #number>' '{{PR_URL}}' '{{pr_url}}' 'none'; do
  says "resolve: '$ph' is no PR" "$(run_args -- resolve "$ph")" "id=<none>"
done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
