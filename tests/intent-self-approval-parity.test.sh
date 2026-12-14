#!/usr/bin/env bash
# Parity check for `/monorepo-harness-intent --self-approval` (issue #141): the shared skill, the
# intent governance file, the three adapter entry points and the docs carry the same contract.
# Repo-local, never installed.

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n     %s\n' "$1" "$2"; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "expected to find: $3" ;; esac; }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "files differ"; fi; }

SKILL="$REPO/core/skills/intent-workflow/SKILL.md"
GOV="$REPO/core/governance/intents/AGENTS.md"
A="$REPO/adapters"
INTENT=("$A/claude-code/.claude/commands/monorepo-harness-intent.md"
        "$A/opencode/.opencode/commands/monorepo-harness-intent.md"
        "$A/codex/.agents/skills/monorepo-harness-intent/SKILL.md")
DISPATCH=("$A/claude-code/.claude/commands/monorepo-harness-intent-dispatch.md"
          "$A/opencode/.opencode/commands/monorepo-harness-intent-dispatch.md"
          "$A/codex/.agents/skills/monorepo-harness-intent-dispatch/SKILL.md")
NAMES=(claude opencode codex)

flat() { tr -s ' \n' '  ' < "$1"; }
skill="$(flat "$SKILL")"
says "skill description names the flag" "$(grep -m1 '^description:' "$SKILL")" "--self-approval"
says "skill has the capture section" "$skill" '### With `--self-approval`'
says "skill: only the flag writes the field" "$skill" "Only this flag writes the field"
says "skill: flag with a review flag is a usage error" "$skill" '`--self-approval` together with `--approve`, `--reject` or `review` is a usage error'
says "skill: approve asks forge with the intent" "$skill" "forge.sh self-approval <ref> --intent <intent.md>"
says "skill: dispatch runs the pre-check" "$skill" "check-intent-self-approvable <intent.md>"
says "skill: dispatch asks for a yes" "$skill" '**"Self-approve this intent and continue?"**'
says "skill: a real review wins" "$skill" "A real approving review still wins"
says "skill: merged PR is not pushed" "$skill" "A **merged** PR: write the file only; commit and push nothing"
says "skill: project can forbid it" "$skill" 'A `self_approval` key in `tracker.md` with any other value forbids both'

# review findings and nits
says "skill: approve checks out the PR branch before the check" "$skill" "Check out that PR's head branch before this check"
says "skill: dispatch reads the PR state first" "$skill" 'First run `bash .agents/monorepo-agents-harness/core/scripts/forge.sh state <ref>`'
says "skill: a merged PR stays on the default branch" "$skill" "MERGED → switch to the default branch"
says "skill: fetch before the pre-check" "$skill" "git fetch origin <default>\` before the pre-check"
says "skill: switch back after dispatch" "$skill" "switch back to the branch you started on"
says "skill: tracker.md keys are kept" "$skill" "Keep every other key and line of an existing file"
says "skill: only intent files" "$skill" "the PR changes intent files only, this one included"

gov="$(flat "$GOV")"
says "governance describes the intent field" "$gov" '**`self_approval: true`** on an intent'
says "governance: project can forbid it" "$gov" 'any other value forbids both'
says "governance: only intent files" "$gov" "the PR changes intent files only, this one included"
template="$(awk '/^## Intent file format/ { s=1 } s && /^```markdown/ { f=1; next } f && /^```/ { exit } f' "$GOV")"
says "the template block was found" "$template" "status: pending"
case "$template" in
  *self_approval*) bad "the template block has no self_approval line" "an agent could copy it" ;;
  *) ok "the template block has no self_approval line" ;;
esac

# The capture bullet, the dispatch paragraph and the approve bullet are identical on all three agents.
cap() { awk '/^[0-9]+\. If the user passes `--self-approval/ { f=1 } f && /^$/ { exit } f' "$1"; }
dis() { awk '/^   \*\*A marked intent\*\*/ { f=1 } f && /^[0-9]+\. / { exit } f' "$1"; }
for i in 0 1 2; do
  n="${NAMES[$i]}"
  c="$(cap "${INTENT[$i]}")"; d="$(dis "${DISPATCH[$i]}")"
  says "$n: capture bullet writes the field" "$c" '`self_approval: true`'
  says "$n: capture bullet says it is no approval" "$c" "It is not an approval"
  says "$n: approve bullet passes the intent" "$(flat "${INTENT[$i]}")" "forge.sh self-approval <ref> --intent <intent.md>"
  says "$n: dispatch runs the pre-check" "$d" "check-intent-self-approvable <intent.md>"
  says "$n: dispatch writes nothing before a yes" "$d" "write nothing before a yes"
  says "$n: dispatch does not push a merged PR" "$(flat "${DISPATCH[$i]}")" "A merged PR → skip"
  says "$n: no merge question for a merged PR" "$(flat "${DISPATCH[$i]}")" "or a PR that is already merged → skip silently"
done
same "claude and opencode capture bullets identical" "$(cap "${INTENT[0]}")" "$(cap "${INTENT[1]}")"
same "claude and codex capture bullets identical" "$(cap "${INTENT[0]}")" "$(cap "${INTENT[2]}")"
same "claude and opencode dispatch paragraphs identical" "$(dis "${DISPATCH[0]}")" "$(dis "${DISPATCH[1]}")"
same "claude and codex dispatch paragraphs identical" "$(dis "${DISPATCH[0]}")" "$(dis "${DISPATCH[2]}")"

for n in claude-code opencode codex; do
  says "$n README names both ways to opt in" "$(flat "$A/$n/README.md")" "where the project or the intent allows it"
done
says "docs/intents.md describes the flag" "$(flat "$REPO/docs/intents.md")" "/monorepo-harness-intent --self-approval"
says "PORTABILITY.md describes the flag" "$(flat "$REPO/PORTABILITY.md")" "--self-approval"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
