#!/usr/bin/env bash
# Tests for sync-default-branch.sh — spec and intent capture start from an up-to-date default branch
# (issue #123). Sections follow the acceptance criteria of the task spec (AC1–AC8).
#
# Repo-local on purpose: this file is NOT listed in core/install-manifest.txt, so it never reaches a
# consumer bundle.
#
# Every case runs in throwaway repositories under mktemp -d, each with its own bare `origin`:
#   bash tests/sync-default-branch.test.sh

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
SYNC="$REPO/core/scripts/sync-default-branch.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/harness-sync-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
TMPP="$(cd "$TMP" && pwd -P)"

cd "$TMP" || exit 1
export GIT_CEILING_DIRECTORIES="$(dirname "$TMPP")"
mkdir -p "$TMP/home"
export HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/home/.config" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

pass=0; fail=0
ok()     { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad()    { fail=$((fail+1)); printf '  FAIL %s\n     %s\n' "$1" "$2"; }
is()     { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected '$3', got '$2'"; fi; }
says()   { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "expected to mention '$3', got: $2" ;; esac; }
saysn()  { case "$2" in *"$3"*) bad "$1" "expected NOT to mention '$3', got: $2" ;; *) ok "$1" ;; esac; }

# run <dir> <args...> - run the script in <dir>. Sets OUT (stdout), ERR (stderr) and RC.
run() {
  local d="$1"; shift
  OUT="$(cd "$d" && bash "$SYNC" "$@" 2>"$TMP/.err")"; RC=$?
  ERR="$(cat "$TMP/.err")"
}

put()    { mkdir -p "$(dirname "$1/$2")"; printf '%s\n' "${3:-$2}" > "$1/$2"; }
commit() { put "$1" "$2" "${3:-$2}"; git -C "$1" add -A && git -C "$1" commit -qm "${3:-$2}"; }
branch() { git -C "$1" symbolic-ref --quiet --short HEAD || echo '(detached)'; }
sha()    { git -C "$1" rev-parse "${2:-HEAD}"; }
# state <dir> - everything the script must leave alone when it stops.
state()  {
  branch "$1"; sha "$1"; git -C "$1" for-each-ref refs/heads; git -C "$1" status --porcelain
  git -C "$1" stash list
  ( cd "$1" && find . -type f ! -path './.git/*' -exec cksum {} + | sort -k3 )
}

# project <name> [default] - bare <name>.git, a <name>-seed clone that moves the remote, and <name>,
# the developer's checkout. Sets P, S and O.
project() {
  local def="${2:-main}"
  O="$TMPP/$1.git"; S="$TMPP/$1-seed"; P="$TMPP/$1"
  git init -q --bare "$O"; git -C "$O" symbolic-ref HEAD "refs/heads/$def"
  git init -q "$S"; git -C "$S" symbolic-ref HEAD "refs/heads/$def"
  commit "$S" README.md seed
  git -C "$S" remote add origin "$O"; git -C "$S" push -q origin "$def"
  git clone -q "$O" "$P"
}
# advance <file> - one new commit on the remote default branch.
advance() {
  local def; def="$(branch "$S")"
  commit "$S" "$1"; git -C "$S" push -q origin "$def"
}
# feature [name] - a pushed, clean feature branch in P.
feature() {
  local b="${1:-feat}"
  git -C "$P" checkout -q -b "$b"; commit "$P" "$b.txt"; git -C "$P" push -q -u origin "$b" 2>/dev/null
}
# stops <name> <exit> [args...] - the script exits <exit> and changes nothing.
stops() {
  local name="$1" want="$2" before; shift 2
  before="$(state "$P")"; run "$P" "$@"
  is "$name: exit $want" "$RC" "$want"
  is "$name: nothing changed" "$(state "$P")" "$before"
}

