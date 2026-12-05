#!/usr/bin/env bash
# Tests for the "one-click" fallback of `forge.sh create` (issue #114): when no CLI, token, MCP server
# or project skill can write, `create` exits 3 and prints a link to the forge's new-PR page, plus the
# title and description as plain text.
#
#   - the link is percent-encoded (`&`, `#`, `%`, space, newline, non-ASCII);
#   - only a forge whose prefill was TESTED gets title/body in the link (GitHub); Bitbucket, GitLab and
#     Gitea get a plain link and the output says so;
#   - a body that makes the link too long is left out of it;
#   - --open / --copy are optional, create-only and never run under --explain.
#
# Repo-local on purpose: this file is NOT listed in core/install-manifest.txt, so it never reaches a
# consumer bundle.
#
# Run it from anywhere:  bash tests/forge-pr-link.test.sh

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
FIXTURE="$(mktemp -d "${TMPDIR:-/tmp}/harness-pr-link-test.XXXXXX")"
trap 'rm -rf "$FIXTURE"' EXIT

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n     %s\n' "$1" "$2"; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "expected output to mention '$3', got: $2" ;; esac; }
not_says() { case "$2" in *"$3"*) bad "$1" "output must not mention '$3', got: $2" ;; *) ok "$1" ;; esac; }
is() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected '$3', got '$2'"; fi; }

FORGE_SRC="$REPO/core/scripts/forge.sh"

# new_fixture <origin-url> - a git repo with that origin and a copy of forge.sh. $FIXTURE/stubs holds
# fake open / xdg-open / pbcopy / wl-copy / xclip that record what they were given; $FIXTURE/tools holds
# only the programs forge.sh itself needs, so "no open and no clipboard tool" is reproducible on a
# machine that has them.
new_fixture() {
  rm -rf "$FIXTURE"; mkdir -p "$FIXTURE/bin" "$FIXTURE/stubs" "$FIXTURE/tools"
  cp "$FORGE_SRC" "$FIXTURE/forge.sh"
  git -C "$FIXTURE" init -q -b main 2>/dev/null || git -C "$FIXTURE" init -q
  git -C "$FIXTURE" remote add origin "$1" 2>/dev/null || true
  git -C "$FIXTURE" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m init
  git -C "$FIXTURE" branch -M main 2>/dev/null || true
  local t p
  for t in open xdg-open pbcopy wl-copy xclip; do
    printf '#!/bin/sh\nprintf "%%s\\n" "$*" > "%s/%s.args"\n' "$FIXTURE" "$t" > "$FIXTURE/stubs/$t"
    case "$t" in open|xdg-open) ;; *) printf 'cat > "%s/%s.stdin"\n' "$FIXTURE" "$t" >> "$FIXTURE/stubs/$t" ;; esac
    chmod +x "$FIXTURE/stubs/$t"
  done
  for t in git awk sed cat grep tr head tail sort uname dirname basename mktemp ls readlink wc cut env bash sh rm cp mkdir date sleep find xargs expr tee; do
    p="$(PATH=/usr/bin:/bin command -v "$t" 2>/dev/null || true)"
    [ -z "$p" ] || ln -sf "$p" "$FIXTURE/tools/$t"
  done
}

# forge <args> - forge.sh with no platform CLI, no token and no HARNESS_FORGE in reach. FPATH picks the
# PATH: stubs (a fake open and clipboard come first, then the real system), tools (no open and no
# clipboard exists) or fallback (only what is left in stubs/, on top of tools). Never let a test reach
# the machine's real open or pbcopy.
FPATH_MODE=stubs
forge() {
  local p="$FIXTURE/bin:/usr/bin:/bin"
  case "$FPATH_MODE" in
    stubs) p="$FIXTURE/stubs:$FIXTURE/bin:/usr/bin:/bin" ;;
    tools) p="$FIXTURE/tools" ;;
    fallback) p="$FIXTURE/stubs:$FIXTURE/tools" ;;
  esac
  (
    cd "$FIXTURE" || exit 99
    env -u GITHUB_TOKEN -u GITLAB_TOKEN -u BITBUCKET_TOKEN -u GITEA_TOKEN -u HARNESS_FORGE \
      PATH="$p" bash ./forge.sh "$@" 2>&1
  )
}
# link <output> - the one https:// line of the paste block.
link() { printf '%s\n' "$1" | grep -m1 '^https://' || true; }

