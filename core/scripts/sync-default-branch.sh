#!/usr/bin/env bash
# sync-default-branch — start new work from an up-to-date default branch (issue #123). Run by
# `/monorepo-harness-spec` and intent capture before they write anything. In the main checkout it
# switches to the default branch and fast-forwards it; every case where work could be lost or left
# behind stops first. In a worktree it changes nothing: moving the session is the developer's call.
#
# Usage (from anywhere inside the project's git repo):
#   sync-default-branch.sh [--need <file>]... [--keep-for <spec>] [--leave-unpushed] [--local]
#
#   --need <file>     an input file of the command; stop if the default branch would not have it
#   --keep-for <spec> the spec being revised; stay on this branch, worktree or not, while it holds a
#                     version of the spec that the default branch does not
#   --leave-unpushed  the developer's yes: switch although commits are not on any remote
#   --local           the developer's yes: no remote or no fetch, go on from the local default branch
#
# The default branch is what `forge.sh default-branch` says (origin/HEAD, main, master). The only
# changes made are a checkout and a fast-forward: nothing is merged any other way, rebased, reset,
# stashed or deleted, and an ignored file is never overwritten. Submodules are not updated; the ones
# left behind are named. The fetch runs ssh in batch mode unless the project chose its own ssh command.
#
# Exit codes: 0 go on (stdout: one line saying what was done), 1 stopped, nothing changed, 2 bad call,
# 3 environment (not inside a git work tree, no default branch), 4 needs the developer's yes (the
# message names the flag), 5 in a worktree (stdout: the main checkout's path).
set -uo pipefail

note() { printf 'sync-default-branch: %s\n' "$*" >&2; }
die()  { local c="$1"; shift; note "$*"; exit "$c"; }
indent() { printf '%s\n' "$1" | sed 's/^/  /' >&2; }
has_ref() { git rev-parse --verify -q "$1^{commit}" >/dev/null 2>&1; }
on_branch() { [ "$(git symbolic-ref --quiet --short HEAD)" = "$1" ]; }

# branch_only <ref> <path> - true when <ref> lacks the file, or this branch committed a version of it
# that <ref> does not have. A copy that is only older than <ref>'s is not this branch's own.
branch_only() {
  local have there
  there="$(git rev-parse -q --verify "$1:$2")" || return 0
  have="$(git rev-parse -q --verify "HEAD:$2")" || return 1
  [ "$have" != "$there" ] && [ -n "$(git rev-list "$1..HEAD" -- ":(top,literal)$2")" ]
}

# fetch_default - set def (empty when unknown) and offline, fetching origin's default branch. Once.
# Reads and writes main's locals.
fetch_default() {
  [ -z "$fetched" ] || return 0
  fetched=1
  def="$(bash "$self/forge.sh" default-branch 2>/dev/null)" || def=""
  [ -n "$def" ] || return 0
  if ! git remote get-url origin >/dev/null 2>&1; then
    offline="there is no 'origin' remote"
    return 0
  fi
  # A password or host-key prompt from ssh would hang the command. A project's own ssh command stays.
  if [ -z "${GIT_SSH_COMMAND:-}${GIT_SSH:-}$(git config core.sshCommand)" ]; then
    local -x GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=20"
  fi
  GIT_TERMINAL_PROMPT=0 git fetch --quiet origin "+refs/heads/$def:refs/remotes/origin/$def" >/dev/null 2>&1 \
    || offline="git fetch of origin/$def failed"
}

# stale_submodules - name the submodules that are not at the commit the checkout now records.
stale_submodules() {
  local list
  list="$(git diff --raw --ignore-submodules=dirty | awk -F'\t' '$1 ~ /^:160000 160000/ { print $2 }')"
  [ -n "$list" ] || return 0
  note "these submodules are not at the commit this branch records; run 'git submodule update --init --recursive':"
  indent "$list"
}

# repo_path <file> - the path from the repository root of an existing file.
repo_path() {
  local dir
  dir="$(cd -- "$(dirname -- "$1")" 2>/dev/null && git rev-parse --show-prefix 2>/dev/null)" || return 1
  printf '%s%s' "$dir" "$(basename -- "$1")"
}

