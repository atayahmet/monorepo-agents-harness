#!/usr/bin/env bash
# Tests for issue #115: a fresh install seeds every workspace's AGENTS.md and pointer file, one
# command installs the core and an adapter, and the pointer files come from one list
# (.agents/pointers.txt). Repo-local on purpose: NOT listed in core/install-manifest.txt.
# Every case runs in throwaway git repos under mktemp -d, installed from this checkout.
#   bash tests/install-seed.test.sh

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/harness-seed-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
TMP="$(cd "$TMP" && pwd -P)"
mkdir -p "$TMP/home"
export HOME="$TMP/home" GIT_CONFIG_NOSYSTEM=1 GIT_CEILING_DIRECTORIES="$(dirname "$TMP")"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

pass=0; fail=0
ok()    { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad()   { fail=$((fail+1)); printf '  FAIL %s\n     %s\n' "$1" "$2"; }
is()    { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected '$3', got '$2'"; fi; }
says()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "expected '$3' in: $2" ;; esac; }
saysn() { case "$2" in *"$3"*) bad "$1" "did not expect '$3' in: $2" ;; *) ok "$1" ;; esac; }
check() { local n="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$n"; else bad "$n" "failed: $*"; fi; }
checkn() { local n="$1"; shift; if "$@" >/dev/null 2>&1; then bad "$n" "succeeded: $*"; else ok "$n"; fi; }

# new_consumer <dir> - a git repo with a root package and two workspaces (web has scripts).
new_consumer() {
  local d="$1"
  rm -rf "$d"; mkdir -p "$d/apps/web" "$d/apps/api"
  git init -q -b main "$d"
  echo '{"name":"consumer"}' > "$d/package.json"
  echo '{"name":"@acme/web","scripts":{"build":"tsc","test:unit":"vitest"}}' > "$d/apps/web/package.json"
  echo '{}' > "$d/apps/api/package.json"
  git -C "$d" add -A && git -C "$d" commit -qm "project"
}
# install_in <dir> [install-harness args...] - sets INST_RC and INST_LOG (stdout and stderr).
install_in() {
  local d="$1"; shift
  INST_LOG="$(cd "$d" && bash "$REPO/core/scripts/install-harness.sh" --from "$REPO" --no-git-hook --project-name consumer "$@" 2>&1)"
  INST_RC=$?
}
audit_in() { AUD_OUT="$(cd "$1" && bash .agents/monorepo-agents-harness/core/scripts/audit-install.sh 2>&1)"; AUD_RC=$?; }
lint_in() { LINT_OUT="$(cd "$1" && bash .agents/monorepo-agents-harness/core/scripts/agents-tree.sh lint "$2" 2>&1)"; LINT_RC=$?; }
snap() { ( cd "$1" && find . \( -path ./.git -o -path ./.agents/.harness-trash \) -prune -o \( -type f -o -type l \) -print | LC_ALL=C sort | while IFS= read -r f; do
  if [ -L "$f" ]; then printf '%s -> %s\n' "$f" "$(readlink "$f")"; else printf '%s %s\n' "$f" "$(cksum < "$f")"; fi; done ); }
count() { printf '%s\n' "$1" | grep -c -- "$2" || true; }

echo "AC1 - a fresh install seeds every workspace AGENTS.md and the pointer"
C1="$TMP/c1"; new_consumer "$C1"; install_in "$C1"
is    "the install exits 0" "$INST_RC" 0
for ws in web api; do
  check "apps/$ws gets an AGENTS.md" test -f "$C1/apps/$ws/AGENTS.md"
  is    "apps/$ws CLAUDE.md links to AGENTS.md" "$(readlink "$C1/apps/$ws/CLAUDE.md" 2>/dev/null)" "AGENTS.md"
  checkn "apps/$ws gets no GEMINI.md" test -e "$C1/apps/$ws/GEMINI.md" -o -L "$C1/apps/$ws/GEMINI.md"
done
seed="$(cat "$C1/apps/web/AGENTS.md")"
says  "the seed carries the marker on line 1" "$(head -1 "$C1/apps/web/AGENTS.md")" "monorepo-agents-harness: workspace-AGENTS.md seed v"
says  "the seed names the package" "$seed" "@acme/web"
says  "the seed links the root AGENTS.md" "$seed" "../../AGENTS.md"
says  "the seed lists a script (npm, no lockfile)" "$seed" "npm run build -w @acme/web"
says  "the seed keeps a script name with a colon" "$seed" "npm run test:unit -w @acme/web"
saysn "the seed has no placeholder left" "$seed" "{{"
apiseed="$(cat "$C1/apps/api/AGENTS.md")"
says  "a workspace without scripts still gets its name" "$apiseed" "# api"
saysn "a workspace without scripts has no Commands table" "$apiseed" "## Commands"
check "the root AGENTS.md is not touched by the seed" test "$(head -1 "$C1/AGENTS.md")" != "$(head -1 "$C1/apps/web/AGENTS.md")"
lint_in "$C1" apps/web
is    "agents-tree lint passes on a seeded workspace" "$LINT_RC" 0
audit_in "$C1"
is    "audit-install is clean after the core install" "$AUD_RC" 0
says  "the install still names the next command without --adapter" "$INST_LOG" "install-adapter.sh"
before="$(snap "$C1")"; install_in "$C1"
is    "a second install exits 0" "$INST_RC" 0
is    "a second install changes nothing" "$(snap "$C1")" "$before"
saysn "the hint no longer says the workspace has no AGENTS.md" "$INST_LOG" "no AGENTS.md in"
says  "the hint says the AGENTS.md is a seed" "$INST_LOG" "seed only"

