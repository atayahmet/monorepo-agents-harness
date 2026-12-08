#!/usr/bin/env bash
# Contract test for `--auto-fix` on `/monorepo-harness-review` (issue #77) and
# `/monorepo-harness-security-review` (issue #124).
#
# Structural on purpose: the loop control is model-followed prose, so the contract lives in the stub
# and skill text. The test proves every adapter documents the same flags, that the stub bodies are
# byte-identical, that report-only stays the default, that the loop rules live once in the shared
# loop file (disputed findings, stop-and-ask, artifacts once at the end, no push), and that each
# skill states only what differs.
#
# Repo-local: not listed in core/install-manifest.txt, so it never reaches a consumer bundle.
#
# Run it from anywhere:  bash tests/review-auto-fix-parity.test.sh

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
pass=0; fail=0
ok()   { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad()  { fail=$((fail+1)); printf '  FAIL %s\n     %s\n' "$1" "$2"; }
says() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "expected text to mention '$3'" ;; esac; }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "bodies differ"; fi; }

STUBS=(
  "$REPO/adapters/claude-code/.claude/commands/monorepo-harness-review.md"
  "$REPO/adapters/opencode/.opencode/commands/monorepo-harness-review.md"
  "$REPO/adapters/codex/.agents/skills/monorepo-harness-review/SKILL.md"
)
SEC_STUBS=(
  "$REPO/adapters/claude-code/.claude/commands/monorepo-harness-security-review.md"
  "$REPO/adapters/opencode/.opencode/commands/monorepo-harness-security-review.md"
  "$REPO/adapters/codex/.agents/skills/monorepo-harness-security-review/SKILL.md"
)
PR_SKILL="$REPO/core/skills/pr-review/SKILL.md"
SEC_SKILL="$REPO/core/skills/security-review/SKILL.md"
SHARED="$REPO/core/skills/pr-review/review-fix-loop.md"
WF_SKILL="$REPO/core/skills/agent-workflow/SKILL.md"

# body <file> - everything after the closing frontmatter delimiter.
body() {
  awk '
    BEGIN { fm=0; done=0 }
    NR==1 && /^---[[:space:]]*$/ { fm=1; next }
    fm && !done && /^---[[:space:]]*$/ { done=1; next }
    done || !fm { print }
  ' "$1"
}
# step1 <file> - the numbered step 1 through the line before step 2.
step1() { awk '/^1\. /{on=1} /^2\. /{on=0} on' "$1"; }
# section <file> <heading> - the text under "## <heading>", up to the next "## ".
section() { awk -v h="## $2" '$0==h{on=1; next} /^## /{on=0} on' "$1"; }
flat() { printf '%s' "$1" | tr '\n' ' ' | tr -s ' '; }
lacks() { case "$2" in *"$3"*) bad "$1" "expected text not to mention '$3'" ;; *) ok "$1" ;; esac; }

check_stubs() {
  local f rel text
  for f in "$@"; do
    rel="${f#"$REPO"/}"
    text="$(body "$f")"
    says "$rel step 1 names --auto-fix" "$(step1 "$f")" '--auto-fix'
    says "$rel step 1 names --fix-nits" "$(step1 "$f")" '--fix-nits'
    says "$rel step 1 names --max-rounds" "$(step1 "$f")" '--max-rounds <n>'
    says "$rel step 1 accepts flags in any position" "$(step1 "$f")" 'any position'
    says "$rel step 1 notes flags ignored without --auto-fix" "$(step1 "$f")" 'ignored without `--auto-fix`'
    says "$rel runs the preflight" "$text" 'review-fix-loop.sh preflight'
    says "$rel points at the skill loop section" "$text" '## Review-fix loop (--auto-fix)'
    says "$rel keeps report-only as the default" "$text" 'Without `--auto-fix` this produces a report only'
    says "$rel never pushes" "$text" 'Never push'
  done
  local b0; b0="$(body "$1")"
  shift
  for f in "$@"; do
    same "${f#"$REPO"/} body matches claude-code" "$(body "$f")" "$b0"
  done
}

printf '\nreview stubs document --auto-fix\n'
check_stubs "${STUBS[@]}"
printf '\nsecurity review stubs document --auto-fix\n'
check_stubs "${SEC_STUBS[@]}"