printf '\nAC1 clean feature branch\n'
project ac1; feature; advance a.txt; advance b.txt
run "$P"
is "exit 0" "$RC" 0
is "one result line" "$OUT" "Switched from feat to main and pulled (2 new commits)."
is "on main" "$(branch "$P")" main
is "main has the remote commits" "$(sha "$P")" "$(sha "$O" main)"
is "the feature branch is kept" "$(git -C "$P" rev-parse --verify -q feat >/dev/null && echo yes)" yes

project nolocal; feature; git -C "$P" branch -q -D main; advance a.txt
run "$P"
is "no local default: exit 0" "$RC" 0
is "no local default: line" "$OUT" "Switched from feat to main and pulled (0 new commits)."
is "no local default: created from origin" "$(sha "$P")" "$(sha "$O" main)"
is "no local default: tracks origin" "$(git -C "$P" config branch.main.remote)" origin

printf '\nAC2 on the default branch\n'
project ac2; advance a.txt
run "$P"
is "exit 0" "$RC" 0
is "pull only" "$OUT" "Pulled main (1 new commits)."
is "still main" "$(branch "$P")" main
is "up to date" "$(sha "$P")" "$(sha "$O" main)"
run "$P"
is "nothing new" "$OUT" "Pulled main (0 new commits)."

printf '\nAC6 master, and origin/HEAD\n'
project mst master; feature; advance a.txt
run "$P"
is "master: switched" "$OUT" "Switched from feat to master and pulled (1 new commits)."
project trunk trunk; feature; advance a.txt
run "$P"
is "origin/HEAD only: switched" "$OUT" "Switched from feat to trunk and pulled (1 new commits)."
is "origin/HEAD only: on trunk" "$(branch "$P")" trunk

printf '\nAC4 uncommitted changes\n'
project dirty; feature; put "$P" README.md edited; put "$P" new.txt
stops "dirty tree" 1
says "names the modified file" "$ERR" README.md
says "names the untracked file" "$ERR" new.txt
stops "dirty tree, flags do not help" 1 --leave-unpushed --local

printf '\nAC4 detached head and operations in progress\n'
project det; git -C "$P" checkout -q --detach
stops "detached" 1; says "says detached" "$ERR" detached

# conflict <name> - P on feat, with a commit that conflicts with branch `other`.
conflict() {
  project "$1"; git -C "$P" checkout -q -b other; commit "$P" c.txt other
  git -C "$P" checkout -q main; git -C "$P" checkout -q -b feat; commit "$P" c.txt feat
}
conflict mrg; git -C "$P" merge -q other >/dev/null 2>&1
stops "merge in progress" 1; says "says merge" "$ERR" merge
conflict reb; git -C "$P" rebase other >/dev/null 2>&1
stops "rebase in progress" 1; says "says rebase" "$ERR" rebase
conflict cp; git -C "$P" cherry-pick other >/dev/null 2>&1
stops "cherry-pick in progress" 1; says "says cherry-pick" "$ERR" cherry-pick
conflict rev; commit "$P" c.txt again; git -C "$P" revert --no-edit HEAD~1 >/dev/null 2>&1
stops "revert in progress" 1; says "says revert" "$ERR" revert
project bis; commit "$P" a.txt; git -C "$P" bisect start >/dev/null 2>&1
stops "bisect in progress" 1; says "says bisect" "$ERR" bisect

printf '\nAC4 unpushed commits\n'
project unp; git -C "$P" checkout -q -b feat; commit "$P" local.txt
stops "no upstream" 4
says "names the flag" "$ERR" --leave-unpushed
says "names the branch" "$ERR" feat
run "$P" --leave-unpushed
is "after a yes: exit 0" "$RC" 0
is "after a yes: on main" "$(branch "$P")" main
is "after a yes: the commit stays on feat" "$(git -C "$P" log -1 --format=%s feat)" local.txt
project unp2; feature; commit "$P" more.txt
stops "ahead of its upstream" 4
project ahead; commit "$P" local.txt
stops "default branch ahead, on it" 4
git -C "$P" checkout -q -b side
git -C "$P" push -q -u origin side 2>/dev/null; git -C "$P" checkout -q main
commit "$P" local2.txt; git -C "$P" checkout -q side
stops "default branch ahead, from another branch" 4
says "names the default branch" "$ERR" main

