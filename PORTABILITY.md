# Cross-Agent Portability — core + adapters, and how to author a new one

The harness is agent-neutral by construction: **`core/` holds everything every agent shares**
(rules, templates, scripts, docs governance) and **`adapters/<agent>/` holds only the per-agent
enforcement wiring**. The bundle ships three adapters — `claude-code`, `opencode`, and `codex` — as reference
implementations. This guide explains the model and how to add your own agent.

## The golden rule (mandatory parity)

> **For every harness capability, the agent you install MUST have a live equivalent.** Never drop a
> capability because your agent lacks another agent's exact hook. If there is no direct equivalent,
> fall back to the **agent-agnostic row** (an `AGENTS.md` rule and/or the git/CI gate) so the
> capability is *preserved, not lost*.

## The three portability layers

| Layer | Portable? | How |
|---|---|---|
| **Instructions** (rules, workflow mandates) | ✅ Universal | `AGENTS.md` is read natively by Claude Code, opencode, Cursor, Codex, Zed, … Put the *rules* here — and only here (single source of truth). |
| **Templates** (plan/spec/memory, monorepo) | ✅ Universal | `core/skills/**/SKILL.md` files are plain markdown. They are installed into `.agents/monorepo-agents-harness/core/skills/` at install time and referenced through each agent's instruction mechanism. |
| **Enforcement** (hooks that remind/block) | ⚠️ Per-agent | `core/scripts/*.sh` implement the logic; each adapter wires them into the agent's hook/plugin API — or falls back to git/CI where the agent can't block. |

