#!/usr/bin/env bash
#
# reconcile-review-md.sh - bring the root REVIEW.md up to date after a harness update (issue #133).
#
# The installer writes REVIEW.md once, from core/root-REVIEW.md, with a provenance marker on line 1.
# This script is the update-time owner of that file. It compares the template the marker names with
# the template of the bundle it runs from.
#
# Usage (run from the TARGET repo root, after the bundle sync; no arguments):
#   bash .agents/monorepo-agents-harness/core/scripts/reconcile-review-md.sh
#
# Prints one line, "reconcile-review-md: <status> ...":
#   current    the marker is not older than the installed version
#   stamped    only line 1 changed: the template is the same, or your file already has the new text
#   proposed   REVIEW.md.harness-proposed was written; REVIEW.md is untouched until a human decides.
#              conflicts=N above 0 means the proposal holds conflict markers to resolve first.
#   unmarked   no marker on line 1: your own file, left alone
#   symlink    REVIEW.md is a link, left alone
#
# Exit codes: 0 = one of the statuses above, 1 = a template could not be read or a write failed
# (REVIEW.md untouched), 2 = usage error. HARNESS_UPSTREAM overrides where old tags are read from.
# No file of yours is deleted: a proposal that gets replaced is moved to .agents/.harness-trash/.
# Scratch files live in a temporary folder outside the project. Dependencies: git + coreutils.
set -u
export LC_ALL=C   # REVIEW.md is bytes here: in a UTF-8 locale the BSD tools stop at an invalid one

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
. "$SCRIPT_DIR/harness-common.sh"

case "${1:-}" in
  '') ;;
  -h|--help) awk 'NR > 2 { if (!/^#/) exit; print }' "$0"; exit 0 ;;
  *) echo "reconcile-review-md: unknown argument: $1" >&2; exit 2 ;;
esac

BUNDLE="$(cd "$SCRIPT_DIR/../.." && pwd -P)"
ROOT="$(harness_root)"
REVIEW="$ROOT/REVIEW.md"
PROPOSAL="$REVIEW.harness-proposed"
TEMPLATE="$BUNDLE/core/root-REVIEW.md"
UPSTREAM="${HARNESS_UPSTREAM:-https://github.com/atayahmet/monorepo-agents-harness}"
VERSION="$(tr -d '[:space:]' <"$BUNDLE/VERSION" 2>/dev/null || true)"

say()  { echo "reconcile-review-md: $1"; }
die()  { echo "reconcile-review-md: $1" >&2; exit 1; }
marker_line() { printf '<!-- monorepo-agents-harness: root-REVIEW.md v%s -->' "$VERSION"; }
review_hint="review: git diff --no-index REVIEW.md REVIEW.md.harness-proposed"

[ -f "$TEMPLATE" ] || die "no template at $TEMPLATE"
[ -n "$VERSION" ] || die "no VERSION in $BUNDLE"

if [ -L "$REVIEW" ]; then
  say "symlink — REVIEW.md is a link; update its target yourself"
  exit 0
fi

framework() { harness_framework "$BUNDLE/core/scripts/detect-monorepo-framework.sh"; }

# The scratch folder is outside the project: the clone of an old tag is a git repository, and one left
# inside the project would be committed as an embedded repository.
WORK="$(mktemp -d "${TMPDIR:-/tmp}/harness-review-md.XXXXXX")" || die "could not create a temporary folder"
trap 'rm -rf "$WORK"' EXIT

TRASH=""
moved=""
# set_proposal_aside — move the current proposal (a file or a link) to the trash, never write through it.
set_proposal_aside() {
  [ -e "$PROPOSAL" ] || [ -L "$PROPOSAL" ] || return 0
  TRASH="$(harness_trash_dir "$ROOT")" || die "could not create a folder under .agents/.harness-trash"
  mv "$PROPOSAL" "$TRASH/REVIEW.md.harness-proposed" || die "could not move the earlier proposal aside"
  moved=" (the earlier proposal is in ${TRASH#"$ROOT"/})"
}

# write_proposal <file> — an identical proposal stays; any other one may hold hand edits.
write_proposal() {
  [ ! -L "$PROPOSAL" ] && cmp -s "$1" "$PROPOSAL" && return 0
  set_proposal_aside
  cp "$1" "$PROPOSAL" || die "could not write $PROPOSAL"
}

if [ ! -e "$REVIEW" ]; then
  { marker_line; printf '\n\n'
    harness_resolve_placeholders "$TEMPLATE" "$(harness_project_name "$ROOT")" "$(framework)"
  } >"$WORK/proposed.md" || die "could not read the template"
  write_proposal "$WORK/proposed.md"
  say "proposed (no REVIEW.md) conflicts=0 — see REVIEW.md.harness-proposed$moved"
  exit 0
