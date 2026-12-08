# The review-fix loop

The one loop behind `--auto-fix` on `/monorepo-harness-review` (issue #77) and
`/monorepo-harness-security-review` (issue #124). This file is not a skill. A review skill sends you
here from its `## Review-fix loop (--auto-fix)` section. Change the loop here, and only here.

**The calling skill says what differs:**

- which passes run at each pass
- the round commit message
- the heading of the `4_verify.md` section
- the final commit message
- what runs after the loop, if anything

`<bundle>` is `.agents/monorepo-agents-harness`.

The loop saves manual review → fix rounds. A fixer can also act on a wrong finding or widen the
change. So every fix is reproduced first, every round is bounded, and the hard checks are scripted
in `<bundle>/core/scripts/review-fix-loop.sh`.

## Flags

`[diff-range] [--auto-fix] [--fix-nits] [--max-rounds <n>]`, with the flags in any position. Without
`--auto-fix` the run is the skill's report-only Workflow. `--fix-nits` and `--max-rounds` are then
ignored with a one-line note.

## Steps

1. **Preflight.**
   - The diff must end at the checked-out `HEAD`, because the fix commits go there. If the user names
     a branch that is not checked out, or a range that ends before `HEAD`, do not start. Say why.
   - Run `bash <bundle>/core/scripts/review-fix-loop.sh preflight [--max-rounds <n>]`.
   - Exit 1 (dirty working tree) or 2 (bad `--max-rounds`): do **not** start. Report the reason and
     stop. Nothing is reviewed or changed.
   - Exit 0: keep the printed `base:` sha and `max-rounds:` value. The round limit is default 2 and
     at most 5.
2. **Pass 0.** Run the passes the calling skill names and keep the findings. The **findings to fix**
   are the Important findings, plus the nits when `--fix-nits` is given. A finding already marked
   disputed, `needs a decision`, `rotate the secret` or spec scope decision does not count again. If
   pass 0 has nothing to fix, go to step 5.
3. **Fix round `k`** (only while `k` ≤ the round limit and the last pass has findings to fix).
   - Keep the sha that the round starts from.
   - Take the security findings first, then the others. In each group, Important findings come before
     nits. Without `--fix-nits`, nits stay report-only.
   - Take one finding at a time.

   For each finding:
   - **Security finding?** A finding from a security pass or a security skill also follows
     `../security-review/SKILL.md`, "Fixing security findings". Check it there **before** you edit.
   - **Spec scope first.** A nit that contradicts a scope decision recorded in the task's `1_spec.md`
     or `2_plan.md` is never fixed. Report it as "spec scope decision".
   - **Reproduce before fixing.** Preferred: a test that fails before the fix. Otherwise: a named
     check (a command, or a short manual step) that shows the problem.
     - It does not reproduce → mark the finding **disputed**, do not fix it, remove what you added to
       reproduce it, and go on with the next finding. The reviewer can be wrong.
     - The reproduction shows something different from the reviewer's evidence → stop and ask the
       user.
   - **Fix, then verify.** Run the same test or check again; it must now pass. Keep a verification
     record: the reproduction and its result before the fix, and the result after it. If the check
     still fails after 2 attempts on this finding, stop and ask the user.
   - **Stay in scope.** If the fix needs a change outside the spec/plan scope (the plan's
     `## Affected files / modules`), stop and ask the user.
   - **Decision paths** (security findings only). After the fix, run
     `bash <bundle>/core/scripts/review-fix-loop.sh decision-due <round-start-sha>`. Exit 1: undo
     this finding's change (keep the earlier fixes) and mark it `needs a decision`.

   Then close the round:
   - Run `bash <bundle>/core/scripts/review-fix-loop.sh check-fix <base>`. Exit 1 means a fix adds a
     new non-test file (a new file or module): stop and ask the user. New test files are fine.
   - **Commit locally**, once, with the calling skill's round commit message. If the round fixed
     nothing, make no commit and go to step 5 — another pass would review the same diff.
4. **Re-review.** Run the calling skill's passes again on the same diff range, which now includes the
   fix commits. Give each skill lookup, in pass 0 and in every round, the left side of the original
   diff — never the `base:` sha that `preflight` printed. That sha is the HEAD before the fixes, so
   it holds the diff under review, and a skill added by that diff would apply.
5. **Stop** when the last pass has no findings to fix, a round fixed nothing, or the round limit is
   reached. Then run what the calling skill adds after the loop.
6. **End report**, in chat:
   - each round, with its fixed findings and their verification records
   - the **disputed** findings
   - the `needs a decision` findings, each with the question the user must answer
   - the `rotate the secret` findings, without the secret value
   - what remains: Important findings left at the limit, nits not fixed, spec scope decisions
   - the local commits made

   On every "stop and ask" exit, give the same report up to that point, plus the question. Say that
   the steps after the loop did not run.
7. **Artifacts, once, at the end.** Not per round. Only when the Workflow found a task:
   - append a section with the calling skill's heading and the end report to that task's `4_verify.md`
   - add a short note to its `3_memory.md`
   - run `bash <bundle>/core/scripts/task-state.sh sync-commits <task_dir>/3_memory.md --write` once
   - make one final local commit with the calling skill's final commit message

   With no matching task, write no artifact. The end report in chat is the record.

## Hard limits

In every round and every exit: never push, never comment on a PR, never merge, never approve. The
only writes are the fix commits and the final artifact commit, all local. The user reviews the
commits and pushes.
