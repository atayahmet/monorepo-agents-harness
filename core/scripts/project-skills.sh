#!/usr/bin/env bash
# project-skills — which project skills `security-review` (issue #121) and `pr-review` (issue #122) apply
# as extra passes. Agent-agnostic.
#
# Usage (run from inside the project's git work tree):
#   project-skills.sh <security|review> <base-ref> [<head-ref>]     (<head-ref> defaults to HEAD)
#
# Skills are listed and read from the merge base of the two refs, never from the work tree: the diff
# under review must not be able to instruct its own reviewer. Candidates are <folder>/<name>/SKILL.md
# in .agents/skills, .claude/skills, .codex/skills, .opencode/skill and .opencode/skills, plus the
# `skill` components of .agents/.harness-map.json. The harness's own skills are never listed.
#
# A candidate matches on its frontmatter only (whole words, any case). In the description, a sentence
# with not, never, no, cannot or n't does not count.
#   security  name         security, owasp, vulnerability, vulnerabilities, threat model, secret scan
#             description  security review/audit/check/checklist/scan, threat model,
#                          vulnerability scan, secret scan or owasp
#   review    name or      code review, pr review, pull request review, diff review;
#             description  review/reviewing [a|an|the|your] code, diff, pull request or PR;
#                          coding conventions, code conventions, coding standards, code style,
#                          style guide, review checklist
#
# Output:
#   base: <sha>
#   skill: <name> | <path> | matched=name|description | folder=unchanged|changed   (one per match)
#   Extra <kind> skills: <names>      or      Extra <kind> skills: none found
# `folder=changed` means the work tree differs from the base there, so nothing in it may be run.
#
# The script never writes anything. Exit codes: 0 = decided, 2 = usage error.
set -uo pipefail
unset CDPATH

usage() { sed -n '2,29p' "$0"; }
die_usage() { echo "project-skills: $*" >&2; exit 2; }

FOLDERS='.agents/skills .claude/skills .codex/skills .opencode/skill .opencode/skills'
MAP=.agents/.harness-map.json
BUNDLE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"

# norm <path> - the repo-relative path without . and .. parts; fails when it leaves the repository.
norm() {
  local part out="" IFS=/
  case "$1" in /*) return 1 ;; esac
  set -f
  for part in $1; do
    case "$part" in
      ''|.) ;;
      ..) [ -n "$out" ] || return 1
          case "$out" in */*) out="${out%/*}" ;; *) out="" ;; esac ;;
      *) out="${out:+$out/}$part" ;;
    esac
  done
  set +f
  printf '%s' "$out"
}

# entry <path> - the base commit's tree line for a path ("<mode> <type> <sha>\t<path>"), or nothing.
entry() { git --literal-pathspecs ls-tree "$MB" -- "$1" 2>/dev/null; }

# resolve <path> - the real path inside the base commit, following links that stay in the repository.
resolve() {
  local path prefix rest part line sha target hops=0
  path="$(norm "$1")" || return 1
  while :; do
    prefix=""; rest="$path"
    while [ -n "$rest" ]; do
      part="${rest%%/*}"
      case "$rest" in */*) rest="${rest#*/}" ;; *) rest="" ;; esac
      prefix="${prefix:+$prefix/}$part"
      line="$(entry "$prefix")"
      [ -n "$line" ] || return 1
      case "$line" in
        120000\ *)
          hops=$((hops+1)); [ "$hops" -le 10 ] || return 1
          sha="${line#* blob }"; sha="${sha%%[!0-9a-f]*}"
          target="$(git cat-file blob "$sha")" || return 1
          case "$target" in /*) return 1 ;; esac
          case "$prefix" in */*) target="${prefix%/*}/$target" ;; esac
          path="$(norm "$target${rest:+/$rest}")" || return 1
          continue 2 ;;
      esac
    done
    printf '%s' "$path"
    return 0
  done
}

# harness_copy <folder-name> <blob> - true for a skill the harness put there as a file: an entry point
# (monorepo-harness-*, monorepo-self-improve) or an unchanged copy of a bundle skill. A project skill
# may reuse a bundle skill's name. Linked bundle skills are caught by their path.
harness_copy() {
  case "$1" in monorepo-harness-*|monorepo-self-improve) return 0 ;; esac
  [ -f "$BUNDLE/core/skills/$1/SKILL.md" ] || return 1
  [ "$(git hash-object "$BUNDLE/core/skills/$1/SKILL.md")" = "$2" ]
}