TITLE='fix: a & b #1 100% é'
BODY=$'line1\nx=1&y=2'
ARGS=(--head fix/x --base main --title "$TITLE" --body "$BODY" --explain)
ENC_TITLE='fix%3A%20a%20%26%20b%20%231%20100%25%20%C3%A9'
ENC_BODY='line1%0Ax%3D1%26y%3D2'

# --- 1. GitHub: the one forge whose prefill is documented -------------------------------------------------
new_fixture "git@github.com:acme/web.git"
out="$(forge create "${ARGS[@]}")"; rc=$?
is "github: still exit 3 (nothing was opened)" "$rc" "3"
says "github: still says NOT opened" "$out" "NOT opened"
is "github: the link carries an encoded title and body" "$(link "$out")" \
  "https://github.com/acme/web/compare/main...fix/x?quick_pull=1&title=$ENC_TITLE&body=$ENC_BODY"
says "github: the title is also printed as plain text" "$out" "$TITLE"
says "github: the description is also printed as plain text" "$out" "x=1&y=2"
says "github: the output says what the link filled in" "$out" "fills in the title and the description"

out="$(LC_ALL=C forge create "${ARGS[@]}")"
is "github: the same bytes under the C locale" "$(link "$out")" \
  "https://github.com/acme/web/compare/main...fix/x?quick_pull=1&title=$ENC_TITLE&body=$ENC_BODY"

new_fixture "git@github.corp.example:acme/web.git"
out="$(forge create "${ARGS[@]}")"
says "github enterprise: the link keeps the remote's own host" "$(link "$out")" "https://github.corp.example/acme/web/compare/"

# --- 2. Bitbucket: the link does not prefill, so it must not pretend to ---------------------------------
new_fixture "git@ssh.bitbucket.org:acme/web.git"
out="$(forge create "${ARGS[@]}")"; rc=$?
is "bitbucket: exit 3" "$rc" "3"
is "bitbucket: source and dest only" "$(link "$out")" "https://bitbucket.org/acme/web/pull-requests/new?source=fix/x&dest=main"
not_says "bitbucket: no title in the link" "$(link "$out")" "title="
not_says "bitbucket: no description in the link" "$(link "$out")" "description="
says "bitbucket: says the form is not prefilled from the link" "$out" "will not be prefilled from the link"
says "bitbucket: names the one-commit prefill" "$out" "one-commit branch is prefilled from its commit message"
says "bitbucket: the title is printed to copy" "$out" "$TITLE"
says "bitbucket: the description is printed to copy" "$out" "x=1&y=2"

# --- 3. GitLab and Gitea: unconfirmed, so no title/body in the link --------------------------------------
new_fixture "git@gitlab.com:acme/web.git"
out="$(forge create "${ARGS[@]}")"
is "gitlab: source and target only" "$(link "$out")" \
  "https://gitlab.com/acme/web/-/merge_requests/new?merge_request[source_branch]=fix/x&merge_request[target_branch]=main"
says "gitlab: says the form is not prefilled from the link" "$out" "will not be prefilled from the link"
not_says "gitlab: no one-commit note (that is Bitbucket's)" "$out" "one-commit"

new_fixture "https://codeberg.org/acme/web.git"
out="$(forge create "${ARGS[@]}")"
is "gitea: plain compare link" "$(link "$out")" "https://codeberg.org/acme/web/compare/main...fix/x"
says "gitea: says the form is not prefilled from the link" "$out" "will not be prefilled from the link"

# --- 4. a branch name with a character that breaks a URL is encoded -------------------------------------
new_fixture "git@bitbucket.org:acme/web.git"
out="$(forge create --head 'fix/a b#c' --base main --title t --body b --explain)"
is "a branch name is encoded, its slash is kept" "$(link "$out")" "https://bitbucket.org/acme/web/pull-requests/new?source=fix/a%20b%23c&dest=main"

