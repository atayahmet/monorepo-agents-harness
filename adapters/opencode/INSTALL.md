# opencode adapter

Installs the agent harness for **opencode** (TUI/CLI). The harness core (`core/`) is agent-agnostic
— this adapter only supplies opencode's *enforcement* wiring: slash commands and config. Read
`../../INSTALL.md` first (core before any adapter) and `../../PORTABILITY.md` for the
mandatory-parity rule and semantic differences.

## Prerequisites

- Core installed (`../../INSTALL.md` Phase 1) — bundle, `AGENTS.md`, per-workspace `.agents/` dirs.
- opencode installed; `git` available.

## Install

```bash
bash .agents/monorepo-agents-harness/core/scripts/install-adapter.sh opencode
```

`install-harness.sh --adapter opencode` runs this for you, with one combined `Needs you:` list and the audit.

That executes every row of [`manifest.txt`](manifest.txt) — the single source of truth for what this
adapter installs. Adding a file to this adapter means adding a manifest row, never a step here.
Re-running is safe and idempotent.

The script prints one line per row: `+` written, `=` already current, `~` left alone with a
proposal beside it, `.` skipped (`--refresh` mode). It ends with a `Needs you:` list if anything
requires your judgement.

**`opencode.jsonc` is never overwritten.** If you already have one (or an `opencode.json`), the
adapter's version is written as `opencode.jsonc.harness-proposed` and reported. The merge is the
`instructions` entries, which feed opencode the same `SKILL.md` templates every adapter reuses:

```bash
git diff --no-index opencode.jsonc opencode.jsonc.harness-proposed
```

**This merge is also the one thing an upgrade cannot do for you.** Because `opencode.jsonc` is never
overwritten, a harness release that adds a new shared skill leaves your `instructions` array one
entry short, and the command still works while the skill never reaches the agent's context. The
audit (below) reports each missing entry by exact path, so run it after every upgrade.

`AGENTS.md` is loaded by opencode natively — no extra wiring for rules.

## What maps to what

| Harness capability | Core (agent-agnostic) | This adapter |
|---|---|---|
| Rules / instructions | `AGENTS.md` (native to opencode) | — (no extra wiring) |
| Plan/spec/memory + monorepo templates | `core/skills/**/SKILL.md` | referenced via `opencode.jsonc` `instructions` |
| Manual plan/spec build trigger | `core/skills/agent-workflow/SKILL.md` + `core/scripts/task-state.sh` | `/monorepo-harness-spec` · `/monorepo-harness-plan` · `/monorepo-harness-build` |
| Memory-gate (incl. `4_verify.md` when required, once the build started) | `core/scripts/memory-gate.sh` + `task-state.sh stage` | the universal git/CI gate (hard) — the only enforcement here |
| Verifier | `core/skills/agent-workflow/SKILL.md` Phase 4 | — (no subagent primitive; run the same verification inline) |
| Update check | `core/scripts/harness-update.sh` + `core/prompts/harness-update.md` + `core/skills/harness-update/SKILL.md` | `/monorepo-harness-update` → `.opencode/commands/monorepo-harness-update.md` |
| CI wiring · PR review · intent capture | `core/skills/{ci-integration,pr-review,intent-workflow}/SKILL.md` | `/monorepo-harness-ci` · `/monorepo-harness-review` · `/monorepo-harness-intent` |
| Intent dispatch (`/monorepo-harness-intent-dispatch`) | `core/skills/intent-workflow/SKILL.md` "Workflow — Dispatch" + `core/scripts/tracker-issue.sh` | `/monorepo-harness-intent-dispatch` (skill reached by path — no new `opencode.jsonc` entry) · the epic and its child issues created inline |
| Knowledge base query/lint (`/monorepo-harness-kb-index`) | `core/scripts/kb-index.sh` (SQLite FTS5 cache) + `core/skills/knowledge-base/SKILL.md` | `/monorepo-harness-kb-index` → `.opencode/commands/monorepo-harness-kb-index.md` |
| Team registry (`/monorepo-harness-team`) | `core/scripts/team.sh` + `team-infer.sh` + `core/skills/team-registry/SKILL.md` | `/monorepo-harness-team` → `.opencode/commands/monorepo-harness-team.md` |
| Workspace AGENTS.md tree (`/monorepo-harness-init`) | `core/scripts/agents-tree.sh` + `core/skills/agents-init/SKILL.md` | `/monorepo-harness-init` → `.opencode/commands/monorepo-harness-init.md` |
| Worktrees (`/monorepo-harness-worktree`) | `core/scripts/worktree.sh` + `docs/worktrees.md` | `/monorepo-harness-worktree` → `.opencode/commands/monorepo-harness-worktree.md` |
| Self-improvement (`/monorepo-self-improve`) | `core/skills/self-improvement-workflow/SKILL.md` | `/monorepo-self-improve` command |

## Verify

```bash
bash .agents/monorepo-agents-harness/core/scripts/audit-install.sh
opencode --help >/dev/null 2>&1 && echo "opencode present"
```

The audit reports every missing or stale command file by exact path (it reads the same
`manifest.txt`), so it is the authoritative check. It additionally compares your root
`opencode.jsonc` (or `opencode.json`) `instructions` array against the adapter's, and reports any
`core/skills/*/SKILL.md` entry you are missing — the drift a `merge` row cannot prevent. Matching is
on the `core/skills/<name>/SKILL.md` suffix, so vendoring the bundle under a different prefix is
fine. Then start opencode and type `/monorepo-harness-spec` — the harness commands must register.

For the end-to-end memory-gate smoke test see `../../INSTALL.md` §5.

## Notes / semantic differences

- **The memory-gate is enforced only by the universal hard gate.** opencode cannot block its own
  stop, so `memory-gate.sh` as `.git/hooks/pre-commit` and/or a CI step (wired by
  `install-harness.sh`) *is* the enforcement. If that slot was already taken, the installer says so
  in its `Needs you:` list — act on it, or the gate is unenforced. It enforces the same build-stage
  rule as the other adapters, so committing after `-spec` or `-plan` passes.
- **No skill symlinks.** opencode reads the shared `SKILL.md` files through `opencode.jsonc`
  `instructions`, so there is nothing to link into a skills directory. The trade-off is that new
  shared skills are a manual merge on every upgrade instead of an automatic symlink — `audit-install.sh`
  Check 6 is what keeps that honest.
- **`--refresh`** re-applies only the copy rows and never touches `opencode.jsonc` — the mode a
  harness update runs (`core/skills/harness-update/SKILL.md` step 7.5).
