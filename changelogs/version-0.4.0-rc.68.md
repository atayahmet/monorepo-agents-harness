---
version: 0.4.0-rc.68
from: 0.4.0-rc.67
date: 2026-12-14
---

# Version 0.4.0-rc.68 Upgrade Instructions

You are upgrading the monorepo-agents-harness from 0.4.0-rc.67 to 0.4.0-rc.68. This release adds
`/monorepo-harness-intent --self-approval`: self-approval for one intent (issue #141).

## What changed

- `--self-approval` writes `self_approval: true` on one intent. Its author may approve it at dispatch with
  one yes, or with `--approve`.
- `forge.sh` and `task-state.sh` read that field. A new `check-intent-self-approvable` subcommand checks a
  marked intent before anything is written.
- The intent skill, the intent rules and the intent and dispatch commands describe the flag.
- A self-approved PR must change intent files only, also under the project-wide setting.

## Commands to run

- None.

## Manual follow-ups for the user

- **Decide if the flag may be used here.** It works by default. If more than one person can review and
  authors must not approve their own intents, add `self_approval: false` to the frontmatter of
  `.agents/tracker.md`. Commit it to the default branch.
- If you use the project-wide `self_approval: true`, keep intent PRs to intent files. A PR with any other
  file now needs a real review.
- Start a new agent session so it loads the changed skill and commands.

## Release summary

- One intent can be marked for self-approval. The PR author check, the change-request block and the yes in
  the current turn stay, and the PR may hold intent files only (issue #141).
