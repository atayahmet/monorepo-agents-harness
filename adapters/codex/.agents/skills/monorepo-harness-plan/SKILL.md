---
name: monorepo-harness-plan
description: Create the plan (2_plan.md), gated on the spec and plan-mode consent. Use when the user types /monorepo-harness-plan <spec.md> [--no-plan-mode] (the flag skips the plan-mode question).
---

Follow the shared instructions in
`.agents/monorepo-agents-harness/core/skills/agent-workflow/SKILL.md` exactly (Phase 2), and gate
with `core/scripts/task-state.sh`:

0. Settle the checkout before anything is written, the session log and todo included: when the task
   needs its own checkout (a worktree), follow the skill's "A task needs its own checkout" entry under
   "Edge cases" first.
1. Resolve the spec path the user typed after the command:
   `/monorepo-harness-plan <spec.md> [--no-plan-mode]`. Accept `--no-plan-mode` in any position after
   the command name (before or after the spec path); the non-flag argument is the spec path.
2. Run `bash .agents/monorepo-agents-harness/core/scripts/task-state.sh check-spec <spec.md>`. If it
   exits non-zero, do **not** write the plan; report the reason and stop.
3. Check whether you are currently in plan mode.
   - If you are, skip to step 4. If `--no-plan-mode` was passed, the command cannot leave plan mode:
     print one short note ("already in plan mode; `--no-plan-mode` ignored") and continue.
   - If not and `--no-plan-mode` was passed, do **not** ask and do **not** enter plan mode; go to
     step 4.
   - If not and the flag is absent, ask the user as a choice list: "Enable plan mode?" — on **yes** enter plan mode;
     on **no** proceed without it.
4. Query the knowledge base first (Phase 1 check 1) — or reuse the hits kept when `1_spec.md` was
   written: run
   `bash .agents/monorepo-agents-harness/core/scripts/kb-index.sh query "<1–3 keywords>"` and cite
   the relevant `knowledge/…` pages under `## Related prior work`.
5. Write `2_plan.md` (frontmatter `phase: plan`, `status: approved`) in the same task directory per
   Phase 2, then update `<workspace>/.agents/artifacts/index.md`.
6. After writing `2_plan.md` (and updating the index), **STOP here**. Do **not** start
   implementation. The user must run `/monorepo-harness-build <2_plan.md>` next — implementation may
   only begin after the plan is approved.