# --- 5. a body too long for a link ----------------------------------------------------------------------
new_fixture "git@github.com:acme/web.git"
long="$(printf 'a%.0s' $(seq 1 7000))END_OF_BODY"
out="$(forge create --head fix/x --base main --title 'short title' --body "$long" --explain)"; rc=$?
is "long body: still exit 3" "$rc" "3"
says "long body: the title stays in the link" "$(link "$out")" "title=short%20title"
not_says "long body: the body is left out of the link" "$(link "$out")" "body="
says "long body: says why" "$out" "too long for a link"
says "long body: the whole description is still printed" "$out" "END_OF_BODY"
l="$(link "$out")"
[ "${#l}" -le 6000 ] && ok "long body: the link stays under the cap" || bad "long body: the link stays under the cap" "length ${#l}"

# --- 6. --open and --copy -------------------------------------------------------------------------------
new_fixture "git@github.com:acme/web.git"
out="$(forge create --head fix/x --base main --title t --body 'the body' --yes --open --copy)"; rc=$?
is "open+copy: still exit 3" "$rc" "3"
if [ -f "$FIXTURE/open.args" ]; then
  says "--open: the link is passed to open" "$(cat "$FIXTURE/open.args")" "https://github.com/acme/web/compare/main...fix/x?quick_pull=1&title=t&body=the%20body"
else
  bad "--open: open was called" "no open.args recorded; output: $out"
fi
if [ -f "$FIXTURE/pbcopy.stdin" ]; then
  is "--copy: the description is on the clipboard" "$(cat "$FIXTURE/pbcopy.stdin")" "the body"
else
  bad "--copy: pbcopy was called" "no pbcopy.stdin recorded; output: $out"
fi

new_fixture "git@github.com:acme/web.git"
out="$(forge create --head fix/x --base main --title t --body b --explain --open --copy)"
[ ! -e "$FIXTURE/open.args" ] && ok "--explain: open is not run" || bad "--explain: open is not run" "open.args exists"
[ ! -e "$FIXTURE/pbcopy.stdin" ] && ok "--explain: the clipboard is not touched" || bad "--explain: the clipboard is not touched" "pbcopy.stdin exists"
says "--explain: says it would open" "$out" "would open"
says "--explain: says it would copy" "$out" "would copy"

new_fixture "git@github.com:acme/web.git"
rm -f "$FIXTURE/stubs/open" "$FIXTURE/stubs/pbcopy"
FPATH_MODE=fallback
out="$(forge create --head fix/x --base main --title t --body b --yes --open --copy)"
FPATH_MODE=stubs
[ -f "$FIXTURE/xdg-open.args" ] && ok "--open: falls back to xdg-open" || bad "--open: falls back to xdg-open" "no xdg-open.args; output: $out"
[ -f "$FIXTURE/wl-copy.stdin" ] && ok "--copy: falls back to wl-copy" || bad "--copy: falls back to wl-copy" "no wl-copy.stdin; output: $out"

new_fixture "git@github.com:acme/web.git"
FPATH_MODE=tools
out="$(forge create --head fix/x --base main --title t --body b --yes --open --copy)"; rc=$?
FPATH_MODE=stubs
is "no tools: still exit 3" "$rc" "3"
says "no tools: says there is nothing to open with" "$out" "no way to open a link"
says "no tools: says there is no clipboard tool" "$out" "no clipboard tool"
says "no tools: the link is still printed" "$out" "https://github.com/acme/web/compare/main...fix/x"

new_fixture "git@github.com:acme/web.git"
out="$(forge create --head fix/x --base main --title t --body b --yes)"
[ ! -e "$FIXTURE/open.args" ] && [ ! -e "$FIXTURE/pbcopy.stdin" ] && ok "without the flags nothing is opened or copied" || bad "without the flags nothing is opened or copied" "a stub ran"

for sub in resolve probe state; do
  out="$(forge "$sub" --open)"; rc=$?
  is "--open is refused on $sub" "$rc" "2"
  out="$(forge "$sub" --copy)"; rc=$?
  is "--copy is refused on $sub" "$rc" "2"
done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
