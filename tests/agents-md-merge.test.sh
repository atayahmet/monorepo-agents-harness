#!/usr/bin/env bash
# Tests for the shell lines inside core/skills/agents-md-merge/SKILL.md (issue #133). An agent copies
# these lines and runs them, so the suite runs the skill's own blocks, not a copy of them:
#   - Step 0 reads the provenance marker, prerelease versions included
#   - Step 9 moves the scratch folder aside and deletes nothing
#
# Repo-local on purpose: NOT listed in core/install-manifest.txt, so it never reaches a consumer.
# Run it from anywhere:  bash tests/agents-md-merge.test.sh

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
SKILL="$REPO/core/skills/agents-md-merge/SKILL.md"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/harness-agents-md-merge.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
export GIT_CEILING_DIRECTORIES="$TMP"
cd "$TMP" || exit 1

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n     %s\n' "$1" "$2"; }

# step_block <n> — the first ```bash block under "### Step <n> ".
step_block() {
  awk -v want="### Step $1 " '
    index($0, "### Step ") == 1 { in_step = (index($0, want) == 1) }
    in_step && $0 == "```bash" { take = 1; next }
    take && $0 == "```" { exit }
    take { print }
  ' "$SKILL"
}

FIX="$TMP/consumer"
new_fixture() {
  rm -rf "$FIX"; mkdir -p "$FIX/.agents/monorepo-agents-harness" "$FIX/new"
  cp -R "$REPO/core" "$FIX/.agents/monorepo-agents-harness/core"
  cp "$REPO/VERSION" "$FIX/new/VERSION"
  ( cd "$FIX" && git init -q . )
}

# base_ver <line 1 of AGENTS.md> — what Step 0 puts in BASE_VER.
base_ver() {
  new_fixture
  printf '%s\n\n# demo — Agent Guidelines\n' "$1" > "$FIX/AGENTS.md"
  ( cd "$FIX" && NEW="$FIX/new" bash -c "$(step_block 0)"'
printf "%s" "$BASE_VER"' )
}

expect() { # <name> <line 1> <expected version, may be empty>
  local got; got="$(base_ver "$2")"
  [ "$got" = "$3" ] && ok "$1" || bad "$1" "expected '$3', got '$got'"
}

echo "agents-md-merge: Step 0 reads the marker"
[ -n "$(step_block 0)" ] && ok "Step 0 has a bash block" || bad "Step 0 has a bash block" "none found"
marker() { printf '<!-- monorepo-agents-harness: root-AGENTS.md v%s -->' "$1"; }
expect "release marker"          "$(marker 0.4.0)"          "0.4.0"
expect "prerelease marker"       "$(marker 0.4.0-rc.58)"    "0.4.0-rc.58"
expect "CRLF prerelease marker"  "$(marker 0.4.0-rc.58)$(printf '\r')" "0.4.0-rc.58"
expect "no marker"               "# demo"                   ""
expect "another file's marker"   "<!-- monorepo-agents-harness: root-REVIEW.md v0.4.0 -->" ""
expect "a version in a heading"  "# Release notes v1.2.3"   ""

echo "agents-md-merge: Step 9 cleans up without deleting"
new_fixture
mkdir -p "$FIX/.agents/.harness-agents-md-merge"; echo keep > "$FIX/.agents/.harness-agents-md-merge/proposed.md"
out="$(cd "$FIX" && bash -c "$(step_block 9)" 2>&1)"; rc=$?
[ "$rc" -eq 0 ] && ok "cleanup exits 0" || bad "cleanup exits 0" "rc=$rc: $out"
[ -e "$FIX/.agents/.harness-agents-md-merge" ] && bad "scratch folder is gone" "still there" || ok "scratch folder is gone"
find "$FIX/.agents/.harness-trash" -name proposed.md 2>/dev/null | grep -q . \
  && ok "its files are in the harness trash" || bad "its files are in the harness trash" "$out"
out="$(cd "$FIX" && bash -c "$(step_block 9)" 2>&1)"; rc=$?
[ "$rc" -eq 0 ] && ok "a second cleanup is a quiet no-op" || bad "a second cleanup is a quiet no-op" "rc=$rc: $out"

echo "no skill deletes a folder"
hits="$(find "$REPO/core/skills" -name '*.md' -exec awk '
  FNR == 1 { code = 0 }
  /^[[:space:]]*```/ { code = !code; next }
  code && /rm -r/ { print FILENAME ":" FNR ": " $0 }
' {} +)"
[ -z "$hits" ] && ok "no 'rm -r' in a skill code block" || bad "no 'rm -r' in a skill code block" "$hits"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
