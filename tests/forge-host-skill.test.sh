#!/usr/bin/env bash
# Tests for two forge.sh lookups that decide what the handoff tells the agent (issue #113):
#   1. an SSH-only remote host (ssh.bitbucket.org, ssh.github.com, ...) must not become the web host
#      in a pull-request URL;
#   2. find_project_skill must match only a skill that documents THIS forge, never a harness-owned
#      skill and never a name that merely contains "pr" ("im-pr-ovement").
#
# Repo-local on purpose: this file is NOT listed in core/install-manifest.txt, so it never reaches a
# consumer bundle.
#
# The fixture is a throwaway git repo. No CLI, no token and no curl stub: the only mechanism the
# script may find is a project skill, which is exactly what is under test.
#
# Run it from anywhere:  bash tests/forge-host-skill.test.sh

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
FIXTURE="$(mktemp -d "${TMPDIR:-/tmp}/harness-host-skill-test.XXXXXX")"
trap 'rm -rf "$FIXTURE"' EXIT

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n     %s\n' "$1" "$2"; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "expected output to mention '$3', got: $2" ;; esac; }
not_says() { case "$2" in *"$3"*) bad "$1" "output must not mention '$3', got: $2" ;; *) ok "$1" ;; esac; }

FORGE_SRC="$REPO/core/scripts/forge.sh"

# new_fixture <origin-url> — a git repo with that origin and a copy of forge.sh. Harness-owned skills
# live in $FIXTURE/.agents/monorepo-agents-harness/core/skills/, as they do in a consumer project.
new_fixture() {
  rm -rf "$FIXTURE"; mkdir -p "$FIXTURE/bin"
  cp "$FORGE_SRC" "$FIXTURE/forge.sh"
  git -C "$FIXTURE" init -q -b main 2>/dev/null || git -C "$FIXTURE" init -q
  git -C "$FIXTURE" remote add origin "$1" 2>/dev/null || true
  git -C "$FIXTURE" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m init
  git -C "$FIXTURE" branch -M main 2>/dev/null || true
}

# forge <args> — forge.sh with no platform CLI, no token and no HARNESS_FORGE in reach.
forge() {
  (
    cd "$FIXTURE" || exit 99
    env -u GITHUB_TOKEN -u GITLAB_TOKEN -u BITBUCKET_TOKEN -u GITEA_TOKEN -u HARNESS_FORGE \
      PATH="$FIXTURE/bin:/usr/bin:/bin" bash ./forge.sh "$@" 2>&1
  )
}

# harness_skill <name> [<SKILL.md text>] — a harness-shipped skill, symlinked into .claude/skills/
# the way adapters/claude-code/manifest.txt does it.
harness_skill() {
  local d="$FIXTURE/.agents/monorepo-agents-harness/core/skills/$1"
  mkdir -p "$d" "$FIXTURE/.claude/skills"
  printf '%s\n' "${2:-# $1}" > "$d/SKILL.md"
  ln -s "$d" "$FIXTURE/.claude/skills/$1"
}
# project_skill <name> [<SKILL.md text>] — a skill the project wrote itself.
project_skill() {
  local d="$FIXTURE/.claude/skills/$1"
  mkdir -p "$d"
  printf '%s\n' "${2:-# $1}" > "$d/SKILL.md"
}

PR_ARGS=(--head fix/x --title t --body b --explain)

# --- 1. SSH-only hosts are not web hosts ----------------------------------------------------------------
new_fixture "git@ssh.bitbucket.org:acme/web.git"
out="$(forge resolve)"
says "ssh.bitbucket.org resolves to the web host" "$out" "host=bitbucket.org "
not_says "ssh.bitbucket.org is not kept as the host" "$out" "host=ssh.bitbucket.org"
out="$(forge create "${PR_ARGS[@]}")"
says "the paste URL uses bitbucket.org" "$out" "https://bitbucket.org/acme/web/pull-requests/new?source=fix/x&dest=main"
not_says "the paste URL never names the ssh host" "$out" "ssh.bitbucket.org"

new_fixture "ssh://git@altssh.bitbucket.org:443/acme/web.git"
says "altssh.bitbucket.org resolves to the web host" "$(forge resolve)" "host=bitbucket.org "

new_fixture "git@SSH.Bitbucket.org:acme/web.git"
says "the ssh host is matched without regard to case" "$(forge resolve)" "host=bitbucket.org "

new_fixture "ssh://git@ssh.github.com:443/acme/web.git"
says "ssh.github.com resolves to the web host" "$(forge resolve)" "host=github.com "

new_fixture "ssh://git@altssh.gitlab.com:443/acme/web.git"
out="$(forge resolve)"
says "altssh.gitlab.com resolves to the web host" "$out" "host=gitlab.com "
says "altssh.gitlab.com is still GitLab" "$out" "platform=gitlab"

new_fixture "git@bitbucket.org:acme/web.git"
says "a plain bitbucket.org remote is unchanged" "$(forge resolve)" "host=bitbucket.org "

new_fixture "git@gitlab.corp.example:acme/web.git"
says "a self-hosted host is unchanged" "$(forge resolve)" "host=gitlab.corp.example "

new_fixture "git@ssh.gitlab.corp.example:acme/web.git"
says "an unknown ssh. host is left alone: it may be the real web host" "$(forge resolve)" "host=ssh.gitlab.corp.example "

# --- 2. project skills: only one that documents this forge ----------------------------------------------
new_fixture "git@bitbucket.org:acme/web.git"
harness_skill self-improvement-workflow
harness_skill agent-workflow
out="$(forge probe)"
says "only harness skills: probe finds nothing" "$out" "probe result=none"
not_says "only harness skills: no skill mechanism" "$out" "mechanism=skill"
out="$(forge create "${PR_ARGS[@]}")"
not_says "only harness skills: create does not hand off to a skill" "$out" "mechanism=skill"
not_says "only harness skills: create does not forbid a generic command" "$out" "defines its own procedure"
says "only harness skills: create gives the paste-ready URL" "$out" "https://bitbucket.org/acme/web/pull-requests/new"

new_fixture "git@bitbucket.org:acme/web.git"
harness_skill release-notes "Mentions Bitbucket in passing."
out="$(forge probe)"
not_says "a harness skill is skipped even when its SKILL.md names the forge" "$out" "mechanism=skill"

new_fixture "git@bitbucket.org:acme/web.git"
project_skill improvement-notes
project_skill release-notes "Our release checklist."
out="$(forge probe)"
not_says "a project skill that does not name the forge is not a match" "$out" "mechanism=skill"

new_fixture "git@bitbucket.org:acme/web.git"
project_skill bitbucket-pr
out="$(forge probe)"
says "a project skill named for the forge matches" "$out" "probe result=agent-only mechanism=skill"
says "the match is the project skill" "$out" "bitbucket-pr"
out="$(forge create "${PR_ARGS[@]}")"
says "create hands off to the project skill" "$out" "defines its own procedure"

new_fixture "git@bitbucket.org:acme/web.git"
project_skill open-pr "Open the pull request in Bitbucket Cloud with the web form."
out="$(forge probe)"
says "a project skill whose SKILL.md names the forge matches" "$out" "probe result=agent-only mechanism=skill"

new_fixture "git@bitbucket.org:acme/web.git"
project_skill github-pr "Open the pull request on GitHub."
not_says "a skill for another forge is not a match" "$(forge probe)" "mechanism=skill"

new_fixture "https://codeberg.org/acme/web.git"
project_skill codeberg-pr
says "codeberg counts as a Gitea skill name" "$(forge probe)" "probe result=agent-only mechanism=skill"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
