#!/usr/bin/env bash
# Tests for core/scripts/reconcile-review-md.sh and the REVIEW.md part of audit-install.sh
# (issue #133). The upstream is a local repository with tags, so no network is used.
#
# Repo-local on purpose: NOT listed in core/install-manifest.txt, so it never reaches a consumer.
# Run it from anywhere:  bash tests/reconcile-review-md.test.sh

set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/harness-review-md.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
export GIT_CEILING_DIRECTORIES="$TMP"
cd "$TMP" || exit 1

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL %s\n     %s\n' "$1" "$2"; }
says()  { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1" "expected output to mention '$3', got: $2" ;; esac; }
saysn() { case "$2" in *"$3"*) bad "$1" "expected output NOT to mention '$3', got: $2" ;; *) ok "$1" ;; esac; }
is()    { [ "$2" = "$3" ] && ok "$1" || bad "$1" "expected '$3', got '$2'"; }

OLD=0.4.0-rc.1
NOW=0.4.0-rc.9
UP="$TMP/upstream"
FIX="$TMP/consumer"
BUNDLE="$FIX/.agents/monorepo-agents-harness"

# template <rule one> <rule two> — a small REVIEW.md template with two separate regions.
template() {
  printf '# {{PROJECT_NAME}} — Review Policy\n\n## Passes\n\n%s\n\n## Thresholds\n\n- one\n- two\n- three\n\n## Exclusions\n\n%s\n' "$1" "$2"
}

# The upstream: tag v$OLD carries the old template.
mkdir -p "$UP/core"
( cd "$UP" && git init -q . && git config user.email t@example.com && git config user.name test \
  && template "Check bugs." "Skip lockfiles." > core/root-REVIEW.md \
  && git add -A && git commit -qm old && git tag "v$OLD" )
export HARNESS_UPSTREAM="$UP"

# new_fixture <rule one> <rule two> — a consumer whose installed bundle ($NOW) ships that template.
new_fixture() {
  rm -rf "$FIX"; mkdir -p "$BUNDLE"
  ( cd "$FIX" && git init -q . )
  cp -R "$REPO/core" "$BUNDLE/core"
  printf '%s\n' "$NOW" > "$BUNDLE/VERSION"
  template "$1" "$2" > "$BUNDLE/core/root-REVIEW.md"
}
same_template()    { new_fixture "Check bugs." "Skip lockfiles."; }
changed_template() { new_fixture "Check bugs and security." "Skip lockfiles."; }

# review <marker version, or -> <rule one> <rule two> — the project's REVIEW.md.
review() {
  { [ "$1" = - ] || printf '<!-- monorepo-agents-harness: root-REVIEW.md v%s -->\n\n' "$1"
    template "$2" "$3" | LC_ALL=C sed 's/{{PROJECT_NAME}}/demo/'; } > "$FIX/REVIEW.md"
}
run()   { ( cd "$FIX" && bash .agents/monorepo-agents-harness/core/scripts/reconcile-review-md.sh "$@" 2>&1 ); }
sum()   { cksum < "$1"; }
line1() { head -n1 "$FIX/REVIEW.md" | tr -d '\r'; }
body()  { tail -n +2 "$1" | cksum; }
stamp_of() { printf '<!-- monorepo-agents-harness: root-REVIEW.md v%s -->' "$1"; }
PROP="$FIX/REVIEW.md.harness-proposed"
no_proposal() { [ -e "$PROP" ] && bad "$1: no proposal" "written" || ok "$1: no proposal"; }

echo "reconcile-review-md.sh"

same_template; review "$NOW" "Check bugs." "Skip lockfiles."; before="$(sum "$FIX/REVIEW.md")"
out="$(run)"; rc=$?
is "current: exit 0" "$rc" 0; says "current: says current" "$out" "reconcile-review-md: current"
is "current: file untouched" "$(sum "$FIX/REVIEW.md")" "$before"

same_template; review 0.4.0 "Check bugs." "Skip lockfiles."
out="$(run)"
says "newer marker: never moved back" "$out" "reconcile-review-md: current"
is "newer marker: line 1 kept" "$(line1)" "$(stamp_of 0.4.0)"

