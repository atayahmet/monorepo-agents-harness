---
version: 0.4.0-rc.56
from: 0.4.0-rc.55
date: 2026-12-05
---

# Version 0.4.0-rc.56 Upgrade Instructions

You are upgrading the monorepo-agents-harness from 0.4.0-rc.55 to 0.4.0-rc.56. This release tells an
agent how its session gets into a new worktree (issue #108).

## What changed

- `core/root-AGENTS.md` (the gotcha "Worktrees go through the harness script") and the agent-workflow
  skill now say: after `worktree.sh create`, show the developer the printed path and the command that
  moves the session there, run the task's stages only after the session is inside the worktree, and
  never run the move yourself.
- Unattended runs: with no developer to move the session, the agent stops after `create`, hands off the
  path and the command, and runs no stage from the main checkout.
- `worktree.sh create` ends with one stderr line (`your session stays where it is`) that says the same
  and points to `docs/worktrees.md`. stdout is still the path alone.

## Commands to run

- None.

## Manual follow-ups for the user

- Accept the offered gotcha text in the update's `AGENTS.md` merge step. If you decline it, an agent
  that reads only your `AGENTS.md` still gets the stderr line from `worktree.sh create`, but not the
  rule to wait for the move.

## Release summary

- The worktree rule and skill say how the session moves into the worktree and what an unattended run
  does; `create` prints one stderr line that says it too (issue #108).
