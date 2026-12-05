---
version: 0.4.0-rc.55
from: 0.4.0-rc.54
date: 2026-12-05
---

# Version 0.4.0-rc.55 Upgrade Instructions

You are upgrading the monorepo-agents-harness from 0.4.0-rc.54 to 0.4.0-rc.55. This release adds a
one-click new-PR link to `forge.sh create` for forges where nothing can open the PR (issue #114).

## What changed

- When `forge.sh create` has no CLI, token, MCP server or project skill, it still exits 3 and opens
  nothing. The paste-ready output now holds a link to the forge's new-PR page, built from the `origin`
  remote with every value percent-encoded, then the title and the description as plain text to copy.
- On GitHub the link also fills in the title and the description. A link over 6000 characters leaves
  the description out and says so. On Bitbucket Cloud, GitLab and Gitea the link carries no title or
  description (Bitbucket ignores them in the URL; GitLab and Gitea are unconfirmed) and the output says
  the form will not be prefilled from the link. For Bitbucket it adds that a one-commit branch is
  prefilled from its commit message.
- New optional flags for `forge.sh create`: `--open` opens the link (`open` or `xdg-open`), `--copy`
  puts the description on the clipboard (`pbcopy`, `wl-copy` or `xclip`). A missing tool gives one line.
  Neither runs under `--explain`, and `create` still never pushes.
- The changes are in `core/scripts/forge.sh` and `core/skills/intent-workflow/SKILL.md`. The bundle sync
  copies both. `core/root-AGENTS.md` is unchanged.

## Commands to run

- None.

## Manual follow-ups for the user

- None required.
- Check: a project skill or script that reads the old paste-ready URL from `forge.sh create` output
  (for example the GitHub `?expand=1` link) now sees `?quick_pull=1&title=...&body=...`, and the
  Bitbucket, GitLab and Gitea links are unchanged apart from percent-encoding of unusual branch names.

## Release summary

- `forge.sh create` prints an encoded new-PR link plus copy-ready title and description when nothing can
  open the PR, prefills them on GitHub only, and gains `--open` and `--copy` (issue #114).
