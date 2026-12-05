# Agent Guidelines — `adapters/`

Per-agent enforcement wiring for the harness. **`core/` holds everything every agent shares;
`adapters/<agent>/` holds only what the agent's own hook/plugin/command API requires.** The rules
below apply whenever you create or edit anything under this directory.

## Golden Rule — mandatory parity

> For every harness capability, each installed agent MUST have a live equivalent. If the agent has
> no direct mechanism, fall back to the agent-agnostic row (an `AGENTS.md` rule and/or the git/CI
> gate) so the capability is **preserved, not lost**.

Before changing any capability, check the matrix in `../PORTABILITY.md` and update its column(s)
in the same change.

## Hard Rules

1. **Keep adapters thin.** Logic lives in `core/scripts/*.sh`, templates in `core/skills/**`.
   Adapters only *wire* those artifacts into the agent's API (hooks, plugins, commands, config).
   Never reimplement gate/update logic inside an adapter.
2. **Never copy instruction content.** Agent-specific instruction files (e.g. root `CLAUDE.md`)
   must be thin pointers (`@AGENTS.md`) to the single source of truth — never a copy of it.
3. **Fail-open hooks.** Hook/plugin wiring must degrade gracefully: missing `jq`/git/bundle →
   exit 0 with no block, so they coexist safely with other hooks.
4. **`manifest.txt` is the install.** Every file an adapter puts into a consumer project is a row in
   `adapters/<agent>/manifest.txt`, executed by `core/scripts/install-adapter.sh` and verified by
   `core/scripts/audit-install.sh`. Adding a file means adding a row — **never** a prose step in an
   `INSTALL.md`. Verbs: `copy` (overwrite, idempotent), `link` (symlink into the bundle), `merge`
   (never clobber; propose `<file>.harness-proposed`), `tmpl` (same, with placeholders resolved),
   `retire` (a file an earlier version shipped: moved to the trash when its sha256 matches a listed
   shipped version, reported when edited), `pointer <name>` (adds `<name>` to `.agents/pointers.txt`, the
   pointer files `agents-tree.sh` links next to each `AGENTS.md`; skipped in `--refresh`). Anything an
   update must not re-run belongs on `merge`/`tmpl`/`pointer`, never `copy`. Renaming or dropping a `copy` row means adding a `retire` row for the
   old path, with the sha256 of every version that shipped it.
5. **One README (user guide) and one INSTALL.md (install guide) per adapter, INSTALL.md ≤100 lines.**
   The README explains what the adapter gives you, the available slash commands, a typical workflow,
   and agent-specific notes. The INSTALL.md follows the fixed structure — Prerequisites, Install
   (the one `install-adapter.sh` command + what is never overwritten), "What maps to what" table,
   Verify, Notes / semantic differences — and stays a thin wrapper over the manifest. Follow the
   existing adapters verbatim in shape.
6. **Update the docs in the same commit** when you add/change an adapter or capability:
   - `../PORTABILITY.md` — capability matrix + semantic-difference notes;
   - `../INSTALL.md` — Phase 2 table (Agent / Adapter notes) if a new adapter ships.
7. **Slash commands and subagents ship only for harness plumbing** (the update check, the plan/spec
   build trigger, the changeset-draft trigger, the CI integration trigger, the PR review trigger, the
   intent capture/review trigger, the intent-dispatch trigger and its `tracker` subagent, the
   knowledge-base index trigger (`/monorepo-harness-kb-index`, a thin wrapper over
   `core/scripts/kb-index.sh`), and the `verifier` subagent). Project-specific commands/subagents do
   not belong here.
8. **Shipped dependencies.** If an adapter ships a `package.json` (e.g., a plugin that needs
   `node_modules`), `install-adapter.sh` surfaces it as a `Needs you:` follow-up automatically —
   document what the dependency is for in the adapter README. Never assume `node_modules` is present.
9. **English everywhere** — all files under this tree are English-only.
10. **Commits are mandatory at the end of any file-changing task** unless the user explicitly opts out.

## What the `agent-workflow` skill expects from every adapter

`core/skills/agent-workflow/SKILL.md` defines the spec → plan → memory loop. Each adapter's
enforcement layer must support exactly these expectations (native mechanism or fallback):

