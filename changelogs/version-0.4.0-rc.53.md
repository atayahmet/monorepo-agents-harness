---
version: 0.4.0-rc.53
from: 0.4.0-rc.52
date: 2026-12-05
---

# Version 0.4.0-rc.53 Upgrade Instructions

You are upgrading the monorepo-agents-harness from 0.4.0-rc.52 to 0.4.0-rc.53. This release makes
`/monorepo-harness-intent-dispatch` list the consumers of a changed contract before it proposes
phases, and ask phase-changing open questions before any issue exists (issue #111).

## What changed

- Dispatch no longer takes the secondary workspaces from the intent's wording alone. Before it
  proposes phases it lists every workspace that consumes what the intent touches, and records one
  decision per consumer: a phase, or "no change" with a reason. A consumer with neither is a question
  for you.
- An open question that changes the number, order or workspace of the phases is asked before any
  issue exists. It is no longer copied into an issue body.
- The change is in the intent-workflow skill and the three dispatch entry points. The bundle sync and
  the adapter refresh copy them.

## Commands to run

- None.

## Manual follow-ups for the user

- None required. Phases already filed from an earlier dispatch are not re-split.
- Optional: if an earlier dispatch left a phase-changing open question in an issue body, or skipped a
  consuming workspace, decide it by hand. This release does not edit issues.

## Release summary

- Dispatch asks which workspaces consume the contract an intent changes, and settles tree-changing
  questions before filing (issue #111).