project both; git -C "$P" checkout -q -b feat; commit "$P" f.txt
git -C "$P" checkout -q main; commit "$P" m.txt; git -C "$P" checkout -q feat
stops "both branches have unpushed commits" 4
says "names the current branch" "$ERR" "feat has 1"
says "and the default branch in the same question" "$ERR" "main has 1"

printf '\nAC4 diverged default branch\n'
project div; commit "$P" local.txt; advance remote.txt
stops "diverged, on it" 1; says "says diverged" "$ERR" diverged
stops "diverged, with the flag" 1 --leave-unpushed

printf '\nAC4 no remote, failed fetch\n'
project norem; git -C "$P" checkout -q -b feat; git -C "$P" remote remove origin
stops "no remote" 4; says "names the flag" "$ERR" --local
run "$P" --local
is "no remote, after a yes: exit 0" "$RC" 0
is "no remote: on main" "$(branch "$P")" main
says "no remote: says not pulled" "$OUT" "not pulled"
git -C "$P" checkout -q feat; commit "$P" only.txt
stops "no remote, commits only on the branch" 4 --local
says "asks about them" "$ERR" --leave-unpushed
project off; feature; git -C "$P" remote set-url origin "$TMPP/missing.git"
stops "fetch fails" 4; says "says fetch" "$ERR" fetch
run "$P" --local
is "fetch fails, after a yes" "$(branch "$P")" main

printf '\nAC5 git refuses: nothing is overwritten or left half done\n'
project ign; commit "$P" local.cfg tracked; git -C "$P" push -q
git -C "$P" checkout -q -b feat; git -C "$P" rm -q local.cfg; git -C "$P" commit -qm drop
git -C "$P" push -q -u origin feat 2>/dev/null
echo local.cfg >> "$P/.git/info/exclude"; put "$P" local.cfg mine
stops "ignored file in the way of the checkout" 1
project ign2; feature; echo late.cfg >> "$P/.git/info/exclude"; put "$P" late.cfg mine; advance late.cfg
stops "ignored file in the way of the fast-forward" 1
project held; feature; git -C "$P" worktree add -q "$TMPP/held-main" main
stops "default branch held by a worktree" 1
says "says where" "$ERR" held-main
project nohist; feature; advance a.txt; git -C "$P" config merge.autoStash true
run "$P"
is "no stash is made" "$(git -C "$P" stash list)" ""
is "no merge commit" "$(git -C "$P" rev-list --merges --count HEAD)" 0
script="$(grep -v '^[[:space:]]*#' "$SYNC" 2>/dev/null)"
for w in 'git rebase' 'git reset' 'git stash' 'git pull' 'branch -d' 'branch -D' '--force'; do
  saysn "the script never runs '$w'" "$script" "$w"
done
says "the merge is fast-forward only" "$script" "--ff-only"

printf '\nAC3 worktree\n'
project wt; feature; git -C "$P" worktree add -q -b task "$TMPP/wt-task"
before="$(state "$P"; state "$TMPP/wt-task")"
run "$TMPP/wt-task"
is "exit 5" "$RC" 5
is "stdout is the main checkout" "$OUT" "$P"
is "nothing changed in either checkout" "$(state "$P"; state "$TMPP/wt-task")" "$before"
git init -q --bare "$TMPP/bare.git"
git -C "$P" push -q "$TMPP/bare.git" main
git -C "$TMPP/bare.git" worktree add -q -b task "$TMPP/bare-task" main
run "$TMPP/bare-task"
is "bare repository: no main checkout, go on" "$RC" 0
says "bare repository: says so" "$OUT" "no main checkout"