**Design principle:** push as much as possible into `core/` (universal), and keep the per-agent
adapter as thin as possible (only the enforcement the instructions can't guarantee).

## Capability matrix

| Harness capability | Core artifact | claude-code adapter | opencode adapter | codex adapter | Agent-agnostic fallback (always available) |
|---|---|---|---|---|---|
| Project instructions / rules | root `AGENTS.md` | native + root `CLAUDE.md` = `@AGENTS.md` pointer | native | native | `AGENTS.md` — read by most agents |
| Per-workspace working state (`session-log`/`lessons`/`todo` under `<ws>/.agents/`) | `core/workspace-agents-template/` + `core/scripts/scaffold-workspace-agents.sh` | `AGENTS.md` "Before You Start" mandate | same | same | `AGENTS.md` mandate (instruction-level → **universal**, no hook needed) |
| Plan/spec/memory templates | `.agents/monorepo-agents-harness/core/skills/agent-workflow/SKILL.md` | symlinked into `.claude/skills/` (auto-registered skill) | referenced via `opencode.jsonc` `instructions` | symlinked into `.agents/skills/` (auto-registered skill) | reference the shared runtime templates via your agent's instruction mechanism |
| **ADR capture** (architecture decisions → `adr/NNNN-*.md` inside the task dir, referenced from the spec's `## Architectural decisions`) | `.agents/monorepo-agents-harness/core/skills/adr-workflow/SKILL.md` + `core/scripts/task-state.sh check-adr` | symlinked into `.claude/skills/` (auto-registered skill) | referenced via `opencode.jsonc` `instructions` | symlinked into `.agents/skills/` (auto-registered skill) | `AGENTS.md` mandate + the `agent-workflow`/`pr-review` skill references (instruction-level) |
| **Tiered red-first rule** (`Tier: red-first` / `evidence-only` in the spec, verbatim failure under `4_verify.md`'s `## Red evidence`, advisory `check-red-evidence`) | `core/skills/agent-workflow/SKILL.md` + templates + `core/scripts/task-state.sh check-red-evidence` | `.claude/commands/monorepo-harness-build.md` runs the red step and the advisory; skill symlinked into `.claude/skills/` | `.opencode/commands/monorepo-harness-build.md` runs the red step and the advisory; skill via `opencode.jsonc` `instructions` | `.agents/skills/monorepo-harness-build/SKILL.md` runs the red step and the advisory; skill symlinked into `.agents/skills/` | follow the skill by hand and run `task-state.sh check-red-evidence <task_dir>` — the rule is instruction-level and the check is advisory/fail-open |
| Monorepo guidance | `.agents/monorepo-agents-harness/core/skills/monorepo/SKILL.md` | same as above | same as above | same as above | link from `AGENTS.md` |
| Plan/spec reminder (start of impl.) | root `AGENTS.md` "Before You Start" checklist + `core/scripts/checklist-reminder.sh` (extracts it at run time) | `PostToolUse[ExitPlanMode]` hook → `checklist-reminder.sh`; `/monorepo-harness-spec` runs it too | `/monorepo-harness-spec` runs `checklist-reminder.sh` (no hook) | `PostToolUse[update_plan]` hook + `SessionStart` reminder (prose) + `/monorepo-harness-spec` skill runs `checklist-reminder.sh` | `AGENTS.md` mandate + run `checklist-reminder.sh --text` by hand |
| Per-SDLC-stage commands (intent → spec → plan → build) | `core/skills/agent-workflow/SKILL.md` (stage entry points) + `core/scripts/task-state.sh` (read-only chain validation) + `core/scripts/tracker-issue.sh --show` | `.claude/commands/monorepo-harness-{spec,plan,build}.md` (`-spec` takes `[<intent.md>] [<phase-number> \| <task-issue-url>]`, guards multi-phase intents; hints in frontmatter) | `.opencode/commands/monorepo-harness-{spec,plan,build}.md` (`-spec` takes a phase number or task link and guards multi-phase intents) | `.agents/skills/monorepo-harness-{spec,plan,build}/SKILL.md` (`-spec` takes a phase number or task link and guards multi-phase intents) | run the `task-state.sh` checks and follow the stage phases by hand; use `tracker-issue.sh --show` to read a task link |
| **Memory-gate** (no finish without `3_memory.md`, plus `4_verify.md` when the spec's Test/verification plan is not N/A — enforced only on a task that reached the **build** stage, i.e. whose plan carries `build_started`) | `core/scripts/memory-gate.sh` (stage from `task-state.sh stage`; an unfinished build in another checkout of the repository is a warning, never a block) | `Stop` hook → script `--json` (**hard block**, and it stands down on `stop_hook_active`); `PreToolUse[Write\|Edit\|…]` → `hook-arm-build.sh` (arms the gate when implementation starts, in the checkout that holds the written file) | universal hard gate (git pre-commit / CI) | `Stop` hook → script `--json` (soft reminder); arming via the `update_plan` reminder (no file-write matcher) | **script default mode as git pre-commit / CI — hard block, universal** |
| Verifier subagent (produces the `4_verify.md` evidence) | `core/skills/agent-workflow/SKILL.md` Phase 4 | `.claude/agents/verifier.md` (isolated context, read-only) | — main session runs the same verification commands inline | — same as opencode | Universal: verification commands run in the main session per the skill's Phase 4 instructions — no capability lost, just no isolated context |
| Update check / upgrade | `.agents/monorepo-agents-harness/core/scripts/harness-update.sh` + `.agents/monorepo-agents-harness/core/skills/harness-update/SKILL.md` + `core/prompts/harness-update.md` (the paste-in prompt, single source) | `.claude/commands/monorepo-harness-update.md` → `/monorepo-harness-update` | `.opencode/commands/monorepo-harness-update.md` → `/monorepo-harness-update` | `.agents/skills/monorepo-harness-update/SKILL.md` → `/monorepo-harness-update` | paste the prompt in `core/prompts/harness-update.md`, or run `harness-update.sh check` directly and follow the skill by hand |
| Root `AGENTS.md` reconciliation (install + upgrade) | `.agents/monorepo-agents-harness/core/skills/agents-md-merge/SKILL.md` | performed by the active agent — no adapter wiring needed | same | same | run the skill's `git merge-file` one-liners by hand |
| Root `REVIEW.md` reconciliation (upgrade, issue #133) | `core/scripts/reconcile-review-md.sh` (moves the marker, else writes a proposal) + `core/skills/harness-update/SKILL.md` step 9.2 (approval) | performed by the active agent — no adapter wiring needed | same | same | run the script, then review the proposal |
| CI provider detection + `memory-gate.sh` integration (`/monorepo-harness-ci`) | `core/scripts/detect-ci-provider.sh` + `core/skills/ci-integration/SKILL.md` | `.claude/commands/monorepo-harness-ci.md` → `/monorepo-harness-ci` | `.opencode/commands/monorepo-harness-ci.md` → `/monorepo-harness-ci` | `.agents/skills/monorepo-harness-ci/SKILL.md` → `/monorepo-harness-ci` | run `.agents/monorepo-agents-harness/core/scripts/detect-ci-provider.sh --provider` directly and follow `core/skills/ci-integration/SKILL.md` by hand |
| PR review (`/monorepo-harness-review`; also applies the project's own code-review skills, issue #122) | `core/root-REVIEW.md` (installed policy) + `core/skills/pr-review/SKILL.md` + `core/scripts/build-review-tier.sh` (the end-of-build suggestion, issue #41) + `core/skills/pr-review/review-fix-loop.md` (the `--auto-fix` loop) + `core/scripts/review-fix-loop.sh` (its preflight, new-file check and security trigger, issue #77) + `core/scripts/project-skills.sh review` (see the security row) | `.claude/commands/monorepo-harness-review.md` → `/monorepo-harness-review` | `.opencode/commands/monorepo-harness-review.md` → `/monorepo-harness-review` | `.agents/skills/monorepo-harness-review/SKILL.md` → `/monorepo-harness-review` | follow `core/skills/pr-review/SKILL.md` by hand — it's plain `git diff` + `project-skills.sh review <base-ref>` + read/report, no agent-specific mechanism needed |
| Security review (`/monorepo-harness-security-review`; also applies the project's own security skills, issue #121) | `core/skills/security-review/SKILL.md` + `core/scripts/project-skills.sh security` (read-only; picks skills by frontmatter from the merge base, in `.agents/skills`, `.claude/skills`, `.codex/skills`, `.opencode/skill(s)` and the harness map) + `core/skills/pr-review/review-fix-loop.md` and `core/scripts/review-fix-loop.sh` (`--auto-fix`, with `decision-due` for security fixes, issue #124) | `.claude/commands/monorepo-harness-security-review.md` → `/monorepo-harness-security-review` | `.opencode/commands/monorepo-harness-security-review.md` → `/monorepo-harness-security-review` | `.agents/skills/monorepo-harness-security-review/SKILL.md` → `/monorepo-harness-security-review` | run `project-skills.sh security <base-ref>` and follow the skill by hand |
| Start from the default branch (`/monorepo-harness-spec` and intent capture without `--pr`: switch to the default branch and fast-forward it, stop when work could be lost, ask in a worktree; issue #123) | `core/scripts/sync-default-branch.sh` (every check and the only changes) + `core/skills/agent-workflow/SKILL.md` "Start from the default branch" | `.claude/commands/monorepo-harness-spec.md` and `-intent.md` run it; the worktree move is `/cd <path>` | `.opencode/commands/` same two; the move is `opencode "<path>"` | `.agents/skills/monorepo-harness-spec` and `-intent` run it; the move is `codex resume --all -C "<path>"` | run `core/scripts/sync-default-branch.sh` before writing the intent or spec |
| **Ask as a choice first** (a finite set of answers -> a selectable question, 2-4 options, recommended first; free text only for open values; no question when the answer does not change the outcome; issue #137) | `core/governance/rules/ask-as-choice.md` (the rule) + `core/root-AGENTS.md` Critical Gotcha 10 and Reference Map row; applied in `core/skills/intent-workflow/SKILL.md` steps 1/3/4 and the worktree questions | instruction-level: `AskUserQuestion` renders the choice list | instruction-level: the agent's selectable-question tool when it has one, else a numbered list | instruction-level: the agent's selectable-question tool when it has one, else a numbered list | follow the rule by hand: a numbered list in the reply, recommended option first |
| Intent capture + review + approve/reject from PR (`/monorepo-harness-intent`) | `core/governance/intents/` + `core/skills/intent-workflow/SKILL.md` + `core/scripts/kb-index.sh` (Capture/Review query `knowledge/` and record it in the intent's `## Prior art`) + `core/scripts/forge.sh create` (`--pr` opens the intent's PR; MCP/skill forges hand off the request at exit 3) + `core/scripts/forge.sh approve` (`--approve` submits a real review; MCP/skill forges hand off at exit 3) + `core/scripts/task-state.sh` `merge-intent-pr` (`--reject` swaps the gate for the file's own `status: rejected` + in-turn `--yes`; the approve route keeps the PR-approval gate and never lets the file substitute for it) | `.claude/commands/monorepo-harness-intent.md` → `/monorepo-harness-intent` | `.opencode/commands/monorepo-harness-intent.md` → `/monorepo-harness-intent` | `.agents/skills/monorepo-harness-intent/SKILL.md` → `/monorepo-harness-intent` | follow `core/skills/intent-workflow/SKILL.md` by hand — plain file read/write + the consent questions, plus native `git` branch/commit when the author approves them, and `task-state.sh merge-intent-pr [--reject] --yes` for the merge |
| Intent dispatch (`/monorepo-harness-intent-dispatch`) | `core/skills/intent-workflow/SKILL.md` "Workflow — Dispatch" + `core/scripts/tracker-issue.sh` (tracker inference via `--infer`, open-work check via `--list-open`, issue creation via `--create`, sub-issues via `--parent`) + `core/scripts/task-state.sh` (`merge-intent-pr`, gated on the developer's answer) | `.claude/commands/monorepo-harness-intent-dispatch.md` → `/monorepo-harness-intent-dispatch`; the epic and its child issues are created by the `.claude/agents/tracker.md` subagent | `.opencode/commands/monorepo-harness-intent-dispatch.md` → `/monorepo-harness-intent-dispatch`; the shared skill reaches opencode by path from the command, so no new `instructions` entry is needed | `.agents/skills/monorepo-harness-intent-dispatch/SKILL.md` → `/monorepo-harness-intent-dispatch`; the epic and its child issues are created inline in the main session (no subagent primitive) | run `tracker-issue.sh --create [--parent <n>]` directly and follow the skill's Dispatch section by hand — the consent questions, tracker inference, issue creation and the parent link are script- and instruction-driven, agent-agnostic |
| Changeset drafting (`/monorepo-harness-changeset`) | `core/skills/changeset-workflow/SKILL.md` + `core/scripts/draft-changeset.sh` (structured output, deterministic names, duplicate guard) | `.claude/commands/monorepo-harness-changeset.md` → `/monorepo-harness-changeset`; skill symlinked into `.claude/skills/` | `.opencode/commands/monorepo-harness-changeset.md` → `/monorepo-harness-changeset`; the shared skill reaches opencode only via the `instructions` entry in the project's own `opencode.jsonc` — a `merge` row an upgrade cannot rewrite, so `audit-install.sh` Check 6 reports it when missing | `.agents/skills/monorepo-harness-changeset/SKILL.md` → `/monorepo-harness-changeset`; skill symlinked into `.agents/skills/` | run `draft-changeset.sh --dry-run` directly and follow the skill by hand — the draft/revision/guard logic is script-driven, agent-agnostic |
| Self-improvement (`/monorepo-self-improve`) | `core/skills/self-improvement-workflow/SKILL.md` + project-owned `.agents/rules/*.md`, `.agents/skills/*/SKILL.md` and `.agents/self-improve-proposals/*.md` (declined/deferred reports) | `.claude/commands/monorepo-self-improve.md` → `/monorepo-self-improve`; skill symlinked into `.claude/skills/` | `.opencode/commands/monorepo-self-improve.md` → `/monorepo-self-improve`; the shared skill reaches opencode only via the `instructions` entry in the project's own `opencode.jsonc` — a `merge` row an upgrade cannot rewrite, so `audit-install.sh` Check 6 reports it when missing | `.agents/skills/monorepo-self-improve/SKILL.md` → `/monorepo-self-improve`; skill symlinked into `.agents/skills/` | follow `core/skills/self-improvement-workflow/SKILL.md` by hand — read lessons/memory/index, detect patterns, propose rules/skills, ask before writing |
| Team registry (`/monorepo-harness-team`, `.agents/team.yml`: people, IDs, roles, assignee routing; issue #55) | `core/scripts/team.sh` (read-only lookup, `lint`, `refs`) + `core/scripts/team-infer.sh` (read-only draft) + `core/skills/team-registry/SKILL.md` + `core/team/` (schema, template) + `tracker-issue.sh --assignee` + the intent skill's `team.sh whoami`/`resolve`/`assignee` steps | `.claude/commands/monorepo-harness-team.md` → `/monorepo-harness-team` | `.opencode/commands/monorepo-harness-team.md` → `/monorepo-harness-team` | `.agents/skills/monorepo-harness-team/SKILL.md` → `/monorepo-harness-team` | run `team.sh`/`team-infer.sh` directly and follow `core/skills/team-registry/SKILL.md` by hand — lookup is script-driven and agent-neutral; setup writes only on an explicit yes |
| Workspace AGENTS.md tree (`/monorepo-harness-init <ws> [--audit]`: survey, candidate map, approval, nested `AGENTS.md` + symlinks, lint; issue #71) | `core/scripts/agents-tree.sh` (`survey`/`candidates`/`lint` read-only; `link` only creates missing symlinks) + `core/skills/agents-init/SKILL.md` | `.claude/commands/monorepo-harness-init.md` → `/monorepo-harness-init` | `.opencode/commands/monorepo-harness-init.md` → `/monorepo-harness-init` | `.agents/skills/monorepo-harness-init/SKILL.md` → `/monorepo-harness-init` | run `agents-tree.sh` directly and follow `core/skills/agents-init/SKILL.md` by hand — the mechanics are script-driven; nothing is written before the map is approved |
| Worktrees (`/monorepo-harness-worktree`: one root outside the repo, `~/.harness-worktrees/<repo-id>/<slug>`, shared by every adapter; `path`/`create`/`setup`/`list`/`remove`/`prune`; project-owned `.agents/worktree-copy.txt` + `.agents/worktree-setup.sh` after `create`; issues #85, #88) | `core/scripts/worktree.sh` (owns the path and every safety rule; git is the only record) + `docs/worktrees.md` | `.claude/commands/monorepo-harness-worktree.md` → `/monorepo-harness-worktree` | `.opencode/commands/monorepo-harness-worktree.md` → `/monorepo-harness-worktree` | `.agents/skills/monorepo-harness-worktree/SKILL.md` → `/monorepo-harness-worktree` | run `core/scripts/worktree.sh` directly — the command adds nothing the script does not do |
| Knowledge base (Karpathy "LLM Wiki": compiled repo-root `knowledge/`, task-end incremental ingest, ranked query + link lint) | `core/skills/knowledge-base/SKILL.md` + `core/knowledge-template/` (seed) + `core/scripts/kb-ingest.sh` + `core/scripts/kb-index.sh` (gitignored `knowledge/.index.sqlite` FTS5 cache; grep fallback) + `task-state.sh check-kb` + `task-state.sh check-plan`/`check-chain` (advisory `- KB:` prior-art trace) | `-spec`/`-plan` step 3/4 run `kb-index.sh query` (KB read); `-build` step 6 runs `kb-ingest.sh` (KB write); `/monorepo-harness-kb-index` → `.claude/commands/monorepo-harness-kb-index.md`; skill symlinked into `.claude/skills/` | `-spec`/`-plan` step 3/4 run `kb-index.sh query` (KB read); `-build` step 6 runs `kb-ingest.sh` (KB write); `/monorepo-harness-kb-index` → `.opencode/commands/monorepo-harness-kb-index.md`; the shared skill reaches opencode only via the `instructions` entry in the project's own `opencode.jsonc` — a `merge` row an upgrade cannot rewrite, so `audit-install.sh` Check 6 reports it when missing | `-spec`/`-plan` step 3/4 run `kb-index.sh query` (KB read); `-build` step 6 runs `kb-ingest.sh` (KB write); `/monorepo-harness-kb-index` skill → `.agents/skills/monorepo-harness-kb-index/SKILL.md`; skill symlinked into `.agents/skills/` | run `kb-ingest.sh <task_dir>` / `kb-index.sh query|rebuild|links` directly and follow the skill by hand — the ingest/index/lint logic is script-driven, agent-agnostic, and the `check-kb` gate is the same universal hard gate as the memory-gate |
| Slash commands | — | `.claude/commands/**/*.md` (subdir = namespace). `argument-hint` in frontmatter (claude-code only). | `.opencode/commands/**/*.md` (flat filename or subdir = command ID). No `argument-hint` key (unsupported). | `.agents/skills/**/*.md` auto-register as slash commands. No `argument-hint` key (unsupported). | n/a (agent-specific convenience) |

**Argument hints (issue #49):** Claude Code command frontmatter may declare `argument-hint`; opencode
commands and Codex skills have no equivalent field, so the harness adds none there and a repo-local
test enforces the boundary.

### Semantic differences you must not paper over

- **Hard block vs. soft reminder.** claude-code's `Stop` hook can *refuse to let the agent stop*.
  opencode has no stop hook that can block, so it relies entirely on the universal hard gate.
  Codex's `Stop` hook is advisory: it can surface a `systemMessage` but cannot reject the turn.
  → The **universal hard gate is `core/scripts/memory-gate.sh`** wired as a git pre-commit hook
  and/or CI step. Install it for *every* agent whose stop you cannot block (and it's a good
  belt-and-braces even for claude-code).
- **A pointer file must actually import `AGENTS.md`.** Claude Code reaches the single source of truth
  through the root `CLAUDE.md`'s `@AGENTS.md` import; a project that keeps its own `CLAUDE.md` without
  that line gets none of `AGENTS.md` — no checklist, no gotchas, no KB-first rule. The adapter never
  overwrites the file (`tmpl` row), so the import is *verified* instead: `audit-install.sh` reports a
  `tmpl`/`merge` file that is missing the import its shipped template carries, and
  `install-adapter.sh` names the one-line fix. Detection is template-driven, so a future
  pointer-based adapter is covered with no change to `core/`.
- **Pointer files are one list, `.agents/pointers.txt`** (issue #115): one plain file name per line, read
  by `agents-tree.sh` `survey`, `link` and `lint`. No file means `CLAUDE.md` only; `GEMINI.md` exists only
  when listed. An adapter whose agent needs a pointer file adds a `pointer <name>` manifest row
  (claude-code: `pointer CLAUDE.md`); `audit-install.sh` reports a list that leaves it out.
- **The start-of-task reminder is the root `AGENTS.md` checklist, read at run time.** The
  "Before You Start" reminder is never a hand-copied list: `core/scripts/checklist-reminder.sh`
  extracts the `## Before You Start — Mandatory Checklist` section from the installed root
  `AGENTS.md` and emits it (Claude hook JSON by default, plain markdown with `--text`). The
  claude-code `ExitPlanMode` hook calls it, and every adapter's `-spec` stub runs it at the start of a
  task — so the reminder cannot drift from the single source, and a consumer's own edit to their root
  `AGENTS.md` checklist shows up with no code change. Fail-open: a missing `AGENTS.md`, a missing
  section, or a missing `jq` prints nothing and exits 0. On Codex the `update_plan`/`SessionStart`
  prose reminders are unchanged; the `-spec` skill carries the checklist there.
- **The knowledge-base query is recorded in the plan, and checked advisably.** Phase 1's mandatory
  `kb-index.sh query` leaves its trace as a `- KB:` line in `2_plan.md`'s `## Related prior work`
  (`- KB: [[<page>]] (knowledge/…)` or `- KB: no relevant pages`). `task-state.sh check-plan` and
  `check-chain` print an advisory (never a failure) when it is missing, and the `pr-review` skill
  raises a Nit. Universal and agent-agnostic: it lives in the shared template, script and skill, so
  no adapter wiring is needed and no agent can drift. Fail-open, so a plan written before the
  convention is never blocked.
- **Worktree access differs per agent; the location does not.** Every adapter gets the same root
  (`~/.harness-worktrees/<repo-id>/<slug>`, from `core/scripts/worktree.sh`), and a new session
  started inside a worktree needs no setup anywhere. Claude Code and Codex key trust to the main
  repository. Moving work into a worktree needs no setting either, and the developer decides it:
  `/cd <path>` (Claude Code), `codex resume --all -C "<path>"` (Codex), `opencode "<path>"`
  (OpenCode, a new session). Only Claude Code can also move itself, with its `EnterWorktree` tool
  after one yes (issue #125); the other agents have no such tool, so the developer runs the command.
  Editing a worktree while the session stays in the main checkout needs
  `--add-dir` on Claude Code and Codex, and Codex's sandbox blocks `.git` writes in every checkout.
  These are documented in `docs/worktrees.md`, never written into a project's settings, and the root
  is never moved into the repository to avoid them.
- **Manual plan/spec build fallback.** Any agent that lacks an `ExitPlanMode` hook (or where the
  automatic reminder is missed) can fall back to the `/monorepo-harness-spec` and
  `/monorepo-harness-plan` commands to drive the same `agent-workflow` spec/plan creation steps,
  before the first implementation Edit/Write. `/monorepo-harness-build` then runs the implementation
  and writes memory/verify. Each stage gates its input via `core/scripts/task-state.sh` before
  acting (`-spec` requires an approved intent when a path is given; `-plan` validates the spec and
  asks about plan mode; `-build` validates the whole chain).
- **Plan-mode detection is per-agent.** `/monorepo-harness-plan` must know whether the session is in
  plan mode. This is not scriptable — each stub relies on the model's own knowledge of its active
  mode, then asks for consent ("Enable plan mode?") when it is not in plan mode, proceeding without
  it if the user declines. The `--no-plan-mode` flag skips that question (a no-op when already in
  plan mode). The yes/no semantics and the flag are identical across agents; only the model's
  self-reporting differs.
- **No `ExitPlanMode` tool on Codex.** Codex toggles plan mode with the `/plan` slash command; the
  closest local function tool is `update_plan`, so the Codex adapter uses `PostToolUse[update_plan]`
  for the plan→spec reminder. The root `AGENTS.md` mandate remains the universal fallback.
- **Arming the gate when implementation starts without `-build`.** The memory-gate enforces only a
  task whose plan carries `build_started` (see *The universal hard gate*). `-build` writes that field
  itself, so the ordinary path needs nothing; an implementation that begins straight out of plan mode
  is armed by `core/scripts/hook-arm-build.sh` on the agent's first write outside the artifacts
  directory. The hook arms only a plan **in the workspace being written to** (the workspace is the
  path in front of the task's own `.agents/artifacts/`) and only among plan-stage task dirs **from today or yesterday** that
  have no `3_memory.md`; if there is already a build in flight in that workspace, the hook will not arm a second
  task — the same scope the gate itself enforces, so a write in `apps/docs` can never arm an `apps/api` task,
  nor a fresh write arm a task opened months ago.
  The **capability** (a plan-mode-exit build is still gated) is identical everywhere and
  the script is agent-neutral; only the *trigger* differs: claude-code wires it as a
  `PreToolUse[Write|Edit|MultiEdit]` hook, while codex — whose hook matchers on file writes cannot be
  verified from the harness — names the `mark-build` command in the same `update_plan` reminder that
  already asks for the spec and plan. An agent with neither must run `task-state.sh mark-build
  <task_dir>/2_plan.md` before its first implementation write; that is the fallback, and the root
  `AGENTS.md` mandate remains the universal last resort.
- **Codex slash commands come from skills.** Codex does not support user-defined slash commands
  directly; skills under `.agents/skills/` auto-register and appear in the slash list. The harness
  update check therefore ships as the skill `.agents/skills/monorepo-harness-update/SKILL.md`, which
  is why the same `/monorepo-harness-update` name works on all three agents. It applies the prompt
  in `core/prompts/harness-update.md` and then defers to `core/skills/harness-update/SKILL.md`; an
  agent with no adapter pastes that same prompt instead.
- **CI integration is tiered by provider, not by agent.** GitHub Actions supports independent
  workflow files, so `/monorepo-harness-ci` writes a new, dedicated one after consent. GitLab,
  Bitbucket Pipelines, and CircleCI each read exactly one pipeline file, so the skill only shows the
  matching snippet and where to paste it — it never edits those files itself, on any agent.
- **PR review is a report, not a service, on every agent.** `/monorepo-harness-review` never posts
  to a PR platform, tags comments, or merges/approves anything, on claude-code, opencode, or codex
  alike — that's deliberately left to platform-specific products (Claude Code's own Code Review,
  `claude-code-action`, or equivalents), which the harness does not commit to. The opt-in
  `--auto-fix` loop (issue #77; also on `/monorepo-harness-security-review`, issue #124) is the same
  on every agent: it fixes, verifies and commits **locally** in bounded rounds. Both commands follow
  one text, `core/skills/pr-review/review-fix-loop.md`, and its hard checks (clean-tree preflight, new
  non-test file, security-pass trigger, decision paths) are the agent-neutral
  `core/scripts/review-fix-loop.sh` — it still never pushes, comments, merges or approves.
- **The end-of-build review is a suggestion, on every agent.** `/monorepo-harness-build` ends by
  running the agent-neutral `core/scripts/build-review-tier.sh` and pointing the developer at
  `/monorepo-harness-review` (issue #41): a one-line suggestion when the change is simple (≤3 changed
  files, no architectural signal), a direct question when it is comprehensive. The helper is plain
  `git` + file reads, so the step is identical on claude-code, opencode and codex, and it never
  blocks a task from closing.
- **No subagent primitive on opencode/codex.** Only claude-code has an isolated-context subagent
  mechanism (`.claude/agents/*.md`). The `verifier` subagent is a claude-code-only convenience, not
  a capability the other two agents lack outright: `agent-workflow` SKILL.md Phase 4's verification
  instructions are agent-neutral, so opencode/codex sessions run the same commands inline in the
  main session — the *capability* (verification before `4_verify.md`) is universal; only the
  *isolated-context delivery mechanism* is claude-code-specific.
- **ADR capture is instruction-level, not a stage command.** The `adr-workflow` skill triggers
  automatically via its description and the explicit `agent-workflow` Phase 1/2 references, so it
  ships as a registered skill (claude-code symlink, codex symlink) or an `opencode.jsonc`
  `instructions` entry — never as a `/monorepo-harness-adr` command. On codex it still *appears* in
  the slash list because codex auto-registers every `.agents/skills/*` as a slash command; invoking
  it manually just runs the same workflow. Validation (`check-adr`) is a return-0-or-1 read-only
  check the review skill shells out to — no agent-specific mechanism involved.
- **Intent capture can open its own PR on any agent.** `/monorepo-harness-intent --pr [--draft]` is the
  author's consent to branch, commit, push and open the pull request: the agent pushes
  `intent/<slug>` with `git push -u`, `core/scripts/forge.sh create` opens the PR (cli/rest; MCP/skill
  forges hand off the whole request at exit 3, no mechanism prints a new-PR link plus the title and
  description to copy) and `pr:` is recorded in a second commit. It is never a review decision. Drafts need a forge with a draft state;
  Bitbucket exits 3 and the agent asks before opening a normal PR.
- **Intent approve/reject works from a PR link on any agent.**
  `/monorepo-harness-intent --approve <PR-url>...` records `status: approved` plus one `## Review`
  section on each PR's own branch, submits a real approving review through `core/scripts/forge.sh
  approve` (cli/rest; MCP/skill forges hand off at exit 3 and the approval is never inferred from
  the file), and merges through `task-state.sh merge-intent-pr --yes` only on a separate consent and
  only when the PR carries a real approving review. The one other way through is self-approval
  (issues #135, #141): a project that sets `self_approval: true` in `.agents/tracker.md` by hand, or
  one intent captured with `/monorepo-harness-intent --self-approval`, where `forge.sh self-approval`
  confirms the PR author is the logged-in user and the PR changes intent files only, skips the forge
  review and records `Notes: self-approved`; any other `tracker.md` value forbids both, and the gate never merges on a file
  line alone. The same
  shape as reject: consent questions, batch reporting with partial truth, no write without an in-turn
  yes, and stopping to hand off to `/monorepo-harness-intent-dispatch` rather than running dispatch
  inline.
- **Intent reject works from a PR link, and its merge never reads a PR approval, on any agent.**
  `/monorepo-harness-intent --reject <PR-url>...` (the "Workflow — Reject" section of
  `intent-workflow/SKILL.md`) records `status: rejected` plus one `## Review` section on each PR's
  own branch and merges through `task-state.sh merge-intent-pr --reject`, whose gate is the
  intent file's own `status: rejected` plus the developer's in-turn `--yes` — a PR approval is
  expected to be absent and is never consulted. Same consent shape everywhere: one question for
  reject+commit+push, a separate one for the merge.
- **Intent dispatch opens issues; it never implements, and it never writes a task artifact, on any
  agent.**
  `/monorepo-harness-intent-dispatch` checks the approval — an approving review on the intent's PR
  first, the intent file's own `status:` second — records it, confirms the workspace scope, splits
  the intent into 3-5 phases, records the developer's sign-off, **checks whether that work is already
  open on the tracker** (and asks before filing it anyway), then — at two or more phases only — asks
  whether to group them under one **parent epic issue**, opens that epic and files every phase as its
  sub-issue, then **asks whether to merge the intent's PR** and merges it only on a yes. A single
  phase gets no epic, no extra question and no extra issue. It writes no
  `task_<date>_<slug>/`, no `0_intent.md`, no `1_spec.md`, no `2_plan.md` and no `index.md` row:
  `/monorepo-harness-spec` and `/monorepo-harness-plan` own those, one task at a time, so the plan
  approval and the work that follows it never happen in the same turn. The consent steps write nothing
  else either — the found issues, the epic decision and the merge outcome are reported, not recorded;
  the only other thing dispatch appends is the intent's `## Dispatch` block, one per run, listing the
  keys the creates returned. All five mechanics are script-driven and therefore byte-identical across
  agents: the approval check
  (`task-state.sh check-intent-approved`, with the PR's reviewer and date, read through
  `core/scripts/forge.sh`), the open-work read (`tracker-issue.sh --list-open`, also through
  `forge.sh`), issue creation (`tracker-issue.sh --create`, GitHub Issues via `gh`, with `--parent` for
  a sub-issue) and the merge
  (`task-state.sh merge-intent-pr`, which re-checks the approval itself and merges with a merge
  commit only). Only the delivery differs — claude-code dispatches the `tracker`
  subagent, opencode and codex run the same scripts inline, per the "no subagent primitive" note
  above.
- **The epic decision is identical on every agent, and a sub-issue is a real link everywhere.**
  "Start these N phases under an epic?" is asked inside the step 5 sign-off table, only at N >= 2, with
  `yes` / `no epic` / `edit` / `fewer` on the table on all three agents. The epic is an ordinary issue
  (no special mode, no new script) and the phases link to it with `tracker-issue.sh --create --parent`,
  which GitHub renders as a parent/child relation. A re-run reuses the epic named in the intent's
  newest `## Dispatch` block, and an open-work match becomes the epic only when the developer nominates
  it in the current turn — the automatic-dedupe prohibition is unchanged. When the epic cannot be
  created (`jira`/`linear`, no `gh`, or a `gh` too old for `--parent`) the phases are filed flat and the
  report says so; grouping is never worth blocking the work for.
- **The dispatch consent questions are identical on every agent, and the merge is the same
  decision everywhere.** "This work may already be open — create these phases anyway?" is asked
  against `tracker-issue.sh --list-open` on all three; matches are shown, never auto-deduplicated, and
  nothing is created without a yes. "Merge the intent PR (#N) now?" is asked last, after every issue
  key is reported, and only a yes runs `merge-intent-pr --yes`. There is no agent variance to reason
  about: the scripts, the questions and their wording are the shared skill's, so the same consumer
  project gets the same questions in the same order on claude-code, opencode and codex. The
  refusal to merge an unapproved PR, to pass `--admin`, or to delete the branch is a script fact, not
  an instruction an agent can forget.
- **No credential is ever installed, asked for, or stored, on any agent.** The harness uses whatever
  the developer already has: `gh auth` / `glab auth status` / an authenticated `tea` / `bb`, or a
  token the project **already exports** (`GITHUB_TOKEN`, `GITLAB_TOKEN`, `BITBUCKET_TOKEN`,
  `GITEA_TOKEN`) which `forge.sh` reads from the environment and never writes, stores or prompts for.
  If none of those reach the forge, the read reports UNKNOWN and the command fails open with
  paste-ready text. Linear/Jira need an MCP server or token that the **developer** installs; the
  harness ships neither. Issue **creation** is still GitHub-only in this version — being able to
  *read* a GitLab board is not a licence to *write* to one.
- **`forge.sh` is agent-agnostic too, and that is the point.** The PR's forge is decided by the ref's
  own host, then `.agents/tracker.md`'s `forge:`, then the `origin` remote — never by assuming
  GitHub — and every mechanism is probe-verified with a real read before any write is considered. The
  ladder is a project CLI, then REST, then a project MCP server or skill. A shell script cannot call
  an MCP tool, so that last rung is a **handoff**: `forge.sh` names the config file and the server,
  and the agent makes the call with its own tools under the same approval rule. The result is the
  same on claude-code, opencode and codex, and an agent that forgets the rule still cannot merge
  anything, because the gate is a script fact and not an instruction.
- **Which tracker a project uses, and refusing the harness repo, is identical on every agent.** The
  inference (`tracker-issue.sh --infer`, from the *consumer's* `origin` remote), the confirmation
  question, and the project-level cache (`<repo-root>/.agents/tracker.md`) live in
  `core/scripts/tracker-issue.sh` and the shared skill, so there is no per-agent variance to reason
  about: the same consumer project resolves the same platform on claude-code, opencode and codex. The
  script refuses the harness's own repository as an issue target on every path (`--repo`, the cached
  target, the `origin` default, in `--dry-run` as well as `--create`), and neither the skill nor the
  `tracker` subagent may offer it as a choice. Only the *delivery* of the script call differs —
  claude-code uses the `tracker` subagent, opencode and codex run it inline, per the note above.
- **Changeset bumps are user policy on every agent.** `/monorepo-harness-changeset` proposes bump
  levels from a heuristic, but the package list, each bump, and the summary are always confirmed by
  the user before `draft-changeset.sh --write` runs. There is no per-agent variance here: on every
  adapter the consent loop is identical, only the entry-point mechanism differs. The underlying file
  production (`draft-changeset.sh`) is script-driven and agent-neutral, so the agent-agnostic
  fallback (run the script by hand) produces byte-identical output.
- **Knowledge-base ingest is task-end + gate-driven on every agent.** `kb-ingest.sh` performs the
  deterministic parts (structure, catalog rows, log entry, ADR copies, page skeletons); the prose is
  authored by whichever agent ran `-build`. The `check-kb` gate is wired into
  `core/scripts/memory-gate.sh` — the same universal hard gate as memory/verify — so every adapter
  (or no adapter) enforces "write memory ⇒ the compiled KB is current too." The **read** side is
  reached from the stage stubs: `-spec` and `-plan` name the Phase 1 check 1 query
  (`kb-index.sh query`) before writing their artifact, so the KB is no longer write-only from the
  stage commands' point of view.
- **The knowledge index has no agent-specific wiring at all.** `kb-index.sh` builds a gitignored
  SQLite FTS5 cache over `knowledge/` (BM25-ranked queries, `snippet()`, one-SQL orphan/broken-link
  lint), self-heals staleness before answering, and the `.gitignore` line that keeps the cache out
  of commits is merged into the consumer's root `.gitignore` by `install-harness.sh` and checked by
  `audit-install.sh`. Adapters only add the thin `/monorepo-harness-kb-index` entry point; without
  `sqlite3`/FTS5 the script exits non-zero after one warning and every agent's skill falls back to
  `index.md` + grep, so no capability is lost on a machine without FTS5.

## Authoring a new adapter

1. **Read the matrix column for your agent.** For each capability, decide: native mechanism, or
   fallback row?
2. **Instructions:** ensure the agent reads root `AGENTS.md` (native in most). If your agent uses a
   different file (e.g. `.cursor/rules`), make that file a thin pointer to `AGENTS.md` — never a
   copy of its content.
3. **Templates:** reference `.agents/monorepo-agents-harness/core/skills/**/SKILL.md` through the
    agent's instruction/config mechanism. If the agent requires physical presence for
    auto-registration (claude-code does), symlink the shared runtime skill into the agent's skill
    directory rather than copying it.
4. **Enforcement:** wire `core/scripts/memory-gate.sh` into the agent's hook/plugin API if it has
   one; otherwise install the git/CI gate. The script is fail-open and dependency-light (`git` +
   coreutils; `--json` output mode for agents needing structured hook output). The update check
   needs only a thin entry point: copy a command/skill that applies
   `core/prompts/harness-update.md` and defers to `core/skills/harness-update/SKILL.md` (see the
   three existing ones), or point users at that prompt when the agent has no command mechanism.
5. **Package it** as `adapters/<your-agent>/` with a `manifest.txt` — one `copy`/`link`/`merge`/`tmpl`
   row per file the adapter installs (a `retire` row for one a later release drops, a `pointer` row for a pointer file its agent needs), which is what `core/scripts/install-adapter.sh` executes and
   `core/scripts/audit-install.sh` verifies. Never describe a copy step in prose (`adapters/AGENTS.md`
   rule 4). Add the agent to the `for agent in ...` loop in `audit-install.sh`, then write an
   `INSTALL.md` (≤100 lines: prerequisites, the one install command, the "what maps to what" table,
   verification, semantic-difference notes) and a `README.md` (user guide: commands, workflow,
   notes). Open a PR — new adapters are the intended growth path of this bundle.

## The universal hard gate (every agent, or none)

`core/scripts/memory-gate.sh` fails when a task dir that reached the **build** stage is missing its
spec (`1_spec.md`, or legacy `2_spec.md`) / `3_memory.md` / `4_verify.md`. The stage is not guessed:
`task-state.sh stage` answers `build` exactly when the task's plan carries `build_started`, the field
`/monorepo-harness-build` writes (via `task-state.sh mark-build`) before it implements anything. A
spec-only, plan-only or research-only task therefore ends without a block, which is what keeps
`/monorepo-harness-spec` and `/monorepo-harness-plan` usable as the stage boundaries they are.

The same script is the stop-hook side of the gate: in `--json` mode it also reads the hook's own
`stop_hook_active` flag, so a block can never repeat itself on the retry. It depends only on `git` +
coreutils (+ `jq` for the JSON mode), so it works with any agent — or none.

```bash
# as a git pre-commit hook
ln -s ../../.agents/monorepo-agents-harness/core/scripts/memory-gate.sh .git/hooks/pre-commit
chmod +x .agents/monorepo-agents-harness/core/scripts/memory-gate.sh
# …or as a CI step
bash .agents/monorepo-agents-harness/core/scripts/memory-gate.sh
```

Keep the pre-commit hook a symlink. The gate follows it and loads its helper scripts from the bundle
the link points into, so a commit in a linked worktree runs the main checkout's bundle, not the
committed branch's ([docs/worktrees.md](docs/worktrees.md#what-an-unreviewed-branch-controls)). When
the project already has a pre-commit hook, add this line to it instead:

```bash
bash "$(git rev-parse --git-common-dir)/../.agents/monorepo-agents-harness/core/scripts/memory-gate.sh"
```

This is what makes the memory-gate real on agents that cannot block their own stop.
