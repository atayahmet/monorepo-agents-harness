---
name: monorepo-harness-intent
description: Capture a new intent, review pending intents and approve/reject them, or approve/reject an intent from its PR link, with --pr [--draft] opening the intent's PR and --self-approval letting its author approve it. Use when the user types /monorepo-harness-intent, describes a new feature/problem without being in an active coding task, asks to review pending intents, asks to approve an intent from its PR link, asks to reject an intent from its PR link, asks to capture an intent and open its PR (--pr), or asks to capture an intent its author may approve (--self-approval).
---

Follow the shared instructions in
`.agents/monorepo-agents-harness/core/skills/intent-workflow/SKILL.md` exactly:

1. When capturing: first, before anything is written, and only without `--pr`, run
   `bash .agents/monorepo-agents-harness/core/scripts/sync-default-branch.sh` and act on its exit code as
   "Start from the default branch" in `core/skills/agent-workflow/SKILL.md` says.
   Then ask the author, as a choice list, to confirm the target workspace (recommendation first)
   and agree a `slug`. Then query the knowledge base — run
   `bash .agents/monorepo-agents-harness/core/scripts/kb-index.sh query "<1-3 keywords>"` over the
   repo-root `knowledge/` (BM25-ranked; grep fallback without `sqlite3`/FTS5) — and keep the top pages
   for the intent's `## Prior art` section (`- KB: [[<page>]] (knowledge/…)`, or
   `- KB: no relevant pages` when there are none). Then ask, as a choice list, whether to create an `intent/<slug>`
   branch (offer the name) and — if a branch is created — ask separately whether to commit the
   `status: pending` intent file to it. Only then write
   `<workspace>/.agents/intents/intent_<YYYY_MM_DD>_<slug>.md` including that `## Prior art` section.
2. If the user asks to review: query the knowledge base per pending intent with its own keywords, list
   every `status: pending` intent with the hits it returned, present each, and ask "Approve
   this intent?" (yes/no/edit) — never change `status` without an explicit answer in the current
   turn. Approved/rejected intents are never deleted.
4. If the user passes `--approve <PR-url> [<PR-url> ...]`: follow the skill's "Workflow — Approve" —
   record `status: approved` plus a `## Review` section on each PR's own branch, commit and push
   it, submit an approving review via
   `bash .agents/monorepo-agents-harness/core/scripts/forge.sh approve <ref> --yes` (and never
   through the intent file; skip it on a PR that `forge.sh self-approval <ref> --intent <intent.md>` clears), then ask a
   separate merge question and merge via `task-state.sh merge-intent-pr <intent.md> --pr <ref> --yes`
   only when the PR carries a real approving review or the skill's self-approval path.
5. If the user passes `--reject <PR-url> [<PR-url> ...]`: follow the skill's "Workflow — Reject" —
   record `status: rejected` plus a `## Review` section on each PR's own branch and merge via
   `task-state.sh merge-intent-pr <intent.md> --pr <ref> --reject --yes` (the merge is a separate
   consent question; a PR approval is never read or required).
6. If the user passes `--pr [--draft]` with a description: follow the skill's Capture steps through
   "With `--pr`" — the flag answers the branch and commit questions, so create `intent/<slug>` from the
   default branch, commit only the intent file, `git push -u origin intent/<slug>`, then open the PR via
   `bash .agents/monorepo-agents-harness/core/scripts/forge.sh create --head intent/<slug> --title <subject> --body-file <file> [--draft] --yes`
   and record `pr: <url>` in a second commit. It is never a review decision: no approve, no merge.
7. If the user passes `--self-approval` with a description (alone or with `--pr [--draft]`): follow the
   Capture steps and the skill's "With `--self-approval`" and write `self_approval: true` in the new
   intent's frontmatter. Only this flag writes that field. With `--approve`, `--reject` or `review` it is
   a usage error. It is not an approval.

This skill captures (and with `--pr` opens the intent's PR), reviews, approves from a PR link, and rejects from a PR link — it does not
create task directories, plans, or specs.