same_template; review "$OLD" "Check bugs." "Skip lockfiles and our fixtures."
rest="$(body "$FIX/REVIEW.md")"
out="$(run)"; rc=$?
is "same template: exit 0" "$rc" 0; says "same template: says stamped" "$out" "reconcile-review-md: stamped"
is "same template: marker advanced" "$(line1)" "$(stamp_of "$NOW")"
is "same template: no other byte changed" "$(body "$FIX/REVIEW.md")" "$rest"
no_proposal "same template"

same_template; review "$OLD" "Check bugs." "Skip lockfiles."; printf 'stale\n' > "$PROP"
out="$(run)"
[ -e "$PROP" ] && bad "stamp: a stale proposal is moved aside" "still there" || ok "stamp: a stale proposal is moved aside"
find "$FIX/.agents/.harness-trash" -type f -name 'REVIEW.md.harness-proposed' 2>/dev/null | grep -q . \
  && ok "stamp: the stale proposal is in the trash" || bad "stamp: the stale proposal is in the trash" "$out"

changed_template; review "$OLD" "Check bugs." "Skip lockfiles and our fixtures."; before="$(sum "$FIX/REVIEW.md")"
out="$(run)"; rc=$?
is "changed template: exit 0" "$rc" 0; says "changed template: says proposed" "$out" "reconcile-review-md: proposed"
says "changed template: no conflict" "$out" "conflicts=0"
is "changed template: REVIEW.md untouched" "$(sum "$FIX/REVIEW.md")" "$before"
prop="$(cat "$PROP" 2>/dev/null)"
is "changed template: proposal carries the new marker" "$(head -n1 "$PROP" 2>/dev/null)" "$(stamp_of "$NOW")"
says "changed template: proposal has the upstream change" "$prop" "Check bugs and security."
says "changed template: proposal keeps the project change" "$prop" "our fixtures"
says "changed template: project name resolved" "$prop" "# demo — Review Policy"
saysn "changed template: no placeholder leaks" "$prop" "{{PROJECT_NAME}}"

changed_template; review "$OLD" "Check bugs and security." "Skip lockfiles and our fixtures."
out="$(run)"
says "already applied by hand: stamped" "$out" "reconcile-review-md: stamped"
no_proposal "already applied by hand"

changed_template; review "$OLD" "Check only our things." "Skip lockfiles."; before="$(sum "$FIX/REVIEW.md")"
out="$(run)"; rc=$?
is "conflict: exit 0" "$rc" 0; says "conflict: counted" "$out" "conflicts=1"
says "conflict: proposal shows both sides" "$(cat "$PROP" 2>/dev/null)" "<<<<<<< "
is "conflict: REVIEW.md untouched" "$(sum "$FIX/REVIEW.md")" "$before"

changed_template; review 0.4.0-rc.5 "Check bugs." "Skip lockfiles."; before="$(sum "$FIX/REVIEW.md")"
out="$(run)"; rc=$?
is "missing base tag: exit 1" "$rc" 1; says "missing base tag: names the tag" "$out" "v0.4.0-rc.5"
is "missing base tag: REVIEW.md untouched" "$(sum "$FIX/REVIEW.md")" "$before"
no_proposal "missing base tag"

# No upstream at all: content that already equals the new template needs no base.
changed_template; review "$OLD" "Check bugs and security." "Skip lockfiles."
out="$(HARNESS_UPSTREAM="$TMP/nowhere" run)"
says "offline, content current: stamped" "$out" "reconcile-review-md: stamped"

changed_template; review - "Our own rules." "Our own list."; before="$(sum "$FIX/REVIEW.md")"
out="$(run)"; rc=$?
is "unmarked: exit 0" "$rc" 0; says "unmarked: says unmarked" "$out" "reconcile-review-md: unmarked"
is "unmarked: file untouched" "$(sum "$FIX/REVIEW.md")" "$before"
no_proposal "unmarked"

changed_template; review "$OLD" "Check bugs." "Skip lockfiles."
mv "$FIX/REVIEW.md" "$FIX/policy.md"; ln -s policy.md "$FIX/REVIEW.md"; before="$(sum "$FIX/policy.md")"
out="$(run)"
says "symlink: says symlink" "$out" "reconcile-review-md: symlink"
is "symlink: target untouched" "$(sum "$FIX/policy.md")" "$before"
[ -L "$FIX/REVIEW.md" ] && ok "symlink: still a link" || bad "symlink: still a link" "replaced"

