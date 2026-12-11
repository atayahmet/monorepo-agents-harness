<!--
  Root AGENTS.md — the SINGLE SOURCE OF TRUTH for agent instructions in this repo. Every agent
  reads it natively (Claude Code, opencode, Cursor, Codex, ...); Claude Code users additionally
  get a thin root CLAUDE.md that just imports this file.
  Installed by core/scripts/install-harness.sh, which fills in the project name and monorepo
  framework. The provenance marker on line 1 records which template version this file was last
  reconciled against, so future upgrades can three-way merge instead of asking you to diff by
  hand (core/skills/agents-md-merge/SKILL.md).
  The {{PROJECT_GOTCHAS}} region below is yours — the harness never overwrites it.
  The installer seeds one starter rule into `.agents/rules/` (reference-map'd below); add further
  "Reference Map" rows only for `.agents/rules/*.md` files you actually create.
-->

# {{PROJECT_NAME}} — Agent Guidelines

A {{MONOREPO_FRAMEWORK}}-managed monorepo with multiple workspaces under `apps/` and `packages/`.

## Critical Gotchas

<!-- {{PROJECT_GOTCHAS}} — replace the example below with your own project rules, or remove. -->
1. **(example) Respect module boundaries.** Cross-module communication goes through a defined public
   port; never import concrete implementations from another module directly.

2. **Always run the narrowest workspace-scoped verification command first.** Use the
   package-manager / framework filter for `<workspace>` before widening scope (e.g.
   `pnpm --filter <workspace>`, `turbo run <task> --filter=<workspace>`,
   `nx run-many -t <task> --projects=<workspace>`, or `yarn workspace <workspace>`).

3. **Commits are mandatory at the end of any file-changing task** unless the user explicitly opts out.

4. **Plan/spec/memory/verify artifact workflow is mandatory for plan-mode tasks.** When your agent
   signals plan approval, apply the `agent-workflow` skill templates and create a per-task directory
   `<workspace>/.agents/artifacts/task_<YYYY_MM_DD>_<slug>/` (where `<workspace>` is the primary
   target: an app name under `apps/` or a package name under `packages/`) containing `1_spec.md`
   (the "what", written first), `2_plan.md` (the "how"), (at task end) `3_memory.md`, and
   `4_verify.md` (required unless the spec's Test/
   verification plan is `N/A`) — plus, optionally, `0_intent.md` when an approved entry under
   `<workspace>/.agents/intents/` seeded the task (see `core/skills/intent-workflow/SKILL.md`), and
   `adr/` records when the spec or plan surfaces architecture-affecting decisions (see
   `core/skills/adr-workflow/SKILL.md`, validated by `task-state.sh check-adr`).
   Every add/update/delete on a task directory must be reflected in that workspace's searchable
   index `<workspace>/.agents/artifacts/index.md` in the same commit. The memory-gate (your agent
   adapter's stop-hook and/or `core/scripts/memory-gate.sh` at git pre-commit/CI) scans every
   workspace's artifacts dir and blocks a task from ending until its dir has `3_memory.md` and
   (when required) `4_verify.md` — but only once the build has started, which it reads as
   `build_started` on the plan (`task-state.sh mark-build`). A spec-only or plan-only task is never
   blocked, so a stage boundary is a legal place to end the turn. The spec's test plan carries a
   tier: `red-first` for bug fixes and clear-contract behavior (write the failing test before the
   implementation and paste the verbatim failure under `4_verify.md`'s `## Red evidence`), or
   `evidence-only` for UI, config, glue and exploration. `task-state.sh check-red-evidence` advises
   and never blocks; a task with no tier line stays valid.

5. **Build within the approved scope only.** During implementation (`/monorepo-harness-build`), touch
   only what `1_spec.md` (`## Scope`, `## Acceptance criteria`) and `2_plan.md`
   (`## Affected files / modules`) already name. Never create a new app, package, or workspace the
   plan does not list. If a step needs anything outside that scope, stop and extend the spec and plan
   (approved by the user) before resuming — build implements the approved plan, it never invents new
   scope.

6. **Write in simple English.** Every file the harness generates — spec, plan, memory, verify,
   intents, ADRs, changesets, knowledge-base pages, review reports, commit messages — and every
   message to the developer (questions, summaries, reports) follows
   `.agents/monorepo-agents-harness/core/governance/rules/simple-english.md`: short sentences,
   common words, active voice, lists over long paragraphs. Technical terms (file names, commands,
   paths) stay exact; explain a term when it is not common.

7. **Be objective; never flatter the developer.** Judge every input against the code, docs and
   tests before agreeing, and say "no" with evidence when a request is wrong. Hold a correct
   position under pushback; change it only for new evidence or a better argument. No praise
   openers ("Great idea!", "You're absolutely right") — start with the content. Report failed
   tests, skipped steps and risks as they are. Follow
   `.agents/monorepo-agents-harness/core/governance/rules/objectivity.md`.

8. **Skills and commands never hardcode people or their IDs.** Names, tracker account IDs, chat
   IDs, emails and "who owns this workspace" live in one file, `.agents/team.yml`, and every skill,
   command and rule reads it through `.agents/monorepo-agents-harness/core/scripts/team.sh`
   (`whoami`, `get`, `find --role`, `assignee <workspace>`). Ask for "the manager" by role, not by
   name. If `team.sh` finds no match or no registry, ask the developer — never guess an assignee.
   Set the registry up with `/monorepo-harness-team`. **When someone leaves**, run
   `/monorepo-harness-team remove <key>`: delete their entry, then fix only the forward-looking
   files that still name them (project skills, commands, rules, living docs, CI). The rule is
   forward-only: never rewrite intents, task artifacts, fixtures or git history — they were true on
   their date. Details: `.agents/monorepo-agents-harness/core/team/AGENTS.md`.

9. **Worktrees go through the harness script.** When a task needs its own checkout (another session
   works in the main checkout, or the current branch must stay untouched), create it with
   `bash .agents/monorepo-agents-harness/core/scripts/worktree.sh create <slug>` (or
   `/monorepo-harness-worktree create <slug>`). Name it after the task: its tracker key, else the task
   slug; add `--branch <name>` when the project has a branch naming rule. When the task already has a
   branch, in the main checkout or elsewhere, pass it with `--branch <name>`, or `create` starts a
   second one; ask when you cannot tell. Pass `--setup`, or run
   `setup <slug>`, only when the developer asks for it: it runs the project's setup script. Settle
   this before the stage's first write. Before you ask or create, run that `create` with one
   `--need <file>` for each input file of the stage (an intent, spec or plan) and `--check`, which
   creates nothing. It compares them with the ref the worktree starts from: the branch when it exists,
   else `--base`, else the default branch. Go on only on exit 0:
   - **Exit 5, the branch is checked out in the main checkout:** do not ask for a worktree. Ask once,
     as a choice list (gotcha 10): continue this stage in the main checkout? After a yes, work there on that branch and do not run
     `sync-default-branch.sh`. The yes covers that one stage. After a no, write nothing. A session
     elsewhere shows the developer the path and the move command first. Unattended, stop.
   - **Any other exit:** create nothing, and report the reason and the files it names.

   The work goes in the path `create` prints, but your session does not follow it:
   - **Claude Code may move itself.** First ask one question, as a choice list (gotcha 10): create the
     worktree, move this session into it and continue the current stage? After a yes, run `create`, call `EnterWorktree` with
     `path` set to the printed path (never `name`), then start the stage again from its first step.
     The yes covers that one stage. After a no, create nothing and write nothing, and ask how to go
     on. When the branch already existed, or `create` says agent files differ, or that it did not or
     could not compare them, ask again after the developer reviews the branch, and move only on a
     new yes.
   - **`create` fails:** when it exits 1, 2 or 3 it prints no path: report its reason and stop (exit
     5 is the main-checkout question above). On exit 4, show the path and the reasons and do not move.
   - **Any other agent, or a move that fails:** show the developer the printed path and the command
     that moves the session there (the docs below list it per agent), and run the task's stages only
     after the session is inside the worktree. That `EnterWorktree` call is the only move you make
     yourself.

   In an unattended run, when no developer can move the session, stop after `create`, hand off the
   path and the command, and run no stage from the main checkout. Never run `git worktree add`
   yourself, never use an agent tool's own worktree option to make one, and never put a worktree
   inside the repository or in a temp directory. When the developer asks for a specific tool or
   path, that is their call. Details: `.agents/monorepo-agents-harness/docs/worktrees.md`.

10. **Ask as a choice first; free text is the last resort.** When you ask the developer for input and the
    answer is one of a few known options (a workspace that exists, a yes or no), ask a selectable
    question: 2–4 options, the recommended one first and marked "(Recommended)". Ask in writing only
    for an open value (a new slug, a description, a ticket key). When the answer does not change the
    outcome, do not ask: use the conventional default and say so in the final report. A question a
    skill or gate requires is still asked; this rule only changes how. An action that is hard to
    reverse or outward-facing keeps its explicit yes/no confirmation. Follow
    `.agents/monorepo-agents-harness/core/governance/rules/ask-as-choice.md`.

## Before You Start — Mandatory Checklist

- [ ] Resolve the **target workspace** (`apps/<name>`, `packages/<name>`, or the equivalent for the detected framework) — see Workspace Routing below.
- [ ] Read `<target-workspace>/.agents/session-log.md`, bump version, write an entry — include the session's **artifact dir** path (`<workspace>/.agents/artifacts/task_<YYYY_MM_DD>_<slug>/`).
- [ ] Read `<target-workspace>/.agents/lessons.md`.
- [ ] Search `<target-workspace>/.agents/artifacts/index.md` for prior work related to this task
      (1–3 keyword grep). On a match, read that task's `1_spec.md` (and `3_memory.md` if marked ◆)
      before planning.
- [ ] Query the repo-root knowledge base first: run
      `bash .agents/monorepo-agents-harness/core/scripts/kb-index.sh query "<keywords>"` (BM25-ranked;
      it falls back to grep when `sqlite3`/FTS5 is unavailable), then read the top pages it ranks.
      Browse `knowledge/index.md` for the full catalog (see Agent Lifecycle 9).
- [ ] Write `<target-workspace>/.agents/todo.md` plan.
- [ ] Enter plan mode if task has 3+ steps.
- [ ] All `.md` files must be in English. Code comments and commit messages must be in English.
- [ ] Read this file before implementation, plus the target workspace `AGENTS.md` / `CLAUDE.md` if one exists.

> **Working state is per-workspace.** `session-log.md`, `lessons.md`, and `todo.md` (plus the
> `artifacts/` task tree with its mandatory searchable `index.md`) live under **each**
> `apps/<name>/.agents/` and `packages/<name>/.agents/` (or the equivalent workspace) — never at the
> repo root, unless `.agents/workspaces.txt` lists `.`. Always read and write the ones belonging to
> the workspace your task targets. Seed new workspaces from
> `.agents/monorepo-agents-harness/core/workspace-agents-template/` (or run
> `.agents/monorepo-agents-harness/core/scripts/scaffold-workspace-agents.sh`).
>
> **Git.** `lessons.md` is tracked. Its `merge=union` line in `.gitattributes` comes from the installer,
> so lessons that parallel branches add merge without a conflict. Commit your `lessons.md` changes with
> the task's commit. `session-log.md` and `todo.md` are git-ignored, one copy per checkout. A worktree
> gets its session log from the main checkout (`.agents/monorepo-agents-harness/docs/worktrees.md`,
> "Per-workspace state").

## Core Principles

1. **Simplicity First** — Impact minimal code.
2. **No Laziness** — Find root causes. Senior developer standards.
3. **Minimal Impact** — Only touch what's necessary.
4. **Iterate Rapidly** — Fix immediately, don't get stuck.
5. **Commit on Completion** — Every file-changing task ends with a commit unless the user explicitly opts out.

## Workspace Routing & Execution

This is a {{MONOREPO_FRAMEWORK}} monorepo. Default context is the repository root.

**Workspaces:** when `.agents/workspaces.txt` exists, its lines (paths or globs, any language) are the
workspaces of this repo and replace `apps/` / `packages/` wherever this file names them. List them with
`.agents/monorepo-agents-harness/core/scripts/detect-monorepo-framework.sh --workspace-dirs`.

**Target styles:** `apps/<name>`, `packages/<name>`, workspace package name, or short aliases.

**Before any work:**

1. Resolve the target workspace path.
2. Read local `AGENTS.md` / `CLAUDE.md` inside that workspace if it exists.
3. Apply in order: root `AGENTS.md` → target workspace instructions → user task.
4. Keep changes scoped to the target workspace.
5. Only edit outside the target if: it depends on that package, that package depends on it, the feature spans workspaces, or shared config/tooling must change.

**Execution style:**

- Do not require the user to `cd` into a workspace.
- Prefer the narrowest verification scope first: use the detected framework's filter/run command
  for `<workspace>`.
- Expand scope only when dependencies or consumers require it.

**Command-like prompts** (e.g., `/apps/api create endpoint`) are workspace routing metadata, not part of the feature itself.

## Agent Lifecycle

1. **Load Context** — Prioritize technical specs, architecture docs, recent sessions (`<target-workspace>/.agents/session-log.md`), and prior task artifacts (`<target-workspace>/.agents/artifacts/index.md`).
2. **Plan Mode** — Enter for any non-trivial task. Write specs upfront. If something goes sideways, stop and re-plan. The `agent-workflow` skill (`.agents/monorepo-agents-harness/core/skills/agent-workflow/SKILL.md`) produces the plan/spec/memory artifacts.
3. **Subagent Strategy** — Offload research and exploration to subagents. One task per subagent.
4. **Self-Improvement** — After any user correction: (1) update `<target-workspace>/.agents/lessons.md`; (2) if the correction reveals a module-specific rule, update the relevant workspace instruction file so the mistake is not repeated. Periodically run `/monorepo-self-improve` to harvest recurring patterns into durable project-owned rules (`.agents/rules/*.md`) and skills (`.agents/skills/*/SKILL.md`).
5. **Verification Before Done** — Never mark complete without proof. Prefer narrowest scope first.
6. **Demand Elegance** — For non-trivial changes, pause and ask "is there a more elegant way?" Don't over-engineer obvious fixes.
7. **Autonomous Bug Fixing** — Treat bugs as execution tasks: investigate, fix root cause, verify.
8. **Memory / Knowledge Base** — Record durable outcomes in the task's `3_memory.md`, with the
   implementation commits in `commits:` and their `patch_ids:`; promote
   architecture-affecting decisions into ADRs (`core/skills/adr-workflow/SKILL.md`) and recurring
   decisions/reusable patterns into specs and `lessons.md`. On task end, `-build` also ingests the
   task into the repo-root `knowledge/` (Karpathy "LLM Wiki" pattern, `core/skills/knowledge-base/SKILL.md`)
   so durable knowledge compounds instead of staying buried in per-workspace artifact trees. A rebase,
   squash or force-push leaves a `commits:` sha pointing at nothing while the change itself survives:
   repair it with `task-state.sh sync-commits <3_memory.md> --ref <branch> --write`, which remaps by
   patch-id and never rewrites a sha it cannot match.
9. **Query Knowledge First** — Before scanning per-workspace artifact trees, run
   `bash .agents/monorepo-agents-harness/core/scripts/kb-index.sh query "<keywords>"` and read the top
   pages it ranks (BM25-ranked; grep fallback without `sqlite3`/FTS5). Browse `knowledge/index.md` for
   the catalog; scan raw artifacts only when the KB lacks coverage.

## Reference Map

Team-specific rule files are optional. The installer seeds one starter rule into `.agents/rules/`
at install time (`local-agents-md.md` — see below); create further `.agents/rules/*.md` as needed
and add a row here for each one you add. Project-specific skills live under
`.agents/skills/<name>/SKILL.md`; add them to the Reference Map as well. Do not link a rule file or
skill that does not exist.

| Topic | Rule File |
| ----- | --------- |
| AGENTS.md upkeep in workspace directories | `.agents/rules/local-agents-md.md` |
| Write everything in simple English | `.agents/monorepo-agents-harness/core/governance/rules/simple-english.md` |
| Be objective; never flatter the developer | `.agents/monorepo-agents-harness/core/governance/rules/objectivity.md` |
| Ask as a choice first; free text only for open values | `.agents/monorepo-agents-harness/core/governance/rules/ask-as-choice.md` |
| Team registry (`.agents/team.yml`: people, IDs, roles, assignee routing) | `.agents/monorepo-agents-harness/core/team/AGENTS.md` |
| Knowledge base (Karpathy-style compiled wiki) | `.agents/monorepo-agents-harness/core/skills/knowledge-base/SKILL.md` |
| Self-improvement workflow | `.agents/monorepo-agents-harness/core/skills/self-improvement-workflow/SKILL.md` |
| Project rules directory | `.agents/rules/*.md` |
| Project skills directory | `.agents/skills/*/SKILL.md` |
| Project component map | `.agents/.harness-map.json` |
| _(add your own rows as you create `.agents/rules/*.md` and `.agents/skills/*`)_ | |

## Additional Context Locations

- `<workspace>/.agents/` — Per-workspace working state (`session-log.md`, `lessons.md`, `todo.md`)
  plus the task-artifact tree `.agents/artifacts/` (per-task plan/spec/memory dirs + mandatory
  searchable `index.md`). Read before any task targeting that workspace; update the index in the
  same commit as any task-dir change.
- `.agents/monorepo-agents-harness/core/governance/artifacts/AGENTS.md` — Indexing rules for every
  workspace's `.agents/artifacts/index.md`.
- `.agents/monorepo-agents-harness/` — Installed harness bundle: skill templates (`core/skills/`),
  enforcement scripts (`core/scripts/`), workspace seeds (`core/workspace-agents-template/`),
  governance docs (`core/governance/`), and per-agent adapters (`adapters/`).
- `.agents/.harness-map.json` — Machine-readable inventory of project-owned rules, skills, agents,
  and commands created by `/monorepo-self-improve`. Maintained by
  `.agents/monorepo-agents-harness/core/scripts/update-harness-map.sh`; do not hand-edit.
- `.agents/rules/*.md` — Project-owned rule files: one starter rule seeded by the installer, plus
  further ones created by `/monorepo-self-improve` or by hand.
- `.agents/skills/<name>/SKILL.md` — Project-owned skills created by `/monorepo-self-improve` or by
  hand.
- `.agents/self-improve-proposals/<YYYY_MM_DD>-<slug>.md` — Self-improvement proposals the user
  declined, deferred, or only partly approved. Read before running `/monorepo-self-improve` again:
  cite an existing report instead of re-proposing the same pattern.
- `knowledge/` — The repo-root **compiled knowledge base** (Karpathy "LLM Wiki" pattern): indexed,
  interlinked markdown (`index.md` catalog, `log.md` history, `schema.md` constitution, per-module /
  per-concept / decision-record / verified-fact / per-source pages). Agents query it first
  (Lifecycle 9) and `-build` ingests every finished task into it. Never a copy of the per-workspace
  artifact trees — a compiled, regenerable view over them.
