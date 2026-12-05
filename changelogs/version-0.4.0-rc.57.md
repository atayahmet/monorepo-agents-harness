---
version: 0.4.0-rc.57
from: 0.4.0-rc.56
date: 2026-12-05
---

# Version 0.4.0-rc.57 Upgrade Instructions

You are upgrading the monorepo-agents-harness from 0.4.0-rc.56 to 0.4.0-rc.57. This release seeds a
workspace `AGENTS.md` at install, installs an adapter in the same command, and lets a project choose its
pointer files (issue #115).

## What changed

- `.agents/pointers.txt` (optional, project-owned) lists the pointer files `agents-tree.sh` links next to
  each `AGENTS.md`, one file name per line. **Without it the default is `CLAUDE.md` only.** Until now
  `CLAUDE.md` and `GEMINI.md` were both required.
- `agents-tree.sh` `survey`, `link` and `lint` read that one list. A pointer that is not listed is not
  created and not required.
- The claude-code adapter has a new manifest verb row, `pointer CLAUDE.md`. A fresh adapter install adds
  the name to `.agents/pointers.txt`. An update (`--refresh`) never writes that file.
- `install-harness.sh` writes a short seed `AGENTS.md` and the pointer link for every workspace that has
  no `AGENTS.md`, and `install-harness.sh --adapter <agent>` installs the adapter and runs the audit.
- `audit-install.sh` reports a workspace without an `AGENTS.md`.

## Commands to run

- Run `bash .agents/monorepo-agents-harness/core/scripts/audit-install.sh` and report its output. If it
  names a `<workspace>/AGENTS.md` as missing, tell the user that the seed holds only the package name, the
  `package.json` scripts and a link to the root `AGENTS.md`. On their yes, run
  `bash .agents/monorepo-agents-harness/core/scripts/scaffold-workspace-agents.sh`. It never overwrites
  a file and never replaces a plain `CLAUDE.md`.

## Manual follow-ups for the user

- **Gemini users:** create `.agents/pointers.txt` with the lines `CLAUDE.md` and `GEMINI.md`. Without it,
  `link` no longer adds `GEMINI.md`. Existing `GEMINI.md` links stay and `lint` still passes.
- A seeded `AGENTS.md` is short on purpose. Run `/monorepo-harness-init <workspace>` to add the
  workspace's gotchas and nested files; it replaces the seed through a diff you approve.

## Release summary

- A fresh install gives every workspace an `AGENTS.md` and a pointer; `install-harness.sh --adapter claude-code`
  is one command for the core, the adapter and the audit; `.agents/pointers.txt` chooses the pointer
  files (default `CLAUDE.md`).
