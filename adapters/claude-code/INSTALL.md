# claude-code adapter

Installs the agent harness for **Claude Code**. The harness core (`core/`) is agent-agnostic — this
adapter only supplies Claude Code's *enforcement* wiring: two hooks, skill registration, the
harness commands and the `verifier` / `tracker` subagents. Read `../../INSTALL.md` first; the core
must be installed before any adapter.

## Prerequisites

- Core installed (`../../INSTALL.md` Phase 1) — bundle, `AGENTS.md`, per-workspace `.agents/` dirs.
- Claude Code with hooks enabled (a project `.claude/settings.json` is honored).
- `jq` on `PATH` — the hooks shell out to it. Verify: `jq --version`.

## Install

```bash
bash .agents/monorepo-agents-harness/core/scripts/install-adapter.sh claude-code
```

`install-harness.sh --adapter claude-code` runs this for you, with one combined `Needs you:` list and the audit.

That executes every row of [`manifest.txt`](manifest.txt) — the single source of truth for what this
adapter installs. Adding a file to this adapter means adding a manifest row, never a step here.
Re-running is safe and idempotent.

The script prints one line per row: `+` written, `=` already current, `~` left alone with a
proposal beside it, `.` skipped (`--refresh` mode). It ends with a `Needs you:` list if anything
requires your judgement.

**`.claude/settings.json` and the root `CLAUDE.md` are never overwritten.** If you already have
either, the adapter's version is written as `<file>.harness-proposed` and reported. If your existing
`CLAUDE.md` has no `@AGENTS.md` line, Claude Code never loads the root `AGENTS.md` — no checklist, no
gotchas, no KB-first rule. The installer says so in its `Needs you:` list and `audit-install.sh`
reports it; the fix is one line, `@AGENTS.md`, at the end of your `CLAUDE.md`. For
`settings.json` the merge is three additions — the gate-arming block under `hooks.PreToolUse`, the
`"ExitPlanMode"` matcher object under `hooks.PostToolUse`, and the memory-gate block under
`hooks.Stop`:

```bash
git diff --no-index .claude/settings.json .claude/settings.json.harness-proposed
```

Both hooks are independent and fail-open (missing `jq`, git root or bundle → exit 0, never blocks),
so they coexist with your existing hooks safely. The `ExitPlanMode` reminder does not carry the
checklist itself: it runs `core/scripts/checklist-reminder.sh`, which prints the
`## Before You Start — Mandatory Checklist` section of your root `AGENTS.md` at run time — so the
reminder stays in sync with that file and with any edit you make to it.

## What maps to what

| Harness capability | Core (agent-agnostic) | This adapter |
|---|---|---|
| Rules / instructions | `AGENTS.md` (native to Claude Code) | root `CLAUDE.md` = thin `@AGENTS.md` pointer |
| Plan/spec/memory + monorepo templates | `core/skills/**/SKILL.md` | symlinked into `.claude/skills/` (auto-registration) |
| Plan/spec reminder (plan-mode exit) | `core/scripts/checklist-reminder.sh` (reads root `AGENTS.md` at run time) | `PostToolUse[ExitPlanMode]` hook → script |
| Gate arming when implementation starts | `core/scripts/hook-arm-build.sh` | `PreToolUse` hook on `Write`/`Edit` (writes `build_started` on the plan) |
| Manual plan/spec build trigger | `core/skills/agent-workflow/SKILL.md` + `core/scripts/task-state.sh` | `/monorepo-harness-spec` · `/monorepo-harness-plan` · `/monorepo-harness-build` |
| Memory-gate (incl. `4_verify.md` when required, once the build started) | `core/scripts/memory-gate.sh` + `task-state.sh stage` | `Stop` hook → script `--json` (**hard block**, stands down on `stop_hook_active`) |
| Verifier subagent | `core/skills/agent-workflow/SKILL.md` Phase 4 | `.claude/agents/verifier.md` (isolated, read-only) |
| Update check | `core/scripts/harness-update.sh` + `core/prompts/harness-update.md` + `core/skills/harness-update/SKILL.md` | `/monorepo-harness-update` → `.claude/commands/monorepo-harness-update.md` |
| CI wiring · PR review · intent capture | `core/skills/{ci-integration,pr-review,intent-workflow}/SKILL.md` | `/monorepo-harness-ci` · `/monorepo-harness-review` · `/monorepo-harness-intent` |
| Intent dispatch (`/monorepo-harness-intent-dispatch`) | `core/skills/intent-workflow/SKILL.md` "Workflow — Dispatch" + `core/scripts/tracker-issue.sh` | `/monorepo-harness-intent-dispatch` command · `tracker` subagent creates the epic and its child issues |
| Knowledge base query/lint (`/monorepo-harness-kb-index`) | `core/scripts/kb-index.sh` (SQLite FTS5 cache) + `core/skills/knowledge-base/SKILL.md` | `/monorepo-harness-kb-index` → `.claude/commands/monorepo-harness-kb-index.md` |
| Team registry (`/monorepo-harness-team`) | `core/scripts/team.sh` + `team-infer.sh` + `core/skills/team-registry/SKILL.md` | `/monorepo-harness-team` → `.claude/commands/monorepo-harness-team.md` |
| Workspace AGENTS.md tree (`/monorepo-harness-init`) | `core/scripts/agents-tree.sh` + `core/skills/agents-init/SKILL.md` | `/monorepo-harness-init` → `.claude/commands/monorepo-harness-init.md` |
| Worktrees (`/monorepo-harness-worktree`) | `core/scripts/worktree.sh` + `docs/worktrees.md` | `/monorepo-harness-worktree` → `.claude/commands/monorepo-harness-worktree.md` (main-session edits need `--add-dir ~/.harness-worktrees`) |
| Self-improvement (`/monorepo-self-improve`) | `core/skills/self-improvement-workflow/SKILL.md` | `/monorepo-self-improve` command · skill symlinked into `.claude/skills/` |

## Verify

```bash
bash .agents/monorepo-agents-harness/core/scripts/audit-install.sh
jq . .claude/settings.json >/dev/null && echo "settings.json OK"
```

The audit reports every missing or stale entry point by exact path (it reads the same
`manifest.txt`), so it is the authoritative check. `jq` only confirms your merged settings file is
still valid JSON. Then start Claude Code and type `/` — the harness commands must appear.

For the end-to-end memory-gate smoke test (the core enforcement, identical for every adapter) see
`../../INSTALL.md` §5.

## Notes

- **Skills are symlinks, not copies.** `.claude/skills/agent-workflow` and `.claude/skills/monorepo`
  point into `.agents/monorepo-agents-harness/core/skills/`, so a harness update refreshes them with
  no re-copy. Frontmatter (`name`, `description`) must stay intact for auto-registration.
- **`--refresh`** re-applies only the copy/symlink rows and never touches config files. That is what
  a harness update runs (`core/skills/harness-update/SKILL.md` step 7.5) — re-running a config merge
  would duplicate hook entries; re-running a copy cannot.
