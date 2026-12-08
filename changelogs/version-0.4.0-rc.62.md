---
version: 0.4.0-rc.62
from: 0.4.0-rc.61
date: 2026-12-08
---

# Version 0.4.0-rc.62 Upgrade Instructions

You are upgrading the monorepo-agents-harness from 0.4.0-rc.61 to 0.4.0-rc.62. This release stops a
stage from asking for a worktree that git cannot create (issue #129).

## What changed

- `worktree.sh create` exits 5 and creates nothing when the branch is checked out in the main checkout.
  The stage then asks once whether to continue there.
- `create` takes `--need <file>` for the stage's input files and `--check` to run the refusals without
  creating anything.
- `/monorepo-harness-spec`, `-plan` and `-build` settle the checkout before they write anything.

## Commands to run

- None.

## Manual follow-ups for the user

- Accept the offered gotcha text in the update's `AGENTS.md` merge step. The old text tells the agent to
  compare input files by hand and does not know exit 5.
- If a script or a CI job of yours reads the exit code of `worktree.sh create`, treat 5 as a refusal.

## Release summary

- A task branch in the main checkout gets one question, not a failing worktree (issue #129).