printf '\nrevising a spec keeps its branch (--keep-for)\n'
spec=.agents/artifacts/task_x/1_spec.md
project keep; git -C "$P" checkout -q -b feat; commit "$P" "$spec"; git -C "$P" push -q -u origin feat 2>/dev/null
before="$(state "$P")"; run "$P" --keep-for "$spec"
is "exit 0" "$RC" 0
says "says kept" "$OUT" "Kept feat"
is "nothing changed" "$(state "$P")" "$before"
run "$P/.agents" --keep-for artifacts/task_x/1_spec.md
says "relative to the current folder" "$OUT" "Kept feat"
run "$P" --keep-for "$P/$spec"
says "absolute path" "$OUT" "Kept feat"
run "$P" --keep-for .agents/artifacts/none/1_spec.md
is "a spec that does not exist: switches" "$(branch "$P")" main
project keep2; advance "$spec"; run "$P"; feature
run "$P" --keep-for "$spec"
is "a spec already on the default branch: switches" "$(branch "$P")" main

printf '\ninput files the default branch lacks (--need)\n'
intent=.agents/intents/intent_x.md
project need; git -C "$P" checkout -q -b feat; commit "$P" "$intent"; git -C "$P" push -q -u origin feat 2>/dev/null
stops "only on this branch" 1 --need "$intent"
says "names the file" "$ERR" intent_x.md
project need2; advance "$intent"; run "$P"; git -C "$P" checkout -q -b feat
commit "$P" "$intent" edited; git -C "$P" push -q -u origin feat 2>/dev/null
stops "changed on this branch" 1 --need "$intent"
project need3; advance "$intent"; run "$P"; feature
commit "$S" "$intent" newer; git -C "$S" push -q origin main
run "$P" --need "$intent"
is "a stale copy does not stop it" "$(branch "$P")" main
project need4; feature; advance "$intent"
run "$P" --need "$intent"
is "a file only on the default branch: switches" "$(branch "$P")" main
project need5; advance "$intent"; run "$P"; feature
run "$P/.agents" --need intents/intent_x.md
is "the same file on both: switches" "$(branch "$P")" main

printf '\ncalls and environment\n'
project args
run "$P" --nope; is "unknown argument" "$RC" 2
run "$P" --need; is "--need without a file" "$RC" 2
run "$P" --keep-for; is "--keep-for without a file" "$RC" 2
mkdir -p "$TMP/plain"; run "$TMP/plain"; is "not a work tree" "$RC" 3
git init -q "$TMPP/odd"; git -C "$TMPP/odd" symbolic-ref HEAD refs/heads/trunk; commit "$TMPP/odd" a.txt
run "$TMPP/odd"; is "no default branch" "$RC" 3
project env; feature; other="$TMPP/odd"
OUT="$(cd "$P" && GIT_DIR="$other/.git" GIT_WORK_TREE="$other" bash "$SYNC" 2>/dev/null)"
is "the caller's GIT_DIR is dropped" "$(branch "$P") $(branch "$other")" "main trunk"
project sub; git -C "$P" checkout -q -b feat; commit "$P" only/here.txt; git -C "$P" push -q -u origin feat 2>/dev/null
run "$P/only"
is "from a folder the default branch lacks" "$RC" 0

printf '\nreview: a failing hook does not turn a switch into "nothing changed"\n'
hook() { printf '#!/bin/sh\necho hook-broke >&2\nexit 1\n' > "$P/.git/hooks/post-checkout"; chmod +x "$P/.git/hooks/post-checkout"; }
project hk; feature; advance a.txt; hook
run "$P"
is "exit 0: the switch happened" "$RC" 0
is "says what happened" "$OUT" "Switched from feat to main and pulled (1 new commits)."
says "passes the hook's error on" "$ERR" hook-broke
saysn "never claims nothing changed" "$ERR" "nothing changed"
project hk2; feature; echo late.cfg >> "$P/.git/info/exclude"; put "$P" late.cfg mine; advance late.cfg; hook
stops "failed fast-forward, failing hook on the way back" 1
saysn "it did return" "$ERR" "could not return"

