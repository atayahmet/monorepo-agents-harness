---
version: 0.4.0-rc.66
from: 0.4.0-rc.65
date: 2026-12-11
---

# Version 0.4.0-rc.66 Upgrade Instructions

You are upgrading the monorepo-agents-harness from 0.4.0-rc.65 to 0.4.0-rc.66. This release makes the
memory-gate's scan of other checkouts fast in a repository with many old task directories (issue #138).

## What changed

- `core/scripts/memory-gate.sh` no longer starts `task-state.sh stage` for a task directory of another
  worktree whose plan has no `build_started:` line. Before, the Stop hook took about 25 s with 841 such
  directories. The warnings it prints are the same.

## Commands to run

- None.

## Manual follow-ups for the user

- Nothing is required. The change reaches the project in the normal sync.
- Start a new agent session so the Stop hook runs the new script.

## Release summary

- The memory-gate's cross-checkout scan skips task directories that cannot be in the build stage, so the
  Stop hook and the pre-commit gate stay fast with many old task directories (issue #138).
