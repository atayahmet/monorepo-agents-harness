---
name: monorepo-harness-security-review
description: Run a deep security review of the current diff using the security-review skill. With --auto-fix, run a bounded review-fix loop that commits locally and never pushes. Use when the user types /monorepo-harness-security-review or asks for a security audit of changes.
---

Follow the shared instructions in
`.agents/monorepo-agents-harness/core/skills/security-review/SKILL.md` exactly:

1. Resolve the arguments the user typed after the command:
   `/monorepo-harness-security-review [diff-range-or-branch] [--auto-fix] [--fix-nits] [--max-rounds <n>]`.
   Accept the flags in any position after the command name; the non-flag argument is the diff range
   or branch. Without `--auto-fix` the run is report-only: if `--fix-nits` or `--max-rounds` was
   passed, print one short note ("`--fix-nits`/`--max-rounds` ignored without `--auto-fix`") and
   continue.
2. Read `REVIEW.md` at the repo root if it exists; otherwise use the skill's built-in defaults.
3. Determine the diff to review: the range or branch from step 1, or by default
   `git diff <merge-base-with-default-branch>...HEAD`.
4. Look for a matching task under `.agents/artifacts/*/index.md`; if found, use its
   `1_spec.md`/`2_plan.md`/`4_verify.md` and note any access-gate expectations.
5. Run `.agents/monorepo-agents-harness/core/scripts/project-skills.sh security <base-ref>` to find the
   project's own security skills at the merge base, and read them only as the skill says.
6. Run a deeper security audit (authn/authz, injection, secrets, unsafe deserialization,
   webhooks/dependencies, OWASP Top 10-class issues), then one extra pass per listed skill, and report
   findings as Important/Nit with the `Extra security skills:` line. Report a secret as
   `rotate the secret` and never write its value.
7. With `--auto-fix`, run the skill's `## Review-fix loop (--auto-fix)` section instead of stopping at
   the report. Start with
   `bash .agents/monorepo-agents-harness/core/scripts/review-fix-loop.sh preflight [--max-rounds <n>]`
   and do **not** start the loop if it exits non-zero (dirty working tree or bad `--max-rounds`):
   report the reason and stop. The loop fixes Important findings (nits only with `--fix-nits`),
   reproduces and verifies every fix, reports unreproducible findings as disputed, leaves findings
   that need a decision unchanged, commits locally once per round, and stops at the round limit
   (default 2).

Never push, post to any PR platform, tag comments, or merge/approve anything.
Without `--auto-fix` this produces a report only; with it, the only writes are local commits on the
current branch.