printf '\nreview: a cherry-pick or revert sequence after the conflict was committed\n'
# sequence <name> <cherry-pick|revert> - stop on a conflict, then commit the resolution by hand.
sequence() {
  project "$1"
  if [ "$2" = cherry-pick ]; then
    git -C "$P" checkout -q -b src; commit "$P" a.txt A; commit "$P" c.txt B; commit "$P" d.txt C
    git -C "$P" checkout -q main; git -C "$P" checkout -q -b feat; commit "$P" c.txt other
    git -C "$P" cherry-pick src~2 src~1 src >/dev/null 2>&1
  else
    git -C "$P" checkout -q -b feat; commit "$P" a.txt A; commit "$P" c.txt B; commit "$P" c.txt B2
    git -C "$P" revert --no-edit HEAD~1 HEAD~2 >/dev/null 2>&1
  fi
  put "$P" c.txt resolved; git -C "$P" add c.txt; git -C "$P" commit -qm resolved
}
for op in cherry-pick revert; do
  sequence "seq-$op" "$op"
  stops "$op sequence unfinished" 1 --leave-unpushed
  says "$op sequence: says in progress" "$ERR" "in progress"
done

printf '\nreview: --keep-for keeps the branch that holds the latest revision\n'
project rev1; advance "$spec"; run "$P"; git -C "$P" checkout -q -b feat
commit "$P" "$spec" v2; git -C "$P" push -q -u origin feat 2>/dev/null
run "$P" --keep-for "$spec"
says "unmerged revision of a merged spec: kept" "$OUT" "Kept feat"
is "still on feat" "$(branch "$P")" feat
project rev2; advance "$spec"; run "$P"; feature
commit "$S" "$spec" newer; git -C "$S" push -q origin main
run "$P" --keep-for "$spec"
is "a stale copy of the spec: switches" "$(branch "$P")" main

printf '\nreview: --keep-for in a worktree\n'
project kwt; git -C "$P" worktree add -q -b task "$TMPP/kwt-task"; commit "$TMPP/kwt-task" "$spec"
run "$TMPP/kwt-task" --keep-for "$spec"
is "own spec: exit 0, no question" "$RC" 0
says "own spec: kept" "$OUT" "Kept task"
put "$TMPP/kwt-task" .agents/artifacts/task_y/1_spec.md
run "$TMPP/kwt-task" --keep-for .agents/artifacts/task_y/1_spec.md
is "uncommitted own spec: kept" "$RC" 0
run "$TMPP/kwt-task" --keep-for README.md
is "a file the default branch has: still asks" "$RC" 5

printf '\nreview: an uncommitted spec on the default branch\n'
project kmain; put "$P" "$spec"
stops "asks about the uncommitted file" 1 --keep-for "$spec"
saysn "no 'Kept main'" "$OUT" "Kept"

printf '\nreview: submodules left behind by the switch\n'
project dep; dep="$O"; depseed="$S"
project host
git -C "$S" -c protocol.file.allow=always submodule add -q "$dep" lib 2>/dev/null
git -C "$S" commit -qm "add lib"; git -C "$S" push -q origin main
git -C "$P" pull -q; git -C "$P" -c protocol.file.allow=always submodule update -q --init
feature
commit "$depseed" n.txt; git -C "$depseed" push -q origin main
git -C "$S/lib" pull -q origin main; git -C "$S" commit -qam bump; git -C "$S" push -q origin main
run "$P"
is "exit 0" "$RC" 0
says "names the submodule" "$ERR" lib
says "says how to update it" "$ERR" "git submodule update"
project nosub; feature; advance a.txt; run "$P"
saysn "no submodule, no warning" "$ERR" submodule