changed_template; printf '{"name":"acme"}\n' > "$FIX/package.json"
out="$(run)"
says "no REVIEW.md: proposed" "$out" "reconcile-review-md: proposed"
[ -e "$FIX/REVIEW.md" ] && bad "no REVIEW.md: not created without approval" "created" || ok "no REVIEW.md: not created without approval"
says "no REVIEW.md: proposal is the new template" "$(cat "$PROP" 2>/dev/null)" "# acme — Review Policy"

same_template; review "$OLD" "Check bugs." "Skip lockfiles."
awk '{ printf "%s\r\n", $0 }' "$FIX/REVIEW.md" > "$TMP/crlf" && cp "$TMP/crlf" "$FIX/REVIEW.md"
rest="$(body "$FIX/REVIEW.md")"
out="$(run)"
says "CRLF same template: stamped" "$out" "reconcile-review-md: stamped"
is "CRLF same template: bytes after line 1 kept" "$(body "$FIX/REVIEW.md")" "$rest"
head -n1 "$FIX/REVIEW.md" | grep -q "$(printf '\r')$" && ok "CRLF: line 1 stays CRLF" || bad "CRLF: line 1 stays CRLF" "lost"

changed_template; review "$OLD" "Check bugs." "Skip lockfiles and our fixtures."
awk '{ printf "%s\r\n", $0 }' "$FIX/REVIEW.md" > "$TMP/crlf" && cp "$TMP/crlf" "$FIX/REVIEW.md"
out="$(run)"
says "CRLF changed template: no false conflict" "$out" "conflicts=0"
is "CRLF changed template: proposal is all CRLF" "$(grep -vc "$(printf '\r')$" "$PROP" 2>/dev/null)" 0

same_template; out="$(run --nonsense)"; rc=$?
is "unknown argument: exit 2" "$rc" 2

echo "review findings: names, proposals, scratch files"

# The project name goes into a sed replacement: it must arrive as text.
for name in 'Web | API' 'R&D' 'back\slash'; do
  got="$(printf '# {{PROJECT_NAME}} ({{MONOREPO_FRAMEWORK}})\n' > "$TMP/t.md"
         . "$REPO/core/scripts/harness-common.sh"; harness_resolve_placeholders "$TMP/t.md" "$name" turbo 2>&1)"
  is "placeholder value stays literal: $name" "$got" "# $name (turbo)"
done

# review_named <H1 name> — an old REVIEW.md of the changed-template case with that H1.
review_named() {
  { printf '<!-- monorepo-agents-harness: root-REVIEW.md v%s -->\n\n' "$OLD"
    template "Check bugs." "Skip lockfiles." | NAME_="$1" awk '/{{PROJECT_NAME}}/ { print "# " ENVIRON["NAME_"] " — Review Policy"; next } { print }'
  } > "$FIX/REVIEW.md"
}
changed_template; review_named 'Web | API'
out="$(run)"
says "pipe in the name: proposed, not stamped" "$out" "reconcile-review-md: proposed"
says "pipe in the name: upstream change kept" "$(cat "$PROP" 2>/dev/null)" "Check bugs and security."
says "pipe in the name: H1 kept" "$(cat "$PROP" 2>/dev/null)" "# Web | API — Review Policy"
saysn "pipe in the name: no sed error" "$out" "sed:"

changed_template; review_named 'x|g;w written-by-name'
out="$(run)"
is "a name never runs as a sed command" "$(ls "$FIX" | grep -c written-by-name)" 0

changed_template; review "$OLD" "Check bugs." "Skip lockfiles."; chmod 000 "$BUNDLE/core/root-REVIEW.md"
if [ -r "$BUNDLE/core/root-REVIEW.md" ]; then ok "unreadable template: skipped (running as root)"
else
  before="$(sum "$FIX/REVIEW.md")"; out="$(run)"; rc=$?
  is "unreadable template: exit 1" "$rc" 1
  is "unreadable template: REVIEW.md untouched" "$(sum "$FIX/REVIEW.md")" "$before"
fi
chmod 644 "$BUNDLE/core/root-REVIEW.md"

changed_template; review "$OLD" "Check bugs." "$(printf 'Skip caf\351 files.')"
is "non-UTF-8 byte: the fixture has the line" "$(LC_ALL=C grep -c "$(printf 'caf\351 files')" "$FIX/REVIEW.md")" 1
out="$(LC_ALL=en_US.UTF-8 run)"
says "non-UTF-8 byte: proposed" "$out" "reconcile-review-md: proposed"
is "non-UTF-8 byte: the line survives" "$(LC_ALL=C grep -c "$(printf 'caf\351 files')" "$PROP" 2>/dev/null)" 1

