#!/usr/bin/env bash
# Tests for the "ask as a choice first" rule (issue #137): the rule file, its wiring into the root
# template and the manifest, and the questions the issue names in intent-workflow and the worktree flow.
#
# Text checks only: the rule lives in instructions, not in a script. Repo-local on purpose (not listed in
# core/install-manifest.txt, so it never reaches a consumer bundle).
#
# Run it from anywhere:  bash tests/ask-as-choice-rule.test.sh

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n     %s\n' "$1" "$2"; }
says()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "expected text to contain '$3'" ;; esac; }
saysn() { case "$2" in *"$3"*) bad "$1" "expected text NOT to contain '$3'" ;; *) ok "$1" ;; esac; }

RULE="$REPO/core/governance/rules/ask-as-choice.md"
ROOT="$REPO/core/root-AGENTS.md"
INTENT="$REPO/core/skills/intent-workflow/SKILL.md"
AGENTW="$REPO/core/skills/agent-workflow/SKILL.md"
MANIFEST="$REPO/core/install-manifest.txt"
PORT="$REPO/PORTABILITY.md"

# step <file> <n> - the numbered capture step "<n>. ..." up to the next top-level numbered step
step() { awk -v n="$2" '$0 ~ "^"n"\\. " {on=1; print; next} on && /^[0-9]+\. / {exit} on {print}' "$1"; }

echo "rule file"
if [ -f "$RULE" ]; then
  r="$(cat "$RULE")"; ok "rule file exists"
  says  "names the three outcomes: choice list"   "$r" "selectable question"
  says  "names the three outcomes: free text"     "$r" "free text"
  says  "names the three outcomes: no question"   "$r" "no question"
  says  "2-4 options"                             "$r" "2–4 options"
  says  "recommended first and marked"            "$r" "(Recommended)"
  says  "larger sets: top candidates + other"     "$r" "top"
  says  "confirmation kept for risky actions"     "$r" "yes/no confirmation"
  says  "Claude Code tool named"                  "$r" "AskUserQuestion"
  says  "numbered-list fallback"                  "$r" "numbered list"
  says  "asks only what changes the outcome"      "$r" "change the outcome"
else
  bad "rule file exists" "missing $RULE"
fi

echo "wiring"
says "manifest has an explicit row"   "$(cat "$MANIFEST")" "core/governance/rules/ask-as-choice.md"
says "root gotcha 10"                  "$(cat "$ROOT")" "10. **Ask as a choice first"
says "root gotcha links the rule"      "$(cat "$ROOT")" "core/governance/rules/ask-as-choice.md"
says "root reference map row"          "$(grep '^| ' "$ROOT")" "ask-as-choice.md"
says "portability row"                 "$(cat "$PORT")" "ask-as-choice"

echo "intent capture"
s1="$(step "$INTENT" 1)"; s3="$(step "$INTENT" 3)"; s4="$(step "$INTENT" 4)"
says  "step 1 asks as a choice list"        "$s1" "choice list"
says  "step 1 recommended first"            "$s1" "(Recommended)"
says  "step 1 still writes nothing before an answer" "$s1" "Do **not** write the intent file"
says  "step 3 asks as a choice list"        "$s3" "choice list"
says  "step 3 --pr still skips the question" "$s3" "With \`--pr\` the flag is that answer"
says  "step 4 asks as a choice list"        "$s4" "choice list"
says  "step 4 stays a separate consent"     "$s4" "a distinct"

echo "worktree"
says  "root gotcha 9 names the choice list"  "$(sed -n '/^9\. \*\*Worktrees go/,/^## Before You Start/p' "$ROOT")" "choice list"
says  "agent-workflow worktree uses the choice list" "$(grep -n 'Claude Code may move itself' -A3 "$AGENTW")" "choice list"

echo "review fixes (PR #140)"
says  "required questions are still asked"        "$(cat "$RULE")" "A question a skill or gate requires is still asked"
says  "root gotcha keeps required questions"      "$(cat "$ROOT")" "A question a"
says  "confirmation list is Yes and No only"      "$(cat "$RULE")" "Yes and"
says  "one option is a yes/no, not a list"        "$(cat "$RULE")" "A set of one option is not a list"
says  "intent step 1: fewer than two workspaces"  "$s1" "fewer than two"
says  "intent step 1: repo root counts"           "$s1" "repo root"
for f in adapters/claude-code/.claude/commands/monorepo-harness-plan.md \
         adapters/opencode/.opencode/commands/monorepo-harness-plan.md \
         adapters/codex/.agents/skills/monorepo-harness-plan/SKILL.md; do
  says "$f asks plan mode as a choice list" "$(cat "$REPO/$f")" 'as a choice list: "Enable plan mode?"'
done
for f in adapters/claude-code/.claude/commands/monorepo-harness-intent.md \
         adapters/opencode/.opencode/commands/monorepo-harness-intent.md \
         adapters/codex/.agents/skills/monorepo-harness-intent/SKILL.md; do
  says "$f workspace as a choice list" "$(cat "$REPO/$f")" "as a choice list, to confirm the target workspace"
done
says  "worktree doc says choice list"             "$(cat "$REPO/docs/worktrees.md")" "as a choice list, before the stage writes anything"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
