---
version: 0.4.0-rc.58
from: 0.4.0-rc.57
date: 2026-12-07
---

# Version 0.4.0-rc.58 Upgrade Instructions

You are upgrading the monorepo-agents-harness from 0.4.0-rc.57 to 0.4.0-rc.58. This release lets Claude
Code move into a new worktree after one yes and continue the stage there (issue #125).

## What changed

- `core/root-AGENTS.md` (the gotcha "Worktrees go through the harness script") and the agent-workflow
  skill: Claude Code may ask one question, run `worktree.sh create`, enter the printed path with
  `EnterWorktree` and start the stage again there. Other agents, and every failed move, keep the old
  behavior: show the command and wait.
- Every agent checks the stage's input files (intent, spec, plan) against the ref the worktree starts
  from before it creates one. Claude Code creates nothing after a no, asks again for a branch that
  already existed, and never moves after a failed `create`.
- The `/monorepo-harness-worktree` entry points say the same.

## Commands to run

- None.

## Manual follow-ups for the user

- Accept the offered gotcha text in the update's `AGENTS.md` merge step. The old text says "never run the
  move yourself", so an agent that reads it keeps stopping after `create`.
- Claude Code asks for permission when the agent enters a worktree outside `.claude/worktrees/`. Answer it
  in the session. No setting is needed, and the harness writes none.

## Release summary

- On Claude Code, one yes creates the worktree, moves the session and continues the stage (issue #125);
  Codex and OpenCode are unchanged.
