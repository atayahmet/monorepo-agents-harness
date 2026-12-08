---
version: 0.4.0-rc.64
from: 0.4.0-rc.63
date: 2026-12-08
---

# Version 0.4.0-rc.64 Upgrade Instructions

You are upgrading the monorepo-agents-harness from 0.4.0-rc.63 to 0.4.0-rc.64. This release fixes
three upgrade problems (issue #133), and a problem with project names in templates.

**Before step 9, read `core/skills/agents-md-merge/SKILL.md` again** from the synced bundle. The copy
you read before the sync cannot read a `-rc.N` marker and picks the wrong merge mode.

## What changed

- `agents-md-merge` reads prerelease markers and no longer runs `rm -rf`.
- A new script reconciles the root `REVIEW.md`.
- A project name now fills a template as plain text. Before, `&`, `|` or `\` in the name broke the
  result, and a crafted heading could make `sed` write a file.

## Commands to run

```bash
(cd ../.. && bash .agents/monorepo-agents-harness/core/scripts/reconcile-review-md.sh)
```

It prints one status. On `proposed`, `REVIEW.md` is untouched: follow step 9.2 of the synced
`core/skills/harness-update/SKILL.md`.

## Manual follow-ups for the user

- An earlier update from a `-rc` version may have merged your `AGENTS.md` by only adding rules. Rules
  that the template changed or removed can still have their old text there. Look at the harness rules
  in `AGENTS.md` and compare them with `.agents/monorepo-agents-harness/core/root-AGENTS.md`.
- Only if your project or folder name has `&`, `|` or `\`: open `AGENTS.md` and `REVIEW.md`. Fix a
  heading that shows `{{PROJECT_NAME}}` or lost a character. A file that holds only its marker line
  was never filled: delete it. Then run `reconcile-review-md.sh` for `REVIEW.md`, or follow
  `core/skills/agents-md-merge/SKILL.md` (Mode A) for `AGENTS.md`.

## Release summary

- Updates use the right `AGENTS.md` merge mode for prerelease versions, and the `REVIEW.md` marker
  no longer shows as a gap after every update (issue #133).
- Project names with special characters no longer break the installed files.
