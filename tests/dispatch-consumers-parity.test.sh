#!/usr/bin/env bash
# Parity check for dispatch's consumer scan and early open questions (issue #111): the shared skill and
# the three adapter entry points must all carry the same rules. Repo-local, never installed.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n     %s\n' "$1" "$2"; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "expected to find: $3" ;; esac; }
lacks() { case "$2" in *"$3"*) bad "$1" "must not contain: $3" ;; *) ok "$1" ;; esac; }

SKILL="$REPO/core/skills/intent-workflow/SKILL.md"
ENTRIES=(
  "claude:$REPO/adapters/claude-code/.claude/commands/monorepo-harness-intent-dispatch.md"
  "opencode:$REPO/adapters/opencode/.opencode/commands/monorepo-harness-intent-dispatch.md"
  "codex:$REPO/adapters/codex/.agents/skills/monorepo-harness-intent-dispatch/SKILL.md"
)

flat() { tr -s ' \n' '  ' < "$1"; }
skill="$(flat "$SKILL")"
says "skill: not from the intent's wording alone" "$skill" "Do not take the secondary workspaces from the intent's wording alone"
says "skill: lists consumers before proposing phases" "$skill" "list every workspace that consumes what the intent touches"
says "skill: one decision per consumer" "$skill" 'a phase, or "no change" with a reason'
says "skill: open questions asked before any issue exists" "$skill" "Open questions that change the issue tree are asked here, before any issue exists"
says "skill: never copied into an issue body" "$skill" "Never copy such a question"
says "skill: hard never on unlisted consumers" "$skill" "no phase list proposed before the consumers of the contract are listed and decided"

for e in "${ENTRIES[@]}"; do
  name="${e%%:*}"; body="$(flat "${e#*:}")"
  says "$name: lists consumers before proposing phases" "$body" "list every workspace that consumes what the intent touches"
  says "$name: one decision per consumer" "$body" 'a phase, or "no change" with a reason'
  says "$name: asks tree-changing questions before any issue" "$body" "before any issue exists"
  says "$name: never copies a question into an issue body" "$body" "never copy one into an issue body"
  lacks "$name: names no project-specific workspace" "$body" "apps/web"
done

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
