# Intents

Intents capture stakeholder requests before they're scoped into engineering work. The full workflow — capture, review/approval, rejection, dispatch, and PR handling — is documented in the intent workflow skill.

`/monorepo-harness-intent --pr [--draft] <description>` carries a capture through to an open pull request: it creates `intent/<slug>` from the default branch, commits only the intent file, pushes with `git push -u`, opens the PR on your forge through `core/scripts/forge.sh create`, and records `pr: <url>` in a second commit. Then run `/monorepo-harness-intent --approve <url>`.

`/monorepo-harness-intent --self-approval <description>` (also with `--pr [--draft]`) writes
`self_approval: true` on that one intent. Its author may then approve it at
`/monorepo-harness-intent-dispatch` with one yes, with no approving review from another person. A
`self_approval` key in `.agents/tracker.md` with any value but `true` forbids this, also when it is only
on the default branch or in the main checkout. A self-approved PR must change intent files only; a PR with
any other file needs a real review.

A capture without `--pr` first runs `core/scripts/sync-default-branch.sh`, as
`/monorepo-harness-spec` does (issue #123): in the main checkout it switches to the default branch and
fast-forwards it, so the intent does not start from an old or unrelated branch. It changes nothing and
asks when there are uncommitted changes, unpushed commits, a detached head, an unfinished git
operation, a diverged default branch or no reachable remote. In a worktree it asks whether to move to
the main checkout; the developer performs that move.

- [Intent workflow skill](../core/skills/intent-workflow/SKILL.md)
- [Intent governance](../core/governance/intents/AGENTS.md)