echo "package manager from the lockfile"
C2="$TMP/c2"; new_consumer "$C2"; : > "$C2/pnpm-lock.yaml"; install_in "$C2"
says  "pnpm lockfile -> pnpm --filter" "$(cat "$C2/apps/web/AGENTS.md")" "pnpm --filter @acme/web build"
C3="$TMP/c3"; new_consumer "$C3"; : > "$C3/yarn.lock"; install_in "$C3"
says  "yarn lockfile -> yarn workspace" "$(cat "$C3/apps/web/AGENTS.md")" "yarn workspace @acme/web build"

echo "never changes an existing file"
C4="$TMP/c4"; new_consumer "$C4"
printf '# mine\nown rules\n' > "$C4/apps/web/AGENTS.md"
printf 'plain claude rules\n' > "$C4/apps/api/CLAUDE.md"
git -C "$C4" add -A && git -C "$C4" commit -qm "own files"
install_in "$C4"
is    "own AGENTS.md is byte-identical" "$(cat "$C4/apps/web/AGENTS.md")" "$(printf '# mine\nown rules')"
is    "a workspace with its own AGENTS.md still gets the pointer" "$(readlink "$C4/apps/web/CLAUDE.md" 2>/dev/null)" "AGENTS.md"
check "a plain CLAUDE.md stays a plain file" test ! -L "$C4/apps/api/CLAUDE.md"
is    "a plain CLAUDE.md keeps its content" "$(cat "$C4/apps/api/CLAUDE.md")" "plain claude rules"
check "the workspace next to a plain CLAUDE.md still gets its AGENTS.md" test -f "$C4/apps/api/AGENTS.md"
says  "the install reports the plain CLAUDE.md" "$INST_LOG" "apps/api/CLAUDE.md"

echo "no JSON package and the repo root"
C5="$TMP/c5"; new_consumer "$C5"; mkdir -p "$C5/services/billing"; printf 'module x\n' > "$C5/services/billing/go.mod"
printf 'services/billing\n.\n' > "$C5/.agents-workspaces.tmp"; mkdir -p "$C5/.agents"; mv "$C5/.agents-workspaces.tmp" "$C5/.agents/workspaces.txt"
install_in "$C5"
bseed="$(cat "$C5/services/billing/AGENTS.md" 2>/dev/null)"
says  "a workspace without package.json gets its directory name" "$bseed" "# billing"
saysn "a workspace without package.json has no Commands table" "$bseed" "## Commands"
check "the repo-root workspace gets no CLAUDE.md from the scaffold" test ! -e "$C5/CLAUDE.md" -a ! -L "$C5/CLAUDE.md"
saysn "the root AGENTS.md is not a seed" "$(head -1 "$C5/AGENTS.md")" "workspace-AGENTS.md seed"

echo "AC3 - pointers.txt chooses the pointer files"
C6="$TMP/c6"; new_consumer "$C6"; mkdir -p "$C6/.agents"; printf 'CLAUDE.md\nGEMINI.md\n' > "$C6/.agents/pointers.txt"
install_in "$C6"
is    "GEMINI.md listed: the seed gets a GEMINI.md link" "$(readlink "$C6/apps/web/GEMINI.md" 2>/dev/null)" "AGENTS.md"
lint_in "$C6" apps/web; is "GEMINI.md listed: lint passes" "$LINT_RC" 0
rm "$C6/apps/web/GEMINI.md"; lint_in "$C6" apps/web
is    "GEMINI.md listed: a missing link fails lint" "$LINT_RC" 1