in_trash() { find "$FIX/.agents/.harness-trash" -type f -exec grep -l "$1" {} + 2>/dev/null | wc -l | tr -d ' '; }
changed_template; review "$OLD" "Check bugs." "Skip lockfiles."; run >/dev/null
out="$(run)"
is "same proposal again: nothing moved aside" "$(find "$FIX/.agents/.harness-trash" -type f 2>/dev/null | wc -l | tr -d ' ')" 0
echo "MY HAND EDIT" >> "$PROP"
out="$(run)"
is "edited proposal: kept in the trash" "$(in_trash 'MY HAND EDIT')" 1
says "edited proposal: the run says so" "$out" "earlier proposal"
saysn "edited proposal: the new one is fresh" "$(cat "$PROP")" "MY HAND EDIT"

for case_ in changed missing; do
  changed_template; [ "$case_" = missing ] || review "$OLD" "Check bugs." "Skip lockfiles."
  echo untouched > "$TMP/victim"; ln -s "$TMP/victim" "$PROP"
  run >/dev/null
  is "linked proposal ($case_): target untouched" "$(cat "$TMP/victim")" untouched
  [ ! -L "$PROP" ] && [ -f "$PROP" ] && ok "linked proposal ($case_): replaced by a file" || bad "linked proposal ($case_): replaced by a file" "still a link"
done

changed_template; review "$OLD" "Check bugs." "Skip lockfiles."; run >/dev/null
is "no nested git repository is left in the project" "$(find "$FIX" -mindepth 2 -name .git | wc -l | tr -d ' ')" 0

out="$(run --help)"
says "help: shows the usage" "$out" "Usage"
saysn "help: prints the header only" "$out" "set -u"

# The apply lines of harness-update step 9.2 (an agent copies them).
apply_block() {
  awk '/^9\.2\. / { s = 1 } /^9\.5\. / { s = 0 }
       s && /^ *```bash$/ { t = 1; n++; next } t && /^ *```$/ { t = 0; next } t && n == 2 { sub(/^ +/, ""); print }' \
    "$REPO/core/skills/harness-update/SKILL.md"
}
[ -n "$(apply_block)" ] && ok "step 9.2 has an apply block" || bad "step 9.2 has an apply block" "none"
for tracked in no yes; do
  changed_template; review "$OLD" "Check bugs." "Skip lockfiles."
  [ "$tracked" = no ] || ( cd "$FIX" && git add REVIEW.md )
  run >/dev/null
  ( cd "$FIX" && bash -c "$(apply_block)" ) >/dev/null 2>&1
  says "apply (tracked=$tracked): the proposal is live" "$(cat "$FIX/REVIEW.md")" "Check bugs and security."
  if [ "$tracked" = no ]; then
    says "apply: an untracked REVIEW.md is backed up" "$(cat "$FIX/REVIEW.md.harness-backup" 2>/dev/null)" "v$OLD"
  else
    [ -e "$FIX/REVIEW.md.harness-backup" ] && bad "apply: a tracked REVIEW.md needs no backup" "written" || ok "apply: a tracked REVIEW.md needs no backup"
  fi
done

echo "audit-install.sh and REVIEW.md"
audit() { ( cd "$FIX" && bash .agents/monorepo-agents-harness/core/scripts/audit-install.sh 2>&1 ); }
gaps()     { audit | grep '^  - REVIEW\.md' ; }
warnings() { audit | grep '^audit-install: warning: REVIEW\.md' ; }

same_template; review "$OLD" "Check bugs." "Skip lockfiles."
says "stale marker: a gap" "$(gaps)" "provenance marker v$OLD is older"
says "stale marker: the gap names the command" "$(gaps)" "reconcile-review-md.sh"
run >/dev/null
is "after the stamp: no REVIEW.md gap" "$(gaps)" ""

same_template; review - "Our own rules." "Our own list."
is "unmarked: no gap" "$(gaps)" ""
says "unmarked: a warning" "$(warnings)" "no provenance marker"

changed_template
says "missing: a gap" "$(gaps)" "missing at repo root"
run >/dev/null
is "missing with a proposal: no gap" "$(gaps)" ""

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
