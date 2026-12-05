# Agent Harness — Install Guide

One command installs the harness into any monorepo. Every file-level step runs from a manifest-driven script
(`core/install-manifest.txt`, `adapters/<agent>/manifest.txt`); nothing depends on prose. What the harness *is*: [`README.md`](README.md).

## 1. Prerequisites

- A git repo; `bash`, coreutils, symlink support; `jq` if your hooks need it. Only JS/TS workspaces are auto-detected: for any
  other layout, list yours in `.agents/workspaces.txt` first (`crates/*`, `billing`, or `.` for a single package; it replaces detection).

## 2. Phase 1 — core (identical for every agent)

From your repo root:

```bash
git clone --depth 1 https://github.com/atayahmet/monorepo-agents-harness .agents/.harness-install
bash .agents/.harness-install/core/scripts/install-harness.sh --adapter claude-code   # or codex, opencode
```

That copies every manifest row into `.agents/monorepo-agents-harness/` and verifies each one landed,
writes your root `AGENTS.md` and `REVIEW.md` (unless they exist), seeds a starter rule, the per-workspace
`.agents/` state, a short `AGENTS.md` plus pointer file in each workspace that has none, and the
`knowledge/` base, merges the derived-cache lines into `.gitignore`, wires `memory-gate.sh` as pre-commit
if that slot is free, installs the adapter (§3), runs the audit (§5), then moves away.
Flags: `--adapter <agent>` (repeatable), `--project-name <name>`, `--no-git-hook`, `--from <dir>` (a bundle
on disk), `--sync-only` (bundle files only — what updates use). `.agents/pointers.txt` lists the pointer
files next to each `AGENTS.md`, one per line; without it, `CLAUDE.md` only (add `GEMINI.md` for Gemini).

Re-running it is safe. **Nothing is ever deleted** — anything replaced is moved to
`.agents/.harness-trash/<timestamp>_<pid>/`; purge it with `core/scripts/cleanup-harness-trash.sh`.

## 3. Phase 2 — your agent's adapter

`--adapter` runs it for you. To add an agent later, run
`bash .agents/monorepo-agents-harness/core/scripts/install-adapter.sh <claude-code|codex|opencode>`.

| Agent | Adapter notes |
|---|---|
| Claude Code | [`adapters/claude-code/INSTALL.md`](adapters/claude-code/INSTALL.md) |
| opencode | [`adapters/opencode/INSTALL.md`](adapters/opencode/INSTALL.md) |
| Codex CLI | [`adapters/codex/INSTALL.md`](adapters/codex/INSTALL.md) |
| anything else | author one: [`PORTABILITY.md`](PORTABILITY.md) |

An existing config file is **never** modified. If you already have `.claude/settings.json`,
`.codex/hooks.json`, `opencode.jsonc`, `.codex/config.toml` or a root `CLAUDE.md`, the adapter's version
is written beside it as `<file>.harness-proposed` for you to merge.

## 4. What still needs a human

The install ends with a `Needs you:` list. Five things can appear there (the fifth: no workspace found, see Prerequisites):

1. **`{{PROJECT_GOTCHAS}}` in `AGENTS.md`** — your own rules. Fill in or delete the example item.
2. **`{{PROJECT_REVIEW_POLICY}}` in `REVIEW.md`** — your review thresholds. Fill in or delete.
3. **`AGENTS.md` already existed** — left untouched. Run `core/skills/agents-md-merge/SKILL.md`: it
   keeps your content, weaves in only the missing rules, and writes nothing until you approve.
4. **A `<file>.harness-proposed`** — merge with `git diff --no-index <file> <file>.harness-proposed`.

## 5. Confirm nothing was missed

```bash
bash .agents/monorepo-agents-harness/core/scripts/audit-install.sh          # add --json for machine output
```

Compares your project against the installed manifests: bundle rows, adapter entry points, your `AGENTS.md`
marker, every workspace's seeds. Exit 0 means complete; anything else names the exact paths. Then commit.

To prove the hard gate is live, add a throwaway `apps/<n>/.agents/artifacts/task_<date>_smoke/` with
a `1_spec.md` and run `memory-gate.sh`: exit 0 (also with `2_plan.md` — nothing is owed before the
build). Then `task-state.sh mark-build <2_plan.md>`: exit 1 naming `3_memory.md`/`4_verify.md`.
Delete the dir after.

## 6. Optional extras

- **CI** — `/monorepo-harness-ci` detects the provider and wires `memory-gate.sh` in.
- **Intent inbox** — `/monorepo-harness-intent` (`core/governance/intents/AGENTS.md`); capture (`--pr` pushes the branch and opens the PR via `forge.sh create`), review, and PR-based approve/reject (`--approve`/`--reject`) record the result in `## Prior art` / `## Review`, reading `knowledge/` via `kb-index.sh query`. `--approve` submits a real review via `forge.sh approve`; `--reject` merges without a PR approval.
- **Intent dispatch** — `/monorepo-harness-intent-dispatch <intent.md>` checks the intent's PR for
  an approval and records it, checks the tracker for work already open (asking before filing it
  anyway), asks whether 2+ phases should hang under one parent **epic** issue, opens the epic and
  files each phase as its sub-issue (a single phase gets none), records every key back on the
  intent, then asks whether to merge the intent's PR. It writes no spec, plan or task directory —
  those come from `/monorepo-harness-spec` and `-plan`. It suggests a tracker from this repo's
  `origin` (`tracker-issue.sh --infer`), asks you to confirm, and remembers it in
  `.agents/tracker.md`; the PR read goes through `core/scripts/forge.sh`, so an unreachable PR
  yields "approval unknown", never a merge. Full flow: `core/skills/intent-workflow/SKILL.md`.
- **Team registry** — `/monorepo-harness-team` (init/add/remove) writes `.agents/team.yml` (people, IDs, assignee routing) only on your yes; `core/team/AGENTS.md`. Never created by the installer.
- **Workspace AGENTS.md tree** — `/monorepo-harness-init <ws> [--audit]` maps, then (on your yes) writes nested `AGENTS.md` + symlinks; `agents-tree.sh lint` checks them.
- **Worktrees** — `/monorepo-harness-worktree` creates, lists, removes and prunes worktrees in one root outside the repo (`~/.harness-worktrees`, shared by every adapter); [`docs/worktrees.md`](docs/worktrees.md).
- **Self-improvement** — `/monorepo-self-improve` proposes project-owned rules and skills.
- **Changeset release entries** — `/monorepo-harness-changeset` drafts a changesets-compatible `.changeset/*.md` entry without adding `@changesets/cli`; bumps are user-confirmed policy.
- **Knowledge base** — tasks compile into `knowledge/`; the `-spec`/`-plan` stages query it first
  (`kb-index.sh query`), and `/monorepo-harness-kb-index` answers with BM25-ranked hits (SQLite FTS5 cache, grep fallback), never re-scanning artifact trees.

## 7. Updating

`/monorepo-harness-update`, in the agent you installed the adapter for. With no adapter, paste the
prompt from `core/prompts/harness-update.md` or run `core/scripts/harness-update.sh check`. The upgrade
is consent-gated and re-uses the same installer scripts, so it can never disagree with an install
about what "complete" means.
