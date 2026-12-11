---
version: 0.4.0-rc.67
from: 0.4.0-rc.66
date: 2026-12-11
---

# Version 0.4.0-rc.67 Upgrade Instructions

You are upgrading the monorepo-agents-harness from 0.4.0-rc.66 to 0.4.0-rc.67. This release adds one
rule: ask the developer as a choice list first, and use free text only for an open value (issue #137).

## What changed

- New rule file `core/governance/rules/ask-as-choice.md`. It reaches the project in the normal sync.
- `core/root-AGENTS.md` has a new Critical Gotcha 10 and a Reference Map row for the rule. Gotcha 9
  asks its two worktree questions as a choice list.
- The intent capture questions (workspace, branch, commit) and the worktree and plan-mode questions
  in the skills ask as a choice list. Hard-to-reverse actions keep an explicit yes/no confirmation.

## Commands to run

- None.

## Manual follow-ups for the user

- Nothing is required.
- If the project's root `AGENTS.md` has its own text near Critical Gotchas 9 and 10, the update's root
  `AGENTS.md` merge (step 9) shows the new text and asks before it changes anything. Do not merge by hand.
- Start a new agent session so it loads the changed skills and the new rule.

## Release summary

- Questions with a known set of answers are asked as a choice list, recommended option first. Free text
  is kept for open values. A question whose answer changes nothing is no longer asked (issue #137).