echo "AC2 - install-harness.sh --adapter claude-code"
C7="$TMP/c7"; new_consumer "$C7"; install_in "$C7" --adapter claude-code
is    "the install exits 0" "$INST_RC" 0
check "the root CLAUDE.md exists" test -f "$C7/CLAUDE.md"
says  "the root CLAUDE.md imports AGENTS.md" "$(cat "$C7/CLAUDE.md")" "@AGENTS.md"
says  "the log names the adapter file it wrote" "$INST_LOG" "+ CLAUDE.md"
says  "pointers.txt lists CLAUDE.md" "$(cat "$C7/.agents/pointers.txt" 2>/dev/null)" "CLAUDE.md"
is    "one combined Needs you list" "$(count "$INST_LOG" '^Needs you:')" 1
saysn "no 'next ->' line when the adapter was installed" "$INST_LOG" "next -> bash"
audit_in "$C7"; is "audit-install is clean" "$AUD_RC" 0
lint_in "$C7" apps/web; is "lint passes with only CLAUDE.md listed" "$LINT_RC" 0
before="$(snap "$C7")"; install_in "$C7" --adapter claude-code
is    "running it again exits 0" "$INST_RC" 0
is    "running it again changes nothing" "$(snap "$C7")" "$before"
is    "pointers.txt lists CLAUDE.md once" "$(count "$(cat "$C7/.agents/pointers.txt")" '^CLAUDE.md$')" 1

echo "repeatable and validated"
C8="$TMP/c8"; new_consumer "$C8"; install_in "$C8" --adapter claude-code --adapter codex
is    "two adapters: exit 0" "$INST_RC" 0
check "claude-code command installed" test -f "$C8/.claude/commands/monorepo-harness-init.md"
check "codex skill installed" test -f "$C8/.agents/skills/monorepo-harness-init/SKILL.md"
is    "two adapters: still one Needs you list" "$(count "$INST_LOG" '^Needs you:')" 1
C9="$TMP/c9"; new_consumer "$C9"; install_in "$C9" --adapter nope
is    "an unknown adapter exits 2" "$INST_RC" 2
says  "the error names the adapter" "$INST_LOG" "nope"
checkn "an unknown adapter installs nothing" test -e "$C9/.agents/monorepo-agents-harness"
install_in "$C9" --adapter
is    "--adapter without a value exits 2" "$INST_RC" 2
checkn "--adapter without a value installs nothing" test -e "$C9/.agents/monorepo-agents-harness"

echo "an existing root CLAUDE.md is never rewritten"
C10="$TMP/c10"; new_consumer "$C10"; printf '# my claude file\n' > "$C10/CLAUDE.md"
git -C "$C10" add -A && git -C "$C10" commit -qm "own claude" 
install_in "$C10" --adapter claude-code
is    "an existing CLAUDE.md is left alone" "$(cat "$C10/CLAUDE.md")" "# my claude file"
check "a proposal is written beside it" test -f "$C10/CLAUDE.md.harness-proposed"
says  "the one list names the import line" "$INST_LOG" "does not import @AGENTS.md"
is    "the install exits 1 (audit gap: no import)" "$INST_RC" 1
is    "still one Needs you list" "$(count "$INST_LOG" '^Needs you:')" 1

echo "pointer rows"
C11="$TMP/c11"; new_consumer "$C11"; mkdir -p "$C11/.agents"; printf 'GEMINI.md\n' > "$C11/.agents/pointers.txt"
install_in "$C11" --adapter claude-code
is    "a list without CLAUDE.md gains it from the adapter row" "$(count "$(cat "$C11/.agents/pointers.txt")" '^CLAUDE.md$')" 1
is    "the project's own line stays" "$(count "$(cat "$C11/.agents/pointers.txt")" '^GEMINI.md$')" 1
C12="$TMP/c12"; new_consumer "$C12"; install_in "$C12"
( cd "$C12" && bash .agents/monorepo-agents-harness/core/scripts/install-adapter.sh claude-code --refresh >/dev/null 2>&1 )
checkn "--refresh never writes pointers.txt" test -e "$C12/.agents/pointers.txt"
C13="$TMP/c13"; new_consumer "$C13"; install_in "$C13" --adapter claude-code
printf 'GEMINI.md\n' > "$C13/.agents/pointers.txt"; audit_in "$C13"
is    "audit: a list without the adapter's pointer is a gap" "$AUD_RC" 1
says  "audit: names pointers.txt and CLAUDE.md" "$AUD_OUT" ".agents/pointers.txt"
C14="$TMP/c14"; new_consumer "$C14"; install_in "$C14"
( cd "$C14" && bash .agents/monorepo-agents-harness/core/scripts/install-adapter.sh claude-code --followups-file "$TMP/fu.txt" >"$TMP/fu.out" 2>&1 )
saysn "--followups-file: no Needs you block of its own" "$(cat "$TMP/fu.out")" "Needs you:"
check "--followups-file: the lines went to the file" test -s "$TMP/fu.txt"

echo "audit: a workspace without AGENTS.md is a gap"
C15="$TMP/c15"; new_consumer "$C15"; install_in "$C15"; rm "$C15/apps/api/AGENTS.md"
audit_in "$C15"
is    "audit exits 1" "$AUD_RC" 1
says  "audit names the missing AGENTS.md" "$AUD_OUT" "apps/api/AGENTS.md"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
