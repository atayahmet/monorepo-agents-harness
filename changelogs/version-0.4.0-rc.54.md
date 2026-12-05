---
version: 0.4.0-rc.54
from: 0.4.0-rc.53
date: 2026-12-05
---

# Version 0.4.0-rc.54 Upgrade Instructions

You are upgrading the monorepo-agents-harness from 0.4.0-rc.53 to 0.4.0-rc.54. This release fixes two
lookups in `forge.sh`: the web host used in pull-request URLs, and the project-skill match (issue #113).

## What changed

- A remote that points at an SSH-only endpoint (`git@ssh.bitbucket.org:o/n.git`, `ssh.github.com`,
  `altssh.bitbucket.org`, `altssh.gitlab.com`) now gives a pull-request URL on the web host
  (`bitbucket.org`, `github.com`, `gitlab.com`). Before, the printed URL opened no page. Any other host,
  including a self-hosted `ssh.*` one, is used as written.
- `forge.sh` no longer treats the harness's own skills as your project's procedure. A project skill
  matches only when its directory name or its `SKILL.md` names the forge (GitHub, GitLab, Bitbucket,
  Gitea or Codeberg), and a skill that resolves into the harness bundle is skipped. Before, a name that
  contained `pr`, such as `self-improvement-workflow`, made `probe` report `agent-only` and made
  `create` tell the agent not to use a generic command.
- The change is in `core/scripts/forge.sh`. The bundle sync copies it.

## Commands to run

- None.

## Manual follow-ups for the user

- None required.
- Check: if your project has its own skill for opening or merging pull requests and its directory name
  contains only `pr`, `pull` or `merge`, name the forge in the directory name or in the skill's
  `SKILL.md`. Otherwise `forge.sh` no longer hands off to it.

## Release summary

- `forge.sh` prints pull-request URLs on the web host for SSH-only remotes, and hands off to a project
  skill only when that skill names the forge (issue #113).