printf '\nreview: ssh never prompts during the fetch\n'
mkdir -p "$TMPP/bin"
printf '#!/bin/sh\necho "$0 $*" >> "$SSH_LOG"\nexit 255\n' > "$TMPP/bin/ssh"
cp "$TMPP/bin/ssh" "$TMPP/bin/myssh"; chmod +x "$TMPP/bin/ssh" "$TMPP/bin/myssh"
export SSH_LOG="$TMPP/ssh.log"
# ssh_run <env assignment>... - run in P with the fake ssh first on PATH; the log holds its calls.
ssh_run() { : > "$SSH_LOG"; (cd "$P" && env PATH="$TMPP/bin:$PATH" "$@" bash "$SYNC" >/dev/null 2>&1); RC=$?; }
project sshp; git -C "$P" remote set-url origin ssh://example.invalid/x.git
ssh_run
is "failed fetch: needs a yes" "$RC" 4
says "batch mode" "$(cat "$SSH_LOG")" "BatchMode=yes"
ssh_run GIT_SSH_COMMAND="myssh -o Own=1"
says "the caller's GIT_SSH_COMMAND is used" "$(cat "$SSH_LOG")" "myssh -o Own=1"
saysn "and is not changed" "$(cat "$SSH_LOG")" "BatchMode"
git -C "$P" config core.sshCommand "myssh -o Cfg=1"
ssh_run
says "core.sshCommand is used" "$(cat "$SSH_LOG")" "myssh -o Cfg=1"
git -C "$P" config --unset core.sshCommand
ssh_run GIT_SSH="$TMPP/bin/myssh"
says "GIT_SSH is used" "$(cat "$SSH_LOG")" "/myssh"

printf '\nAC7 AC8 wiring\n'
says "bundle row" "$(cat "$REPO/core/install-manifest.txt")" "core/scripts/sync-default-branch.sh"
is "executable" "$([ -x "$SYNC" ] && echo yes)" yes
agent="$(cat "$REPO/core/skills/agent-workflow/SKILL.md")"
says "agent-workflow: the section" "$agent" "## Start from the default branch"
says "agent-workflow: the call" "$agent" "core/scripts/sync-default-branch.sh"
says "agent-workflow: the worktree question" "$agent" \
  "This session is in a worktree. Switch to the main checkout and activate the default branch?"
says "intent-workflow: points to it" "$(cat "$REPO/core/skills/intent-workflow/SKILL.md")" \
  "Start from the default branch"
body() { awk 'NR == 1 && /^---$/ {f=1; next} f && /^---$/ {f=0; next} !f' "$1"; }
line() { grep -n -m1 -- "$2" "$1" | cut -d: -f1; }
entry() {
  case "$1" in
    claude)   echo "$REPO/adapters/claude-code/.claude/commands/monorepo-harness-$2.md" ;;
    opencode) echo "$REPO/adapters/opencode/.opencode/commands/monorepo-harness-$2.md" ;;
    codex)    echo "$REPO/adapters/codex/.agents/skills/monorepo-harness-$2/SKILL.md" ;;
  esac
}
for a in claude opencode codex; do
  for c in spec intent; do
    f="$(entry "$a" "$c")"
    says "$a $c: calls the script" "$(cat "$f")" "core/scripts/sync-default-branch.sh"
    is "$a $c: same body as claude" "$(body "$f")" "$(body "$(entry claude "$c")")"
  done
  f="$(entry "$a" spec)"
  s="$(line "$f" 'sync-default-branch.sh')"; k="$(line "$f" 'checklist-reminder.sh')"
  is "$a spec: before the checklist writes" "$([ "${s:-999}" -lt "${k:-0}" ] && echo yes)" yes
  says "$a intent: not with --pr" "$(cat "$(entry "$a" intent)")" "without \`--pr\`"
  for c in plan build intent-dispatch; do
    saysn "$a $c: unchanged" "$(cat "$(entry "$a" "$c")")" "sync-default-branch"
  done
done
says "PORTABILITY row" "$(cat "$REPO/PORTABILITY.md")" "core/scripts/sync-default-branch.sh"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