printf '\nthe loop is written once\n'
loop="$(cat "$SHARED" 2>/dev/null)"
says "loop preflight" "$loop" 'review-fix-loop.sh preflight'
says "loop default round limit" "$loop" 'default 2'
says "loop round limit cap" "$loop" 'at most 5'
says "loop nits need --fix-nits" "$loop" '--fix-nits'
says "loop reproduces before fixing" "$loop" 'Reproduce before fixing'
says "loop keeps a verification record" "$loop" 'verification record'
says "loop marks unreproducible findings disputed" "$loop" 'disputed'
says "loop stops and asks" "$loop" 'stop and ask'
says "loop checks new files" "$loop" 'review-fix-loop.sh check-fix'
says "loop checks decision paths" "$loop" 'review-fix-loop.sh decision-due'
says "loop marks decision findings" "$loop" 'needs a decision'
says "loop takes security findings first" "$loop" 'security findings first'
says "loop links the security rules" "$loop" 'Fixing security findings'
says "loop needs a diff that ends at HEAD" "$(flat "$loop")" 'must end at the checked-out `HEAD`'
says "loop writes artifacts once at the end" "$loop" 'once, at the end'
says "loop syncs commits once" "$loop" 'sync-commits'
says "loop never pushes" "$loop" 'never push'
# Review-fix round 1 (dogfood of issue #77): three loop-logic gaps found by pass 0.
says "fix rounds also run for nits with --fix-nits" "$loop" 'the last pass has findings to fix'
says "closing pass includes pass 0" "$(section "$PR_SKILL" 'Review-fix loop (--auto-fix)')" 'including pass 0'
says "a round that fixed nothing makes no commit" "$loop" 'make no commit'

printf '\neach skill states only what differs\n'
pr="$(section "$PR_SKILL" 'Review-fix loop (--auto-fix)')"
sec="$(section "$SEC_SKILL" 'Review-fix loop (--auto-fix)')"
for v in "$pr" "$sec"; do
  says "links the shared loop" "$v" 'review-fix-loop.md'
  lacks "does not repeat the fix steps" "$v" 'Reproduce before fixing'
done
says "review round commit" "$pr" 'fix(review): round'
says "review artifact section" "$pr" '`## Review-fix loop`'
says "review final commit" "$pr" 'docs(review): record review-fix loop'
says "review security trigger" "$pr" 'review-fix-loop.sh security-due'
says "review runs the security Workflow only" "$(flat "$pr")" 'its Workflow only'
says "a round that fixed nothing still gets the security pass" "$(flat "$pr")" 'a round fixed nothing and the security pass has not run'
says "security round commit" "$sec" 'fix(security): round'
says "security artifact section" "$sec" '`## Security review-fix loop`'
says "security final commit" "$sec" 'docs(security): record security review-fix loop'
says "security needs no trigger" "$(flat "$sec")" 'do not run `security-due`'
says "security ends with report-only review passes" "$(flat "$sec")" 'report-only'
says "the extra review pass keeps the original lookup base" "$(flat "$sec")" 'left side of the original diff'

printf '\nrules for security findings\n'
rules="$(flat "$(section "$SEC_SKILL" 'Fixing security findings')")"
says "decision list: auth" "$rules" 'authentication or authorization'
says "decision list: secrets" "$rules" 'key or a secret'
says "decision list: dependencies" "$rules" 'lockfile'
says "decision list: schema" "$rules" 'migration'
says "decision list: deployment" "$rules" 'deployment setting'
says "behavior-changing nits need a decision" "$rules" 'changes behavior for valid input'
says "decision findings are reported" "$rules" '`needs a decision`'
says "harmless reproduction" "$rules" 'harmless value'
flow="$(flat "$(section "$SEC_SKILL" 'Workflow')")"
says "a secret is reported even without --auto-fix" "$flow" '`rotate the secret`'
says "a secret value is never written" "$flow" 'Never write the value'
says "the review report follows the secret rule" "$(flat "$(section "$PR_SKILL" 'Workflow')")" '`rotate the secret`'
says "security out of scope: no push" "$(section "$SEC_SKILL" 'Out of scope')" 'Pushing'
outscope="$(section "$PR_SKILL" 'Out of scope')"
says "out of scope notes local commits only with --auto-fix" "$outscope" '--auto-fix'

printf '\nbuild flow offers the loop\n'
after="$(section "$WF_SKILL" 'After the build — suggest a review (advisory)')"
says "After the build offers --auto-fix" "$after" '/monorepo-harness-review --auto-fix'
says "After the build offers the security loop" "$after" '/monorepo-harness-security-review --auto-fix'
says "the shared loop is an install row" "$(cat "$REPO/core/install-manifest.txt")" 'core/skills/pr-review/review-fix-loop.md'

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
