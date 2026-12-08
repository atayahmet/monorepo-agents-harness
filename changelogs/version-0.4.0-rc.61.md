---
version: 0.4.0-rc.61
from: 0.4.0-rc.60
date: 2026-12-08
---

# Version 0.4.0-rc.61 Upgrade Instructions

You are upgrading the monorepo-agents-harness from 0.4.0-rc.60 to 0.4.0-rc.61. This release makes
`/monorepo-harness-spec` and intent capture start from an up-to-date default branch (issue #123).

## What changed

- `core/scripts/sync-default-branch.sh` runs before the two commands write anything. In the main
  checkout it switches to the default branch and fast-forwards it.
- It changes nothing and stops or asks on uncommitted changes, unpushed commits, a detached head, an
  unfinished git operation, a diverged default branch, no reachable remote, and an intent that exists
  only on the current branch.
- In a worktree it asks whether to move to the main checkout. The developer runs the move.
- Revising a spec keeps the current branch while it holds a version the default branch does not.
- `--approve`, `--reject`, `review`, `--pr`, `-plan`, `-build` and `-intent-dispatch` are unchanged.

## Commands to run

- None.

## Manual follow-ups for the user

- Tell the people who use these commands: from now on a clean, pushed feature branch is left for the
  default branch. There is no setting that turns this off.
- A branch you made by hand before running the command is left too. It is not deleted: switch back to
  it after the command reports the switch.
- The default branch is read from `origin/HEAD`, then `main`, then `master`. If your project branches
  from another one, point `origin/HEAD` at it: `git remote set-head origin <branch>`.
- The script does not update submodules. Run `git submodule update --init --recursive` when it names one.

## Release summary

- Spec and intent capture start from a fresh default branch, or stop and ask (issue #123).
