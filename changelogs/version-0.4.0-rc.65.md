---
version: 0.4.0-rc.65
from: 0.4.0-rc.64
date: 2026-12-09
---

# Version 0.4.0-rc.65 Upgrade Instructions

You are upgrading the monorepo-agents-harness from 0.4.0-rc.64 to 0.4.0-rc.65. This release lets
`/monorepo-harness-intent --approve` finish in a project where the PR author is the only reviewer
(issue #135).

## What changed

- `forge.sh self-approval <ref>` is new. It is read-only and answers whether a PR may be self-approved.
- With `self_approval: true` in `.agents/tracker.md` and a PR written by the logged-in forge user,
  `--approve` skips the forge review and writes `Notes: self-approved` in the intent's `## Review`
  section. `merge-intent-pr`, `check-intent-approved` and `/monorepo-harness-intent-dispatch` accept it.
- Any other PR still needs a real approving review. A reviewer who asked for changes still blocks.

## Commands to run

- None.

## Manual follow-ups for the user

- Nothing is required. The new path is off until you turn it on.
- If you are the only person who can review PRs in this project (the forge says
  `Can not approve your own pull request`), ask the user whether to turn it on. If they say yes, tell
  them to add `self_approval: true` to the frontmatter of `.agents/tracker.md` **by hand**. Do not write
  that field yourself: it is the user's statement that they are the only reviewer.
- If other people review PRs in this project, leave it off.
- Start a new agent session so it loads the changed commands and skills.

## Release summary

- `/monorepo-harness-intent --approve` records a self-approval for an opted-in one-maintainer project
  instead of failing on the forge's own-PR refusal (issue #135).
