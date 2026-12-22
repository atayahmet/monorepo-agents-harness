---
version: 0.4.0-rc.70
from: 0.4.0-rc.69
date: 2026-12-22
---

# Version 0.4.0-rc.70 Upgrade Instructions

You are upgrading the monorepo-agents-harness from 0.4.0-rc.69 to 0.4.0-rc.70. This release makes the
memory-gate's Stop hook faster (issue #146, follow-up to #144). It changes what the Stop hook reports.

## What changed

- The Stop hook no longer reports an unfinished build in another worktree. It still blocks on the
  checkout's own unfinished build, exactly as before.
- Commit and CI (the default gate mode) still report unfinished builds in other worktrees, on stderr.
- The gate asks the stage reader once for all its candidates, and sorts task directories without a
  process per directory. The order and the decisions are unchanged.

## What to do

- Nothing. No command needs to run and no file needs a manual change.
- If a session relied on the Stop hook to show another worktree's unfinished build, check it at commit
  time instead.