# in_progress - the name of the unfinished git operation, if any.
in_progress() {
  local pair
  for pair in rebase-merge:rebase rebase-apply:rebase MERGE_HEAD:merge CHERRY_PICK_HEAD:cherry-pick \
              REVERT_HEAD:revert "sequencer:cherry-pick or revert" BISECT_LOG:bisect; do
    [ -e "$(git rev-parse --git-path "${pair%:*}")" ] && { printf '%s' "${pair#*:}"; return 0; }
  done
  return 1
}

# The body is a function so bash has read all of it before a checkout can replace this file.
main() {
  local keep="" leave=0 local_ok=0 need=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --need)           [ $# -ge 2 ] || die 2 "--need takes a file"; need[${#need[@]}]="$2"; shift 2 ;;
      --keep-for)       [ $# -ge 2 ] || die 2 "--keep-for takes a file"; keep="$2"; shift 2 ;;
      --leave-unpushed) leave=1; shift ;;
      --local)          local_ok=1; shift ;;
      *)                die 2 "unknown argument: $1" ;;
    esac
  done

  # git's repository variables (set for a hook or an alias) beat the current folder: drop them.
  local v
  for v in $(git rev-parse --local-env-vars 2>/dev/null); do
    case "$v" in GIT_CONFIG_PARAMETERS|GIT_CONFIG_COUNT) ;; *) unset "$v" ;; esac
  done

  local self top gitdir common
  self="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
  top="$(git rev-parse --show-toplevel 2>/dev/null)" && [ -n "$top" ] || die 3 "not inside a git work tree"

  local cur def="" offline="" fetched="" localref="" remoteref=""
  cur="$(git symbolic-ref --quiet --short HEAD)" || cur=""

  # A spec this branch has its own version of is its own work: stay here, in a worktree too. On the
  # default branch there is nothing to keep, so the usual checks run.
  if [ -n "$keep" ] && [ -f "$keep" ] && [ -n "$cur" ]; then
    local kept ref
    fetch_default
    if [ -n "$def" ] && [ "$cur" != "$def" ]; then
      kept="$(repo_path "$keep")" || die 2 "--keep-for: not inside this repository: $keep"
      ref="refs/remotes/origin/$def"
      has_ref "$ref" || ref="refs/heads/$def"
      if branch_only "$ref" "$kept"; then
        echo "Kept $cur: it has its own version of $kept."
        return 0
      fi
    fi
  fi

  # A linked worktree has its own git dir under the common one.
  gitdir="$(cd -P -- "$(git rev-parse --git-dir)" && pwd -P)" || die 3 "cannot read the git dir"
  common="$(cd -P -- "$(git rev-parse --git-common-dir)" && pwd -P)" || die 3 "cannot read the git common dir"
  if [ "$gitdir" != "$common" ]; then
    local first
    first="$(git worktree list --porcelain | sed -n '1,/^$/p')"
    if printf '%s\n' "$first" | grep -qx bare; then
      echo "In a worktree of a bare repository: there is no main checkout. Nothing changed."
      return 0
    fi
    note "this session is in a worktree; nothing changed. The main checkout:"
    printf '%s\n' "$first" | sed -n 's/^worktree //p'
    return 5
  fi

  local op
  op="$(in_progress)" && die 1 "a $op is in progress; nothing changed. Finish or abort it first"
  [ -n "$cur" ] || die 1 "HEAD is detached; nothing changed"
  fetch_default
  [ -n "$def" ] || die 3 "cannot tell the default branch (origin/HEAD, main, master)"
  localref="refs/heads/$def" remoteref="refs/remotes/origin/$def"

  local dirty
  dirty="$(git status --porcelain --untracked-files=normal)" || die 1 "cannot read git status; nothing changed"
  if [ -n "$dirty" ]; then
    note "there are uncommitted changes; nothing changed:"
    indent "$dirty"
    return 1
  fi

  [ -z "$offline" ] || [ "$local_ok" = 1 ] \
    || die 4 "$offline; nothing changed. To go on from the local $def, which may be old: --local"
  [ -z "$offline" ] || has_ref "$localref" || die 1 "$offline and there is no local $def; nothing changed"

  # target: the commit the checkout will be on afterwards.
  local target="$localref" pull=0
  if [ -z "$offline" ]; then
    has_ref "$remoteref" || die 1 "origin has no $def; nothing changed"
    if ! has_ref "$localref"; then
      target="$remoteref"
    elif git merge-base --is-ancestor "$localref" "$remoteref"; then
      target="$remoteref"; pull=1
    elif ! git merge-base --is-ancestor "$remoteref" "$localref"; then
      die 1 "$def and origin/$def have diverged; nothing changed. Sort $def out first"
    fi
  fi

  # Commits on no remote, on this branch and on the default branch: one question names both. With no
  # remote at all, the commits the default branch does not have.
  local n=0 d=0 ask=""
  if [ -n "$(git for-each-ref --count=1 refs/remotes)" ]; then
    n="$(git rev-list --count HEAD --not --remotes)"
    [ "$cur" = "$def" ] || ! has_ref "$localref" || d="$(git rev-list --count "$localref" --not --remotes)"
  elif has_ref "$localref"; then
    n="$(git rev-list --count "$localref..HEAD")"
  fi
  if [ "$n" != 0 ]; then
    ask="$cur has $n commit(s) that are not on any remote."
    [ "$cur" != "$def" ] || ask="$ask New work would start on them."
  fi
  [ "$d" = 0 ] || ask="${ask:+$ask }$def has $d commit(s) that are not on any remote: new work would start on them."
  [ -z "$ask" ] || [ "$leave" = 1 ] || die 4 "$ask Nothing changed. To go on: --leave-unpushed"

  # An input file that this branch changed, or added, would not be there after the switch.
  local f rel
  for f in ${need[@]+"${need[@]}"}; do
    [ -f "$f" ] || continue
    rel="$(repo_path "$f")" || continue
    git rev-parse -q --verify "HEAD:$rel" >/dev/null || continue
    if branch_only "$target" "$rel"; then
      die 1 "$rel on $cur is not the same on $def; nothing changed. Merge it into $def first, or stay on $cur"
    fi
  done

  # From here on things change. The folder we are in may not exist on the default branch.
  cd "$top" || die 1 "cannot enter $top"
  local before="" out
  before="$(git rev-parse -q --verify "$localref")" || before="$(git rev-parse -q --verify "$target")"
  if [ "$cur" != "$def" ]; then
    local failed=0
    if has_ref "$localref"; then
      out="$(git checkout --quiet --no-overwrite-ignore "$def" -- 2>&1)" || failed=1
    else
      out="$(git checkout --quiet --no-overwrite-ignore --track -b "$def" "$remoteref" 2>&1)" || failed=1
    fi
    # git also fails when only a post-checkout hook did: where HEAD is says whether it switched.
    if [ "$failed" = 1 ]; then
      on_branch "$def" || { note "git refused to switch to $def; nothing changed:"; indent "$out"; return 1; }
      note "switched to $def, but git reported an error (a post-checkout hook?):"
      indent "$out"
    fi
  fi
  if [ "$pull" = 1 ]; then
    if ! out="$(git -c merge.autoStash=false merge --quiet --ff-only --no-overwrite-ignore "$remoteref" 2>&1)"; then
      if [ "$cur" != "$def" ]; then
        git checkout --quiet --no-overwrite-ignore "$cur" -- >/dev/null 2>&1
        on_branch "$cur" || note "could not return to $cur: you are on $def"
      fi
      note "git refused to fast-forward $def; nothing changed:"
      indent "$out"
      return 1
    fi
  fi
  stale_submodules

  local done_
  if [ -n "$offline" ]; then
    done_="not pulled: $offline"
    [ "$cur" = "$def" ] && echo "Stayed on $def ($done_)." || echo "Switched from $cur to $def ($done_)."
  else
    done_="$(git rev-list --count "$before..HEAD") new commits"
    [ "$cur" = "$def" ] && echo "Pulled $def ($done_)." || echo "Switched from $cur to $def and pulled ($done_)."
  fi
}

main "$@"
exit $?