1. **Task directory convention** — one dir per task:
   `<workspace>/.agents/artifacts/task_<YYYY_MM_DD>_<slug>/` containing `1_spec.md` (the "what",
   written first), `2_plan.md` (the "how"), `3_memory.md`, `4_verify.md` (required whenever the
   spec's Test/verification plan is not `N/A`), optionally an `adr/` directory (architecture
   decisions the spec's `## Architectural decisions` section links, per the `adr-workflow` skill),
   and optionally `0_intent.md` (a reference stub, not a copy — only when an approved entry under
   `<workspace>/.agents/intents/` seeded the task — see `core/governance/intents/AGENTS.md`).
   `<slug>` is `snake_case`,
   `[a-z0-9_]`, 3–5 words, decided in the plan phase and never renamed; dashes in the date become
   `_` (`2026-06-03` → `task_2026_06_03_<slug>`). The gate discovers tasks by scanning
   `apps/*/.agents/artifacts/` + `packages/*/.agents/artifacts/` — placement is load-bearing, do
   not invent other locations.
2. **Plan/spec reminder at plan-mode exit** — when the agent exits plan mode, *before the first
   implementation Edit/Write*, it must be nudged to create the task dir and write `1_spec.md`
   (`phase: spec`) then `2_plan.md` (frontmatter `phase: plan`, `status: approved`) in the same
   directory. Templates come from the agent-workflow skill (`SKILL.md` + `templates/`) — never
   redefined per adapter. The reminder also shows the root `AGENTS.md` "Before You Start" checklist by
   running `core/scripts/checklist-reminder.sh` (which reads it at run time — never a hand-copied
   list); every adapter's `-spec` stub runs it too, so the checklist is seen even without plan mode.
   Because that path never runs `/monorepo-harness-build`, the adapter must
   also **arm the memory-gate for it**: wire `core/scripts/hook-arm-build.sh` as a pre-write hook
   (claude-code) or name `task-state.sh mark-build <2_plan.md>` in the same reminder (codex, and
   any agent without a file-write matcher). The hook arms only a plan in the workspace being
   written to, and only among plan-stage task dirs from today or yesterday that have no `3_memory.md`;
   if there is already a build in flight in that workspace, it will not arm a second task — the same
   scope the gate itself enforces, so arming can never claim a task the gate would not enforce. The
   capability — a plan-mode-exit build is still gated — is mandatory; only the trigger is per-agent,
   and `PORTABILITY.md` records the difference.
3. **Memory-gate at task end** — a task that reached the **build** stage may not close until its
   dir contains `3_memory.md` (`phase: memory`, `commits:` listing SHAs written *after* committing),
   plus `4_verify.md` whenever the spec's Test/verification plan section is not `N/A` (Feedback Loop
   enforcement). "Reached the build stage" is not the adapter's judgement: it is
   `build_started` on `2_plan.md`, written by `/monorepo-harness-build` via
   `core/scripts/task-state.sh mark-build`, and read by `task-state.sh stage`. Wire
   `core/scripts/memory-gate.sh`; hard-block if the agent API allows blocking, otherwise install the
   git pre-commit/CI gate (see Golden Rule). The adapter must also make sure the marker exists for
   implementation that starts **without** `-build` — see expectation 2.
4. **Index sync** — any task-dir change must land with an updated
   `<workspace>/.agents/artifacts/index.md` row in the same commit (rules:
   `core/governance/artifacts/AGENTS.md`). Adapters must not duplicate or bypass indexing rules.
5. **Workspace selection** — artifacts go to the workspace whose paths the task touches
   (`apps/<name>` or `packages/<name>`); cross-workspace work uses the primary workspace and notes
   the secondary in the plan. Adapters must not change this rule.
6. **Edge cases to preserve** — research-only tasks (spec without implementation) may skip
   plan/memory; updating a task appends a `revisions:` log to `2_plan.md` instead of opening a new
   dir; no task dir → hooks stay silent (implementation without plan mode is out of scope); a
   spec-only or plan-only task (no `build_started`) must never be blocked, which is why an adapter
   must not add its own "task must have memory" rule on top of the script; a hook that already
   blocked stands down when the agent's hook input carries `stop_hook_active: true`, so the gate can
   never loop.

When authoring or reviewing an adapter, verify each row above against the "what maps to what"
table in its README.

## Adding a new adapter

1. Read `../PORTABILITY.md` ("Authoring a new adapter") and walk the capability matrix column by
   column: native mechanism or fallback row for each capability.
2. Create `adapters/<agent>/` with: config/hooks/plugin wiring + `manifest.txt` (rule 4) +
   `README.md` + `INSTALL.md` (rule 5) + any thin pointer/instruction file the agent needs.
3. Teach the tooling about it: add the agent to the loop in `core/scripts/audit-install.sh`
   (the `for agent in ...` list) so its manifest is audited too.
4. Register it: `../PORTABILITY.md` matrix columns, `../INSTALL.md` §3 table, `../README.md`
   mentions if present.
5. Prove it: install into a scratch monorepo, run
   `core/scripts/install-adapter.sh <agent>` twice (idempotence) and
   `core/scripts/audit-install.sh` (must exit 0).

## Verification before done

```bash
# shell syntax of anything script-shaped you touched
bash -n <changed-script-or-hook>

# JSON configs stay valid
jq . <changed-config>.json >/dev/null && echo OK

# the manifest and the project agree (authoritative — reads adapters/<agent>/manifest.txt)
bash core/scripts/audit-install.sh

# memory-gate still passes end-to-end (per ../INSTALL.md §5 smoke test)
```

Adapter-specific checks (skill registration, hook firing, plugin load) are documented in each
adapter's README — run those too.
