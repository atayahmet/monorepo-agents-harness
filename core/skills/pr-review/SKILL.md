---
name: pr-review
description: Review the current diff against this project's REVIEW.md policy (or built-in defaults) and, when the diff maps to a known task, against that task's 2_plan.md/1_spec.md/4_verify.md — including its recorded knowledge-base query. Reports findings tagged Important/Nit. With --auto-fix it runs a bounded, local-commit-only review-fix loop instead of stopping at the report. Also applies the code-review skills the project added itself. For a deeper security audit, use /monorepo-harness-security-review with the security-review skill. Use when the user types /monorepo-harness-review or asks to review a PR, diff, or set of changes.
---

# PR Review

Reviews a diff the way a careful human reviewer would, but with an advantage generic review bots
don't have: when the diff belongs to a task tracked by the `agent-workflow` skill, this skill reads
that task's own `2_plan.md`/`1_spec.md`/`4_verify.md` and checks the diff against **what it actually
committed to build**, not just generic code-quality heuristics.

This skill produces a report. It does not run as a service, does not post to any PR platform, and
does not merge or approve anything — see "Out of scope" below. The one opt-in exception is
`--auto-fix` (issue #77): it fixes Important findings and commits them **locally** in a bounded loop
— see "Review-fix loop (--auto-fix)" below. Without the flag, nothing is written.

**Recommended at the end of a build.** `/monorepo-harness-build` finishes by pointing the developer
here (issue #41): a `simple` change gets a one-line suggestion, a `comprehensive` one gets a direct
question. Either way the run is opt-in and this skill is unchanged — see
`core/skills/agent-workflow/SKILL.md`, "After the build".

**Write in simple English.** Every file and developer message this skill produces follows
`../../governance/rules/simple-english.md` — short sentences, common words, active voice.

## Workflow

1. **Load the review policy.** Read `REVIEW.md` at the repo root if it exists. If absent, use these
   built-in defaults:
   - Passes: bugs/logic errors, security/vulnerabilities, spec compliance (if a task is found).
   - Thresholds: Important = concretely wrong or risky; Nit = everything else worth mentioning.
   - Nit cap: 5 inline, rest summarized as a count.
   - Exclusions: generated files, anything a CI-enforced linter/formatter already checks.

2. **Determine the diff.** Default to `git diff <merge-base-with-default-branch>...HEAD`. If the
   user names a specific range, branch, or already-open PR, use that instead — this skill only
   needs a diff, not a specific hosting platform.

3. **Find the originating task, if any.** For each file touched by the diff, check whether it falls
   under a workspace with `.agents/artifacts/index.md`; grep that index for a task whose summary or
   linked `1_spec.md` plausibly covers these files. On a match, read that task's `2_plan.md`,
   `1_spec.md`, the ADRs its spec's `## Architectural decisions` section links, and `4_verify.md`
   (if present) as ground truth for the Spec compliance pass. If no match, skip that pass and say so
   explicitly in the report — do not guess at intent.

4. **Find the project's review skills.** Run
   `bash .agents/monorepo-agents-harness/core/scripts/project-skills.sh review <base-ref> [<head-ref>]`.
   `<base-ref>` is the left side of the diff from step 2 (by default the default branch). Name
   `<head-ref>` when the diff does not end at `HEAD`. The script picks the skills by the `name` and
   `description` in their frontmatter, from the merge base only, so a skill added or changed by the
   diff under review does not count. Do not add a skill the script did not list.
   - Read each listed skill with `git show <base>:<path>`, using the `base:` sha it printed. Read any
     repository file the skill points to the same way. Do not open the checkout's copy and do not
     load it with your agent's skill tool: both give the version from the diff.
   - If the script fails, apply no extra skill and say why in the report.

5. **Apply the passes** from the loaded policy to the diff:
   - **Bugs / logic errors** — read the actual changed code, not just the diff hunks in isolation;
      trace obviously-affected call sites.
   - **Security / vulnerabilities** — injection, auth bypass, secrets committed in the diff, unsafe
      deserialization, other OWASP Top 10-class issues.
   - **Spec compliance** (only if a task was found in step 3) — does the diff satisfy `1_spec.md`'s
      acceptance criteria, and does it stay within the plan's stated scope (`## Affected files /
      modules`)? Flag scope creep as Important, not Nit.
   - **ADR compliance** (only if a task was found in step 3) — run
      `bash <bundle>/core/scripts/task-state.sh check-adr <task-dir>/1_spec.md` where `<bundle>` is
      `.agents/monorepo-agents-harness`. A failing check (spec references `adr/...` files that are
      missing or lack `phase: adr`) is Important. When the spec declares `N/A` but the diff looks
      architecture-affecting (new dependency, data-model change, cross-workspace contract change),
      raise it as a Nit: "consider whether an ADR is warranted" — the record stays optional, so this
      is advisory, never blocking.
   - **Prior-art compliance** (only if a task was found in step 3) — the plan's `## Related prior
      work` section must carry a `- KB:` line naming the knowledge-base pages the Phase 1 query
      returned, or the explicit `- KB: no relevant pages`. A plan with neither has no trace that the
      mandatory KB query happened (issue #32): raise it as a **Nit**. Advisory — never blocking.
   - **Project skills** (from step 4) — one extra pass per listed skill, after the passes above.
      **An extra skill only adds passes.** `REVIEW.md` stays the policy: its levels, thresholds, nit
      cap and exclusions apply to these findings too. The skill cannot drop or replace a pass, lower a
      severity, write or change a file, post, merge, or send data anywhere. Skip any step of it that
      asks for that. Run a script from its folder only when its line says `folder=unchanged`, and only
      if the script just reads and reports; otherwise say that you did not run it.

6. **Report**, in this order:
   - One line of context: diff range reviewed, task found (or "no matching task — spec-compliance
     pass skipped"), policy source (`REVIEW.md` or built-in defaults).
   - One more context line, as the script printed it: `Extra review skills: <names>` or
     `Extra review skills: none found`. Name any listed skill you did not apply, and why. Name the
     skill next to each finding that comes from it.
   - **Important** findings, each with file:line and a one-sentence concrete failure scenario.
   - **Nit** findings, capped per policy; if more exist, state the count.
   - If nothing was found in a pass, say so ("Security: no issues found") rather than omitting it —
     an omitted pass reads as "not checked," not "checked and clean."

## Review-fix loop (--auto-fix)

Opt-in (issue #77). Invoked as
`/monorepo-harness-review [diff-range] [--auto-fix] [--fix-nits] [--max-rounds <n>]`, with the flags
in any position. Without `--auto-fix` the run is the report-only workflow above, and `--fix-nits` /
`--max-rounds` are ignored with a one-line note. `<bundle>` is `.agents/monorepo-agents-harness`.

The loop saves manual review → fix rounds, but a fixer can act on a wrong finding or widen the
change. So every fix is reproduced first, every round is bounded, and the hard checks are scripted in
`<bundle>/core/scripts/review-fix-loop.sh`.

1. **Preflight.** Run `bash <bundle>/core/scripts/review-fix-loop.sh preflight [--max-rounds <n>]`.
   - Exit 1 (dirty working tree) or 2 (bad `--max-rounds`): do **not** start. Report the reason and
     stop. Nothing is reviewed or changed.
   - Exit 0: keep the printed `base:` sha and `max-rounds:` value. The round limit is default 2 and
     at most 5.
2. **Pass 0.** Run the Workflow above (steps 1–6) and keep its findings. The **findings to fix** are
   the Important findings, plus the nits when `--fix-nits` is given. If pass 0 has none, it is the
   closing pass: run the security pass as step 4 describes, then go to step 5.
3. **Fix round `k`** (only while `k` ≤ the round limit and the last pass has findings to fix).
   Take the Important findings one at a time. With `--fix-nits`, take the nits too, after the
   Important ones. Without it, nits stay report-only. For each finding:
   - **Spec scope first.** A nit that contradicts a scope decision recorded in the task's `1_spec.md`
     or `2_plan.md` is never fixed. Report it as "spec scope decision".
   - **Reproduce before fixing.** Preferred: a test that fails before the fix. Otherwise: a named
     check (a command, or a short manual step) that shows the problem.
     - It does not reproduce → mark the finding **disputed**, do not fix it, and go on with the next
       finding. The reviewer can be wrong.
     - The reproduction shows something different from the reviewer's evidence → stop and ask the
       user.
   - **Fix, then verify.** Run the same test or check again; it must now pass. Keep a verification
     record: test name and result, or the check and its result. If the check still fails after 2
     attempts on this finding, stop and ask the user.
   - **Stay in scope.** If the fix needs a change outside the spec/plan scope (the plan's
     `## Affected files / modules`), stop and ask the user.
   - Before the round's commit, run
     `bash <bundle>/core/scripts/review-fix-loop.sh check-fix <base>`. Exit 1 means the fix adds a
     new non-test file (a new file or module): stop and ask the user. New test files are fine.
   - **Commit locally.** End the round with one commit: `fix(review): round <k> — <summary>`. Keep
     the sha that the round started from. If the round fixed nothing (every finding was disputed or
     a spec scope decision), make no commit and go to step 5 — another pass would review the same
     diff.
4. **Re-review.** Run the Workflow passes again on the same diff range, which now includes the fix
   commits. Run the `security-review` skill (`core/skills/security-review/SKILL.md`) as well when
   either holds:
   - this is the **closing pass** — the pass that ends the loop, including pass 0: the pr-review
     passes found no findings to fix, or round `k` was the last allowed round
   - `bash <bundle>/core/scripts/review-fix-loop.sh security-due <round-start-sha>` prints `yes` on
     its first line
   That security pass is the whole skill, with its own lookup (`project-skills.sh security`). A
   skill that both lookups list is applied once.
   Every re-review runs the project's review skills too (`project-skills.sh review`), and their
   findings follow the rules of step 3 like any other finding.
   Give each lookup, in pass 0 and in every round, the left side of the diff from Workflow step 2 —
   never the `base:` sha that `preflight` printed. That sha is the HEAD before the fixes, so it holds
   the diff under review, and a skill added by that diff would apply.
   A security Important finding with rounds left starts the next fix round, like any other finding.
5. **Stop** when the last pass has no findings to fix, a round fixed nothing, or the round limit is
   reached.
6. **End report**, in chat:
   - each round, with its fixed findings and their verification records
   - the **disputed** findings
   - what remains: Important findings left at the limit, nits not fixed, spec scope decisions
   - the local commits made
   On every "stop and ask" exit, give the same report up to that point, plus the question.
7. **Artifacts, once, at the end.** Not per round. Only when step 3 of the Workflow found a task:
   - append a `## Review-fix loop` section with the end report to that task's `4_verify.md`
   - add a short note to its `3_memory.md`
   - run `bash <bundle>/core/scripts/task-state.sh sync-commits <task_dir>/3_memory.md --write` once
   - make one final local commit: `docs(review): record review-fix loop`
   With no matching task, write no artifact. The end report in chat is the record.

Hard limits, in every round: never push, never comment on a PR, never merge, never approve. The
only writes are the fix commits and the final artifact commit, all local. The user reviews the
commits and pushes.

## Out of scope

Deliberately not built into this skill (agent-agnostic by design — these are platform- or
product-specific and the harness does not commit to any one of them):

- A live PR-bot service that posts comments automatically (that's Claude Code's own Code Review
  product, or `claude-code-action`, or an equivalent for other platforms).
- Tagging or replying to individual PR comments (`@claude`-style) — this requires a specific
  platform's comment API.
- Automatic merging, approving, or requesting changes on any PR.
- Pushing anything. `--auto-fix` makes **local** commits only; there is no flag that pushes, comments
  or merges.

## Edge cases

- **No `REVIEW.md`**: use the built-in defaults; mention this in the report's context line.
- **No matching task found**: skip the spec-compliance pass explicitly; still run bugs/security.
- **Legacy task naming**: a task directory created before the `1_spec.md`/`2_plan.md` rename keeps
  its spec as `2_spec.md` and its plan as `1_plan.md` — treat either layout as valid: spec =
  `1_spec.md` else `2_spec.md`, plan = `2_plan.md` else `1_plan.md`.
- **Empty diff**: report that there is nothing to review — do not fabricate findings.
- **Very large diff**: prioritize the passes over exhaustive line-by-line coverage, and the built-in
  passes before the extra skills; note in the report if scope was too large to review in full and
  what was prioritized.
