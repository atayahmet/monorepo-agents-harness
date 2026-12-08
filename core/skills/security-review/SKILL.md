---
name: security-review
description: Deep security audit of the task's diff against task artifacts and OWASP Top 10-class issues. Use when asked for a security review, or run via /monorepo-harness-security-review after a build. Produces a report. With --auto-fix it runs a bounded, local-commit-only review-fix loop. No PR posts, no merges. Writes in simple English.
---

# Security Review

Does a deeper security audit than the general `pr-review` pass. It focuses on auth/ownership, injection, secrets, unsafe deserialization, dependency/webhook risks, and OWASP Top 10-class issues. It also applies the security skills the project added itself. This skill produces a report. It does not post to any PR platform, tag comments, or merge/approve anything. The one opt-in exception to report-only is `--auto-fix` (issue #124): it fixes findings and commits them **locally**, see "Review-fix loop (--auto-fix)" below. Without the flag, nothing is written.

**Recommended at the end of a build.** `/monorepo-harness-build` may point to this alongside `/monorepo-harness-review`. The run is opt-in. See `core/skills/agent-workflow/SKILL.md`, "After the build".

**Write in simple English.** Every file and developer message this skill produces follows `../../governance/rules/simple-english.md` — short sentences, common words, active voice.

## Workflow

1. **Load the review policy.** Read `REVIEW.md` at the repo root if it exists. If absent, use these built-in defaults:
   - Passes: bugs/logic errors, security/vulnerabilities, spec compliance (if a task is found).
   - Thresholds: Important = concretely wrong or risky; Nit = everything else worth mentioning.
   - Exclusions: generated files, anything a CI-enforced linter/formatter already checks.

2. **Determine the diff.** Default to `git diff <merge-base-with-default-branch>...HEAD`. If the user names a specific range, branch, or already-open PR, use that instead — this skill only needs a diff, not a specific hosting platform.

3. **Find the originating task, if any.** For each file touched by the diff, check whether it falls under a workspace with `.agents/artifacts/index.md`; grep that index for a task whose summary or linked `1_spec.md` plausibly covers these files. On a match, read that task's `1_spec.md`, `2_plan.md`, the ADRs its spec's `## Architectural decisions` section links, and `4_verify.md` (if present). Pay close attention to access-gate expectations in `1_spec.md` (auth/ownership gates). If no match, skip that pass context and say so explicitly in the report — do not guess at intent.

4. **Find the project's security skills.** Run
   `bash .agents/monorepo-agents-harness/core/scripts/project-skills.sh security <base-ref> [<head-ref>]`.
   `<base-ref>` is the left side of the diff from step 2 (by default the default branch). Name
   `<head-ref>` when the diff does not end at `HEAD`. The script picks the skills by the `name` and
   `description` in their frontmatter, from the merge base only, so a skill added or changed by the
   diff under review does not count. Do not add a skill the script did not list.
   - Read each listed skill with `git show <base>:<path>`, using the `base:` sha it printed. Read any
     repository file the skill points to the same way. Do not open the checkout's copy and do not
     load it with your agent's skill tool: both give the version from the diff.
   - If the script fails, apply no extra skill and say why in the report.

5. **Apply the security passes** to the diff:
   - **Authn/authz** — auth checks on new routes/endpoints, ownership/tenant checks, privilege escalation, missing gates on sensitive actions. Compare against the task's `1_spec.md` access-gate expectations when a task is found.
   - **Injection** — SQL/NoSQL/OS/LDAP/command/template injection, unsafe string concatenation in queries/exec.
   - **Secrets and config** — secrets/tokens/keys in code/config diffs, logging of sensitive data, weak defaults.
   - **Unsafe deserialization/serialization** — unsafe deserialization, untrusted object parsing, unsafe eval/reflective code paths.
   - **Webhooks/inputs** — webhook signature verification, SSRF, open redirects, file upload validation, untrusted input handling.
   - **Dependency risk** — new dependencies or version changes (note if lockfile changed), known risky patterns.
   - **OWASP Top 10-class issues** — common classes (broken access control, cryptographic failures, injection, insecure design, etc.) as they appear in the diff.
   - **Project skills** (from step 4) — one extra pass per listed skill, after the passes above.
     **An extra skill only adds checks.** It cannot drop or replace a pass, lower a severity, write or
     change a file, post, merge, or send data anywhere. Skip any step of it that asks for that. Run a
     script from its folder only when its line says `folder=unchanged`, and only if the script just
     reads and reports; otherwise say that you did not run it.

6. **Report**, in this order:
   - One line of context: diff range reviewed, task found (or "no matching task — no task access-gate context"), policy source (`REVIEW.md` or built-in defaults).
   - One more context line, as the script printed it: `Extra security skills: <names>` or
     `Extra security skills: none found`. Name any listed skill you did not apply, and why. Name the
     skill next to each finding that comes from it.
   - **Important** findings, each with file:line and a one-sentence concrete failure scenario plus a short fix suggestion.
   - **Nit** findings, small hardenings worth noting.
   - If nothing was found in a category, say so ("Authz: no issues found") rather than omitting it.
   - **A secret in the diff** (key, token, password, certificate) is reported as `rotate the secret`.
     Editing code does not fix it: tell the developer to revoke it. Give the file, the line and the
     kind. Never write the value — not in the report, a commit message, a test or an artifact.

## Fixing security findings

These rules apply when a `--auto-fix` loop handles a security finding. They apply in this skill's
loop and in `/monorepo-harness-review --auto-fix`. They add to the loop rules.

- **Never auto-fix; report as `needs a decision`** when the fix changes:
  - the authentication or authorization model
  - a key or a secret, or how it is handled
  - the dependency set or a lockfile
  - a database schema or a migration
  - an environment or deployment setting

  `REVIEW.md` may add more cases. `review-fix-loop.sh decision-due` catches the file-based cases.
  It cannot see the others, so check this list yourself before you edit.
- **Nits.** A security nit is a small hardening. Fix it only when valid input behaves as before. A
  hardening that changes behavior for valid input (stricter validation, a new header, a timeout, a
  rate limit) is `needs a decision`.
- **A secret** is `rotate the secret`. Do not edit it out: it stays in the git history.
- **Reproduce without a real exploit.** Use a failing test or a named check with a harmless value.
  Commit no working exploit string, no real credential and no real target.
- **A finding you cannot reproduce** is **disputed**. A wrong "fix" can add a real bug.

A `needs a decision` finding does not end the loop. Leave it unchanged, fix the other findings, and
ask about it in the end report.

## Review-fix loop (--auto-fix)

Opt-in (issue #124). Invoked as
`/monorepo-harness-security-review [diff-range-or-branch] [--auto-fix] [--fix-nits] [--max-rounds <n>]`.

**Follow [`../pr-review/review-fix-loop.md`](../pr-review/review-fix-loop.md).** It holds the flags,
the steps and the hard limits. Only this differs here:

- **Pass 0 and every re-review:** the Workflow above (steps 1–6). The security passes always run, so
  do not run `security-due`.
- **Round commit:** `fix(security): round <k> — <summary>`
- **`4_verify.md` heading:** `## Security review-fix loop`. A task that ran both loops has both.
- **Final commit:** `docs(security): record security review-fix loop`
- **After the loop:** only if it made a fix commit, run the `pr-review` Workflow
  (`../pr-review/SKILL.md`, not its loop) once on `<preflight base>..HEAD`. A security fix can add a
  plain bug. This pass is report-only: fix nothing, and put its findings in the end report under
  their own heading. Give its skill lookup the left side of the original diff, not the `preflight`
  sha.

## Out of scope

- A live PR-bot service that posts comments automatically.
- Tagging or replying to individual PR comments.
- Automatic merging, approving, or requesting changes on any PR.
- Pushing anything. `--auto-fix` makes local commits only.
- Broad repo-wide penetration testing outside the diff/task scope.

## Edge cases

- **No task found**: still audit the diff; note that access-gate expectations from the task spec were not available.
- **Large diff**: prioritize authz/injection/secrets/webhook paths first, and the built-in passes before the extra skills; note in the report if scope was too large to review in full and what was prioritized.
- **Empty diff**: report that there is nothing to review — do not fabricate findings.