fi

OLD_VERSION="$(harness_marker_version "$REVIEW" root-REVIEW.md)"
if [ -z "$OLD_VERSION" ]; then
  say "unmarked — no provenance marker on line 1; your REVIEW.md is left alone"
  exit 0
fi
if ! harness_semver_is_older "$OLD_VERSION" "$VERSION"; then
  say "current (v$OLD_VERSION)"
  exit 0
fi

# stamp — move the marker and keep every byte after line 1. A leftover proposal is out of date then.
stamp() {
  { head -n 1 "$REVIEW" | sed "s|root-REVIEW\\.md v[^ ]*|root-REVIEW.md v$VERSION|"
    tail -n +2 "$REVIEW"
  } >"$WORK/stamped" || die "could not prepare the new REVIEW.md"
  cat "$WORK/stamped" >"$REVIEW" || die "could not write REVIEW.md"
  set_proposal_aside
  say "stamped v$OLD_VERSION -> v$VERSION (only line 1 changed)$moved"
  exit 0
}

# The project's text without the marker and its blank line, in LF so the line endings never conflict.
crlf=0; grep -q "$(printf '\r')" "$REVIEW" && crlf=1
tail -n +2 "$REVIEW" >"$WORK/ours.raw" && tr -d '\r' <"$WORK/ours.raw" >"$WORK/ours.md" || die "could not read REVIEW.md"
gap=0
if [ -z "$(head -n 1 "$WORK/ours.md")" ]; then
  gap=1
  tail -n +2 "$WORK/ours.md" >"$WORK/ours.trimmed" && mv "$WORK/ours.trimmed" "$WORK/ours.md"
fi

NAME="$(sed -n 's|^# \(.*\) — Review Policy[[:space:]]*$|\1|p' "$WORK/ours.md" | head -n1)"
[ -n "$NAME" ] || NAME="$(harness_project_name "$ROOT")"
FRAMEWORK="$(framework)"
# Every step here must stop on failure: an empty template would read as "nothing to merge".
tr -d '\r' <"$TEMPLATE" >"$WORK/theirs.raw" || die "could not read the template"
harness_resolve_placeholders "$WORK/theirs.raw" "$NAME" "$FRAMEWORK" >"$WORK/theirs.md" || die "could not read the template"

# Already the new text: no old template is needed.
cmp -s "$WORK/ours.md" "$WORK/theirs.md" && stamp

git clone -q --depth 1 --branch "v$OLD_VERSION" "$UPSTREAM" "$WORK/base" >/dev/null 2>&1 \
  && [ -f "$WORK/base/core/root-REVIEW.md" ] \
  || die "could not read the template of v$OLD_VERSION from $UPSTREAM — REVIEW.md is untouched; run this again with access to that tag"

tr -d '\r' <"$WORK/base/core/root-REVIEW.md" >"$WORK/base.raw" || die "could not read the template of v$OLD_VERSION"
cmp -s "$WORK/base.raw" "$WORK/theirs.raw" && stamp

harness_resolve_placeholders "$WORK/base.raw" "$NAME" "$FRAMEWORK" >"$WORK/base.md" || die "could not prepare the old template"
git merge-file -p --diff3 \
  -L "your REVIEW.md" -L "harness template v$OLD_VERSION" -L "harness template v$VERSION" \
  "$WORK/ours.md" "$WORK/base.md" "$WORK/theirs.md" >"$WORK/merged.md"
conflicts=$?   # merge-file exits with the number of conflicts; 255 is a real failure
[ "$conflicts" -lt 128 ] || die "git merge-file failed"
[ "$conflicts" -eq 0 ] && cmp -s "$WORK/merged.md" "$WORK/ours.md" && stamp

{ marker_line; printf '\n'
  [ "$gap" -eq 0 ] || printf '\n'
  cat "$WORK/merged.md"
} >"$WORK/proposed.md" || die "could not prepare the proposal"
if [ "$crlf" -eq 1 ]; then
  awk '{ printf "%s\r\n", $0 }' "$WORK/proposed.md" >"$WORK/proposed.crlf" && mv "$WORK/proposed.crlf" "$WORK/proposed.md" \
    || die "could not prepare the proposal"
fi
write_proposal "$WORK/proposed.md"
say "proposed v$OLD_VERSION -> v$VERSION conflicts=$conflicts — $review_hint$moved"