# match_frontmatter - read a SKILL.md on stdin; print "<field>\t<name>" when it is a skill of $KIND.
match_frontmatter() {
  LC_ALL=C awk -v kind="$KIND" '
    function clean(s) {
      gsub(/\t/, " ", s); sub(/^ +/, "", s); sub(/ +$/, "", s)
      if (s ~ /^".*"$/ || s ~ /^\047.*\047$/) s = substr(s, 2, length(s) - 2)
      return s
    }
    function words(s) { s = tolower(s); gsub(/[^a-z0-9]+/, " ", s); return " " s " " }
    function review_phrase(w) {
      return w ~ / (code|pr|pull request|diff) reviews? / \
        || w ~ / review(s|ing)? ((a|an|the|your) )?(code|diffs?|pull requests?|prs?) / \
        || w ~ / (coding conventions|code conventions|coding standards|code style|style guide|review checklist) /
    }
    function security_phrase(w) {
      return w ~ / security (reviews?|audits?|checks?|checklists?|scans?|scanning) / \
        || w ~ / (threat model(s|ing|ling)?|vulnerability scan(s|ning)?|secrets? scan(s|ning)?|owasp) /
    }
    function by_name(s) {
      if (kind == "review") return review_phrase(words(s))
      return words(s) ~ / (security|owasp|vulnerability|vulnerabilities|threat model(s|ing|ling)?|secrets? scan(s|ning)?) /
    }
    function by_description(s,    n, i, part, w) {
      gsub(/[Ee]\.g\.|[Ii]\.e\./, " ", s)
      gsub(/[.!?;]+( |$)/, "\n", s)
      n = split(s, part, "\n")
      for (i = 1; i <= n; i++) {
        if (tolower(part[i]) ~ /n\047t|n’t/) continue
        w = words(part[i])
        if (w ~ / (not|never|no|cannot) /) continue
        if (kind == "review" ? review_phrase(w) : security_phrase(w)) return 1
      }
      return 0
    }
    NR == 1 { sub(/^\357\273\277/, "") }
    { sub(/\r$/, "") }
    NR == 1 { if ($0 !~ /^---[ \t]*$/) exit; next }
    /^---[ \t]*$/ { closed = 1; exit }
    /^[A-Za-z0-9_-]+:([ \t]|$)/ {
      key = $0; sub(/:.*/, "", key)
      value = $0; sub(/^[A-Za-z0-9_-]+:[ \t]*/, "", value)
      if (value ~ /^[|>][0-9+-]*[ \t]*$/) value = ""
      if (key == "name") name = value
      if (key == "description") description = value
      next
    }
    /^[ \t]/ {
      sub(/^[ \t]+/, "")
      if (key == "name") name = name " " $0
      if (key == "description") description = description " " $0
      next
    }
    /./ { key = "" }
    END {
      if (!closed) exit
      name = clean(name); description = clean(description)
      if (by_name(name)) field = "name"
      else if (by_description(description)) field = "description"
      else exit
      gsub(/[|,[:cntrl:]]/, "", name)
      print field "\t" name
    }
  '
}

# folder_state <path> - whether the work tree still holds exactly what the base commit holds there.
folder_state() {
  if git --literal-pathspecs diff --quiet --no-ext-diff --no-textconv "$MB" -- "$1" 2>/dev/null \
     && [ -z "$(git --literal-pathspecs ls-files --others -- "$1" 2>/dev/null)" ]; then
    echo unchanged
  else
    echo changed
  fi
}

SEEN=" "
LINES=""
NAMES=""

# consider <entry-name> <SKILL.md path> - record the skill when it is a project skill of $KIND.
consider() {
  local md folder scope key found field name
  md="$(resolve "$2")" || return 0
  case "$(entry "$md")" in *\ blob\ *) ;; *) return 0 ;; esac
  case "/$md" in */monorepo-agents-harness/*) return 0 ;; esac
  case "$md" in */*) folder="${md%/*}"; scope="$folder" ;; *) folder=""; scope="$md" ;; esac
  # The harness's own repository ships its skills from core/skills.
  case "$md" in core/skills/*) [ -n "$(entry core/install-manifest.txt)" ] && return 0 ;; esac
  harness_copy "$1" "$(git rev-parse --verify -q "$MB:$md")" && return 0
  found="$(git cat-file blob "$MB:$md" | match_frontmatter)"
  [ -n "$found" ] || return 0
  key="$(git rev-parse --verify -q "$MB:$scope")" || return 0
  case "$SEEN" in *" $key "*) return 0 ;; esac
  SEEN="$SEEN$key "
  field="${found%%$'\t'*}"
  name="${found#*$'\t'}"
  [ -n "$name" ] || name="$1"
  LINES="${LINES}skill: $name | $md | matched=$field | folder=$(folder_state "$scope")"$'\n'
  NAMES="${NAMES:+$NAMES, }$name"
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
  "") usage >&2; exit 2 ;;
  security|review) KIND="$1"; shift ;;
  *) die_usage "unknown kind '$1' (use security or review)" ;;
esac
[ $# -ge 1 ] && [ $# -le 2 ] || die_usage "needs <base-ref> [<head-ref>] after the kind"

top="$(git rev-parse --show-toplevel 2>/dev/null)" || die_usage "not inside a git work tree"
cd "$top" || die_usage "cannot enter $top"
MB="$(git merge-base "$1" "${2:-HEAD}" 2>/dev/null)" \
  || die_usage "no merge base for '$1' and '${2:-HEAD}'"

echo "base: $MB"

for root in $FOLDERS; do
  dir="$(resolve "$root")" || continue
  while IFS= read -r -d '' child; do
    consider "${child##*/}" "$child/SKILL.md"
  done < <(git --literal-pathspecs ls-tree -z --name-only "$MB" -- "$dir/" 2>/dev/null)
done

if [ -n "$(entry "$MAP")" ]; then
  if ! command -v jq >/dev/null 2>&1; then
    echo "note: jq is missing, so $MAP was not read"
  elif ! mapped="$(git cat-file blob "$MB:$MAP" \
        | jq -r '.components[]? | select(.type == "skill") | .path | strings' 2>/dev/null)"; then
    echo "note: $MAP is not valid JSON, so it was not read"
  else
    while IFS= read -r p; do
      [ -n "$p" ] || continue
      case "$p" in *.md) md="$p" ;; *) md="${p%/}/SKILL.md" ;; esac
      folder="${md%/*}"
      consider "${folder##*/}" "$md"
    done <<< "$mapped"
  fi
fi

printf '%s' "$LINES"
echo "Extra $KIND skills: ${NAMES:-none found}"
