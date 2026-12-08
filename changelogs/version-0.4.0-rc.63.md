---
version: 0.4.0-rc.63
from: 0.4.0-rc.62
date: 2026-12-08
---

# Version 0.4.0-rc.63 Upgrade Instructions

You are upgrading the monorepo-agents-harness from 0.4.0-rc.62 to 0.4.0-rc.63. This release adds
`--auto-fix` to the security review (issue #124).

## What changed

- `/monorepo-harness-security-review` takes `--auto-fix`, `--fix-nits` and `--max-rounds <n>`.
- `/monorepo-harness-review --auto-fix` now leaves some security findings to the developer.
- `--auto-fix` stops when the diff does not end at `HEAD`.

## Commands to run

- None.

## Manual follow-ups for the user

- `/monorepo-harness-review --auto-fix` no longer fixes a security finding that changes auth, a secret,
  dependencies, a schema or a deployment setting. Read the `needs a decision` list in its end report.
- To keep more security fixes manual, name the cases in your `REVIEW.md`.
- Start a new agent session so it loads the changed commands and skills.

## Release summary

- The security review can fix its findings in a bounded, local-commit-only loop (issue #124).
