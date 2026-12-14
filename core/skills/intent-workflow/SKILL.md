---
name: intent-workflow
description: "Capture a stakeholder's problem description as an intent file before it becomes a plan-mode task - with --pr [--draft], also pushing the intent/<slug> branch and opening its pull request on the project's forge (forge.sh create) and recording pr: on the intent - with --self-approval marking one intent so its own author may approve it - querying the repo-root knowledge base (kb-index.sh query) for prior art when capturing or reviewing, let a product owner or manager review pending intents and approve or reject them, approve an intent from its PR link (/monorepo-harness-intent --approve) by recording status: approved plus a Review section on the PR branch and submitting a real approving review on the forge so the unchanged merge gate passes (or, where the project or the intent allows it and the PR author is the logged-in user, recording a self-approval instead), reject an intent from its PR link (/monorepo-harness-intent --reject) by recording status: rejected plus a Review section on the PR branch and merging it without a PR approval, and dispatch an approved intent into scoped phases with one tracker issue per phase - filing a single parent issue that groups them when there is more than one, asking first whether the work is already open and whether the intent's PR should be merged, and recording every issue it filed back on the intent - writing no spec, plan or task directory of its own. Use when the user types /monorepo-harness-intent or /monorepo-harness-intent-dispatch, describes a new feature/problem without being in an active coding task, asks to review pending intents, asks to capture an intent and open its PR (/monorepo-harness-intent --pr), asks to capture an intent its author may approve (/monorepo-harness-intent --self-approval), asks to approve an intent from its PR link, asks to reject an intent from its PR link, or asks to turn an approved intent into work."
---
# Intent Capture, Review, Reject, and Dispatch

Captures a request **before** it has been scoped into a plan-mode task, gates it behind an explicit
human approval, provides a PR-based decline route that records the decision where the approval
would have lived, and — once approved — turns it into phased, tracked work. This is the harness's
entry
point for non-engineering stakeholders — a product owner, manager, or any team member can describe a
problem without knowing which workspace or files it touches; `core/skills/agent-workflow/SKILL.md`
picks up the result later, one phase at a time.

Full format and lifecycle rules: `core/governance/intents/AGENTS.md`.

**Write in simple English.** Every file and developer message this skill produces follows
`../../governance/rules/simple-english.md` — short sentences, common words, active voice. This matters
most in **Dispatch**, whose issue titles and bodies are read by people outside the engineering pair.

## People — the team registry (optional)

When `<repo-root>/.agents/team.yml` exists, every person this skill records comes from it through
`bash .agents/monorepo-agents-harness/core/scripts/team.sh`, never from memory or a guess. It is
read-only and its exit codes decide what you do (full table: `core/team/AGENTS.md`):

- **exit 0** — use the answer. Always write the registry **name** (`team.sh get <key> name`), never the
  key: a record has to stay readable after the person leaves the registry (the forward-only rule).
- **exit 3** — not found (an unknown email, no matching entry). Fall back to what the skill did
  before: ask the developer or use what the forge reported. Never guess.
- **exit 4** — there is no registry. Behave exactly as before this section existed, and say once, in
  one line: "run `/monorepo-harness-team` to set up a team registry". Never start that setup inside
  this flow.
- **exit 5** — the registry cannot be read. Report it and ask; do not silently fall back.

## Workflow — Capture

Triggered when a stakeholder describes a new problem or feature idea, or explicitly asks to file an
intent. `/monorepo-harness-intent --pr [--draft] <description>` is the same flow carried through to an
open pull request — see "With `--pr`" after step 7. `--draft` without `--pr` is a usage error, and so
is `--pr` together with `--approve`, `--reject` or `review`: refuse before any read or write, and say
which flag to drop. `/monorepo-harness-intent --self-approval [--pr [--draft]] <description>` is the
same flow plus one frontmatter line — see "With `--self-approval`". `--self-approval` together with
`--approve`, `--reject` or `review` is a usage error too, refused the same way.

0. **Start from the default branch** (without `--pr`, which already branches from it): before
   anything is written, follow "Start from the default branch" in
   `core/skills/agent-workflow/SKILL.md`.
1. **Always ask which workspace the intent should be filed under.** Present the workspace you would
   recommend as the prompt's own suggestion, then let the author confirm or override it. Resolve the
   recommendation the same way `agent-workflow` does (`apps/<name>` or `packages/<name>`) from the
   description; an intent author may not know the codebase, so phrase it as a suggestion. **Ask it as a
   choice list** (`core/governance/rules/ask-as-choice.md`): the recommended workspace first, marked
   "(Recommended)", then up to three other workspaces the repo really has (`apps/*`, `packages/*`; the
   ones closest to the description first). The repo root counts as a workspace when the repo has no
   `apps/` or `packages/` workspace (the same routing `agent-workflow` uses). With fewer than two
   workspaces the list has one option, and a choice list needs two: then ask it as a yes/no instead,
   "File this intent under `<workspace>`?", with "Yes (Recommended)" and "No, a different workspace".
   The author types a workspace only through "Other" (or the "No" answer), for one that is not listed. A
   name that is neither a workspace the repo has nor the repo root is not an answer: ask again. Do **not** write the intent file (or any
   part of it, including the `slug`/frontmatter) until the author gives an explicit workspace in the
   current turn — a wrong workspace misroutes both the review inbox and the later plan-mode task.
2. Then decide a `slug` (`snake_case`, 3-5 words) and today's date.
3. **Ask whether to create a dedicated branch for the intent, with a name you propose.** Ask it as a
   choice list: "Create an `intent/<slug>` branch (Recommended)" (the slug from step 2) or "Stay on the
   current branch", e.g. `intent/add_login_form`. If they choose the branch, create it
   **with git** (`git switch -c intent/<slug>` or `git checkout -b intent/<slug>`) *before* writing
   the file, so the intent lives in isolation; if they decline, stay on the current branch and write
   the file there — never create a branch without the explicit in-turn answer, and never leave the
   working tree on a branch the author didn't consent to. **With `--pr` the flag is that answer**:
   skip the question, check first that `intent/<slug>` exists neither locally
   (`git show-ref --verify --quiet refs/heads/intent/<slug>`) nor on the remote
   (`git ls-remote --exit-code --heads origin intent/<slug>`). If it exists, stop and ask for another
   slug; never reuse or overwrite it. `ls-remote --exit-code` exits 2 when the branch is absent, and
   that is the only exit that means "free": any other non-zero exit (network, credentials) means the
   remote could not be checked, so stop and report it instead of going on. Then create the branch
   **from the default branch**: take `<default>` from
   `bash .agents/monorepo-agents-harness/core/scripts/forge.sh default-branch` (the same answer
   `forge.sh create` uses as the PR base; exit 3 means it cannot tell, so ask the developer),
   run `git fetch origin <default>`, and `git switch -c intent/<slug> origin/<default>`. If the fetch
   fails, or git refuses because local changes would be overwritten, stop and report that; do not stash.
4. **Ask separately whether to commit the intent file to that branch.** Only when step 3 created a
   branch, ask it as a choice list, e.g. "Commit `intent_add_login_form.md` to `intent/add_login_form`
   now?" with "Commit (Recommended)" and "Leave it uncommitted" — a distinct
   consent, not bundled with the branch question. On an explicit yes, commit the `status: pending`
   intent file to the branch; on no or when no branch was created, leave the file in the working tree
   uncommitted. Do not commit an intent unless the author answers this in the current turn — the
   intent is still `pending` and the author decides whether it lives on a dedicated commit or just in
   the working tree. **With `--pr` the flag is that answer too**: commit **only** the intent file, as
   `chore(intent): capture <title>` (`git add -- <file>` then `git commit -m … -- <file>`), after step 6
   has written it. Anything else in the working tree is left alone, unstaged — say so in the report.
5. **Query the knowledge base first, before writing the intent (mandatory)** — run
   `bash .agents/monorepo-agents-harness/core/scripts/kb-index.sh query "<1-3 keywords>"` over the
   repo-root `knowledge/` (BM25-ranked; grep fallback when `sqlite3`/FTS5 is unavailable) and read the
   top pages it ranks. This is the same read the spec stage does (see
   `core/skills/agent-workflow/SKILL.md` Phase 1 and `core/skills/knowledge-base/SKILL.md`), just one
   stage earlier. Keep their `[[wiki-link]]`s ready for the `## Prior art` section. When the query
   returns nothing, or `knowledge/` does not exist yet, record `- KB: no relevant pages` — never a
   fabricated hit.
6. Write `<workspace>/.agents/intents/intent_<YYYY_MM_DD>_<slug>.md` following the template in
   `core/governance/intents/AGENTS.md`, frontmatter `status: pending`. Fill `author:` from
   `bash .agents/monorepo-agents-harness/core/scripts/team.sh whoami` (the registry **name**, see
   "People" above); with no registry or no match, use what the author told you. Include the `## Prior art`
   section from step 5 — `- KB: [[<page>]] (knowledge/…)` per hit, or `- KB: no relevant pages` when
   there are none. Write `self_approval: true` only when the developer passed `--self-approval`. If a diagram would clarify the intent better than text alone, add an optional
   `## Visual summary` section with a mermaid diagram; do not add a diagram if it feels forced.
7. Confirm to the author what was recorded (workspace, branch, commit status) and that it now awaits
   review — do not imply it has been approved or that work will start. With `--pr`, do this after the
   steps below instead, as part of their single report.

### With `--pr` — push, open the PR, record it

`--pr` is the author's consent to branch, commit, push and open the pull request; nothing is asked
again except the workspace (step 1). It is **not** a review decision: it never enters the approve,
reject or merge path. Steps 1–6 run as above (with the flag answering steps 3–4), then:

1. **Push.** `git push -u origin intent/<slug>` — always `-u`, so the later push of `pr:` needs no
   upstream. Never push the default branch, never force-push. If the push fails, keep the local
   commit, open no PR, and report git's error.
2. **Open the PR.** Write the body to a temp file with this fixed shape, then run
   `bash .agents/monorepo-agents-harness/core/scripts/forge.sh create --head intent/<slug> --title "<the commit subject>" --body-file <tmp> [--draft] --yes`:

   ```
   Intent: `<workspace>/.agents/intents/intent_<YYYY_MM_DD>_<slug>.md`

   <3-5 lines taken from ## Problem and ## Proposed outcome>

   No code change. Approving this PR approves the intent.
   ```

   Add the adapter's agent-attribution line after it, as the adapter's rules require. The base is the
   default branch; the script resolves it.
3. **Read the script's answer.**
   - **Exit 0, `created PR <url>`** or **`already open`** → the url is the PR. Continue to step 4.
   - **Exit 3** → nothing was opened. Relay what it printed: for an MCP or skill forge it prints the
     whole request (title, head, base, body) — open the PR yourself with that server's own tool, then
     continue to step 4 with the url it returns. With no mechanism it prints paste-ready steps: a link to the forge's
     new-PR page and the title and description as plain text. Give them to the developer; do not retype
     them. On GitHub the link fills in the title and description. On Bitbucket, GitLab and Gitea it does
     not, and the output says so. `--open` / `--copy` (on the developer's say-so) open the link and copy
     the description. The branch stays pushed and the intent stays valid without `pr:`.
     `--draft` on a forge with no draft state (Bitbucket) also exits 3: ask whether to open a normal
     PR, and re-run without `--draft` only on a yes.
   - **Exit 1** → the forge refused or could not confirm. Report its message; do not retry blindly.
   - **Exit 2** → the call itself was wrong (a missing or empty argument, or no default branch it can
     find). Fix the call, for example by passing `--base <default>` from `forge.sh default-branch`, and
     run it again. Nothing was opened.
4. **Record the PR on the intent.** Set `pr: <url>` in the intent's frontmatter, commit only that file
   as `chore(intent): record PR link`, and `git push`. If this commit or push fails, report the PR url
   anyway — the PR is never lost, and `pr:` can be added by hand.
5. **Report**: the branch, the commits, the PR url (or the exact reason there is none), what was left
   alone in the working tree, and the next step: `/monorepo-harness-intent --approve <url>`.

A capture session that records several intents runs this whole sequence once per intent, one after
another: each gets its own `intent/<slug>` branch from the default branch, its own commit and its own
PR. Never put two intents in one commit or one PR.

### With `--self-approval`

The developer marks **one** intent so that its own author may approve it (issue #141). It is not an
approval: it writes no `status:` change and no `## Review`.

1. Add `self_approval: true` to the frontmatter of the intent you write in step 6. With `--pr` it is part
   of that first commit.
2. Only this flag writes the field. Review, `--approve`, `--reject` and Dispatch never add or change it.
   Without the flag, leave the line out. Never copy it from another intent.
3. When `<repo-root>/.agents/tracker.md` has a `self_approval` key with any value but `true`, the project
   forbids it: still write the field, and say in the report that it has no effect here.
4. In the report, say who may approve: the PR author for this intent, at
   `/monorepo-harness-intent-dispatch` or `--approve`.

## Workflow — Review

Triggered when a product owner/manager asks to review pending intents, or via
`/monorepo-harness-intent review`.

1. List every `<workspace>/.agents/intents/intent_*.md` with `status: pending` (grep the
   frontmatter across all workspaces, or the one named by the reviewer).
2. For each, **query the knowledge base** with the intent's own 1-3 keywords —
   `bash .agents/monorepo-agents-harness/core/scripts/kb-index.sh query "<keywords>"` over
   `knowledge/` (BM25-ranked; grep fallback when `sqlite3`/FTS5 is unavailable) — so the reviewer sees
   prior art next to the problem. Then present its
   Problem/Proposed outcome/Affected users/Constraints/Open questions, plus the ranked hits. If the
   intent has no `## Prior art` section yet, add one from this query; otherwise leave the captured
   section as it is.
3. Ask, per intent: **"Approve this intent?"** (yes / no / edit). Never change `status` without an
   explicit answer in the current turn — same discipline as
   `core/skills/agents-md-merge/SKILL.md`'s "Apply this merge to AGENTS.md?" gate.
   - **Yes** → set `status: approved`, append a `## Review` section (Decision, Reviewer, Date,
     optional Notes). **Reviewer** is the registry name from `team.sh whoami` when there is a
     registry (see "People" above), else the developer's own answer.
   - **No** → set `status: rejected`, append the same `## Review` section with a reason if given.
     The file is **never deleted**.
   - **Edit** → apply the requested changes to the intent's content, leave `status: pending`, and
     return to step 3 for the same intent.

## Workflow — Reject

Triggered by `/monorepo-harness-intent --reject <PR-url> [<PR-url> ...]`, when a developer declines
an intent that travels as a pull request. Review's interactive "no" only works on a local pending
file; this is the route for the intents that actually move as PRs (a stakeholder filing the intent
on a branch, a PR-based approval project). It records the decision **on the PR branch** — where an
approval would have been visible — and merges, so a declined intent's PR is never left open forever
with no recorded answer. A PR approval is **expected to be absent** and is never read: the
rejection itself is the decision, written in the current turn.

1. **Accept one or more intent PR links** (full URLs or `#N` refs). Per PR: resolve the ref through
   `core/scripts/forge.sh`'s ref reader (the same reader every PR touch uses — do not parse refs
   yourself), fetch that PR's head branch, and resolve the `intent_*.md` file(s) the PR changes
   relative to its base branch. No intent file on the branch → report and skip that PR.
2. **Guards, each a skip-with-reason — never a silent pass, never a write:**
   - The intent already has a `## Review` section → **refuse**. One Review section per intent,
     ever; an already-reviewed intent is changed through the interactive `review` session, not
     through a batch flag.
   - The intent is already `status: rejected` → **no-op** (a re-run of `--reject` is idempotent;
     the first Review section is never overwritten or duplicated).
   - The PR is already merged → **skip** the git and forge operations and say so; the intent file
     is untouched. The developer can reject it interactively if the local file still needs the
     record.
3. **One batch consent, plus one optional reason.** Show every resolvable PR with its intent
   title, then ask **"Reject these N intents and record the decisions on their PRs?"**
   (yes / no) and, in the same turn, one optional reason (empty is a complete answer — the Review
   section's Notes then read empty). The reason is applied to every intent in the batch.
   **No file write, commit, push or merge happens without that explicit yes in the current turn** —
   same discipline as Capture's consent questions and Dispatch's sign-off.
4. **Per PR, on yes:** set `status: rejected`, append the `## Review` section (Decision
   `rejected`, Reviewer = the developer who ran the command (registry name from `team.sh whoami`
   when there is a registry), Date = today, Notes = the reason or empty), commit **on the PR's own branch** as `chore(intent): reject <intent title>`, and push
   that branch to the PR's remote. Never main, never a force-push, never a branch the PR did not
   name. The intent file is **never deleted**.
5. **One batch merge question:** **"Merge these N PRs now?"** (yes / no / later) — a separate
   consent, the same shape as Dispatch step 9; reject+commit+push in step 3 is not a blanket
   merge approval. On yes, per PR:
   `bash .agents/monorepo-agents-harness/core/scripts/task-state.sh merge-intent-pr <intent.md> --pr <ref> --reject --yes`.
   The script's `--reject` mode swaps the approving-review gate for the intent file's own
   `status: rejected` and refuses anything else; `--yes` is the developer's in-turn answer and the
   script merges without it. On no or later, leave every PR open and name their URLs in the
   report.
6. **Report per PR:** what was written, what was pushed, what merged, and every skip with its
   reason. A batch that rejected two of three PRs reports two and one skip — a partial run records
   the partial truth, which is the truth (same rule as the `## Dispatch` block).

**Exit 1 vs exit 3 from `merge-intent-pr --reject`** are different answers, exactly as in
Dispatch: 1 means the harness read the PR and refused the merge (the PR is still open — report the
reason); 3 means it could not read the PR at all, so nothing was merged (this is the normal answer
on a forge behind an MCP server or project skill — hand the developer the PR URL). Never report a
merge that did not happen, and never fall back to merging by hand on the agent's own initiative.

**Hard never's for this workflow:** no write, commit, push or merge without an explicit yes in the
current turn; no second `## Review` section and no overwrite of the first; no delete of an intent
file; no force-push; no push to main; no forge review-state writes ("changes requested" is not
part of this flow — the file and the merge are the whole write set); no batch processing without
showing every PR and its skip reason.

## Workflow — Approve

Triggered by `/monorepo-harness-intent --approve <PR-url> [<PR-url> ...]`, when a developer accepts
an intent that travels as a pull request. The intent file becomes the decision record, a **real**
approving review is submitted on the forge so the unchanged `merge-intent-pr` gate passes, and the
PR is merged only on a separate yes. The approval is never inferred from `status: approved` alone.

**One exception: self-approval (issues #135, #141).** In a project with one maintainer the PR author is
the only possible reviewer, and the forge refuses a review on one's own PR (GitHub: `Can not approve your
own pull request`). There are two ways to allow it:

- **The whole project:** the developer sets `self_approval: true` in `.agents/tracker.md` by hand —
  **you never write that field**.
- **One intent:** the intent carries `self_approval: true`. Only capture with `--self-approval` writes it.

A `self_approval` key in `tracker.md` with any other value forbids both. The script looks for it in this
checkout, in the main checkout and on the default branch. A PR is then *self-approvable*
only when
`bash .agents/monorepo-agents-harness/core/scripts/forge.sh self-approval <ref> --intent <intent.md>`
exits 0: it is allowed, the forge says the PR author is the logged-in user **and** the PR changes intent
files only, this one included. A PR that also changes anything else needs a real review. For such a PR the
decision is the developer's yes in step 3 and the `## Review` section, no forge review is submitted, and
the merge gate accepts it (see steps 4–6). Exit 1 (not allowed, or another author) and exit 3 (cannot
tell) mean the normal path: a real approving review. A PR written by someone else always needs one. The
project opt-in is the developer's statement that they are the only reviewer, so a project with other
reviewers must not set it; it sets `self_approval: false` to block the per-intent mark.

1. **Accept one or more intent PR links** (full URLs or `#N` refs). Per PR: resolve the ref
   through `core/scripts/forge.sh`'s ref reader (do not parse refs yourself), fetch that PR's head
   branch, and resolve the `intent_*.md` file(s) the PR changes relative to its base branch. No
   intent file on the branch → report and skip that PR.
2. **Guards, each a skip-with-reason — never a silent pass, never a write:**
   - The intent already has a `## Review` section → **refuse**. One Review section per intent,
     ever; an already-reviewed intent is changed through the interactive `review` session, not
     through a batch flag.
   - The intent is already `status: approved` but has **no** `## Review` section → **skip** and
     report the malformed state (do not invent a section).
   - The intent is already `status: approved` and has a `## Review` section → **no-op** (a re-run
     is idempotent).
   - The intent is `status: rejected` → **refuse**. Approving a rejected intent is not a batch-flag
     action.
   - The PR is already merged → **skip** the git and forge operations and say so; the intent file
     is untouched.
3. **One batch consent, plus one optional note.** Show every resolvable PR with its intent title,
   then ask **"Approve these N intents and record the decisions on their PRs?"** (yes / no). Check out
   that PR's head branch before this check, because the intent file and its mark live there; stop if the
   working tree is not clean, and switch back to the branch you started on when the batch ends. Run
   `git fetch origin <default>` first, so a project that now forbids self-approval is seen. Before
   asking, run `forge.sh self-approval <ref> --intent <intent.md>` per PR (read-only) and mark each PR that exits 0 as
   **"self-approved: you are the only reviewer, no forge review"** in the list; say when the check
   could not be made (exit 3). Ask, and in
   the same turn, one optional note (empty is a complete answer — the Review section's Notes then
   read empty). The note is applied to every intent in the batch. **No file write, commit, push,
   forge approval or merge happens without that explicit yes in the current turn.**
4. **Per PR, on yes:** set `status: approved`, append the `## Review` section (Decision
   `approved`, Reviewer = the forge's confirmed login when `forge.sh approve` returned one — mapped to the
   registry name with `team.sh resolve github <login>` when there is a registry, else the login
   as the forge printed it — else the developer who ran the command (`team.sh whoami`), Date = today, Notes = the note or empty; for a
   self-approvable PR Reviewer is the author's login (the same mapping) and Notes starts with `self-approved`,
   followed by `; <note>` when there is a note), commit **on the PR's
   own branch** as `chore(intent): approve <intent title>`, and push that branch to the PR's
   remote. Never main, never a force-push, never a branch the PR did not name.
5. **Submit a real approving review** — except on a self-approvable PR, which is skipped here without an
   error and reported as "self-approved, no forge review". Per other PR: `bash .agents/monorepo-agents-harness/core/scripts/forge.sh approve <ref> --yes [--body <note>]`.
   This is what makes the unchanged `merge-intent-pr` gate pass. A forge that cannot accept the
   approval (MCP/skill-only, no mechanism, or the forge refuses it) is reported and that PR is
   **excluded from the merge question** — the decision is still recorded and pushed, but nothing is
   merged without a real approving review.
6. **One batch merge question:** **"Merge these N PRs now?"** (yes / no / later) — a separate
   consent. On yes, per successfully approved PR:
   `bash .agents/monorepo-agents-harness/core/scripts/task-state.sh merge-intent-pr <intent.md> --pr <ref> --yes`.
   The merge gate re-reads the PR's reviews and refuses a PR with no approving review or one whose
   reviewer asked for changes afterwards. The one other way through is the self-approval path: the same
   gate asks `forge.sh self-approval` again with the intent, and also needs `status: approved`, the `Notes: self-approved`
   line in the intent's `## Review` section, and no reviewer asking for changes. On no or later, leave every PR open
   and name their URLs in the report.
7. **Report per PR:** what was written, pushed, approved on the forge, merged, and every skip with
   its reason. A batch that approved two of three PRs reports two and one skip — a partial run
   records the partial truth. **Stop after approve**: report the handoff
   `/monorepo-harness-intent-dispatch <intent.md>` as the next step for any approved intents; do
   not run Dispatch in the same turn.

**Exit 1 vs exit 3 from `forge.sh approve`** are different answers. 1 means the harness tried and
the forge refused (or could not be confirmed) — report it and do not merge; 3 means the harness
could not reach the forge to write a review (MCP/skill-only or no mechanism) — hand off and do
not claim an approval.

**Hard never's for this workflow:** no write, commit, push, forge approval or merge without an
explicit yes in the current turn; no second `## Review` section and no overwrite of the first; no
delete of an intent file; no force-push; no push to main; no batch processing without showing every
PR and its skip reason; no merge without a real approving review or the self-approval path above (the file's `status: approved`
never substitutes for either); never write `self_approval` into `.agents/tracker.md` or into an intent; `--approve` and `--reject` together are refused before any write.



## Workflow — Dispatch

Triggered by `/monorepo-harness-intent-dispatch <intent.md>`, when an **approved** intent needs to
become real work. It records the approval and opens the tasks; it **never implements them** and it
**writes no spec, plan or task directory** — those belong to `/monorepo-harness-spec` and
`/monorepo-harness-plan`, one task at a time. A task here **is** a tracker issue.

**Dispatch writes exactly two files, and only when each is justified: the existing intent file's
status, `## Review` section (step 1) and `## Dispatch` section (step 8), and the confirmed tracker
cache (step 6). Nothing else — no `task_<date>_<slug>/`, no `0_intent.md`, no `1_spec.md`, no
`2_plan.md`, no `index.md` row, and never a new intent file. Every step in between is a question, a
tracker read, or a create — none of them writes anything else either.** Each phase's scope, workspace
and verification command live in its issue body, which is where a phase is tracked from now on; the
`## Dispatch` block only points at the issues, it never scopes one. (ADR
`0001-dispatch_creates_issues_not_plan_artifacts.md` — this reverses the 2026-09-25 task's ADR 0001,
whose "one task directory per phase" premise no longer holds, and its "two files" contract is amended
by ADR `0002-dispatch-records-issue-keys-in-a-dispatch-block.md`. The duplicate check and the merge
question are in ADR `0002-dispatch_gates_open_work_and_consents_pr_merge.md`; the epic and the
parent link are in ADR
`0001-the-epic-is-a-parent-issue-on-the-ordinary-create-path.md`.)

1. **Confirm the approval, PR first.** The human decision lives on the intent's PR; the local file is
   the record of it. Read the intent's optional `pr:` field, then run:
   - `pr:` names a pull request on **any** forge →
     `bash .agents/monorepo-agents-harness/core/scripts/task-state.sh check-intent-approved <intent.md> --pr <ref>`
   - no `pr:` field at all → the same command without `--pr`.
   The script reads the PR through `core/scripts/forge.sh`, which decides the forge from the ref's own
   host, then `.agents/tracker.md`'s `forge:`, then the `origin` remote, and reaches it with that
   platform's CLI (`gh` / `glab` / `bb` / `tea`) or with REST using a token the project already
   exports. **Do not assume GitHub**, and do not check for a CLI yourself first: the script
   probe-verifies a real read and reports which rung it used.
   The script names the source it accepted. If it exits non-zero, report the reason and **stop** — do
   not write a file, do not ask about workspaces, do not create an issue. A `pending` intent has not
   been agreed to yet. The one exception is a marked intent (next bullet).
   - **A marked intent (`self_approval: true`, issue #141).** Read this field before the check above. A
     real approving review still wins and is recorded like any other. When the check refuses, the
     intent is marked and it has no `## Review` section, do this.
     - **Get onto the right branch first** (only when the intent has a PR). First run
       `bash .agents/monorepo-agents-harness/core/scripts/forge.sh state <ref>`. OPEN → fetch and switch to
       the PR's head branch, as Approve step 1 does. MERGED → switch to the default branch and
       fast-forward it; do not fetch the PR's branch, it may be gone. CLOSED or exit 3 → report and stop.
       Stop if the working tree is not clean, and remember the branch you started on.
     - Run `git fetch origin <default>` before the pre-check, so a project that now forbids
       self-approval is seen.
     1. Run `bash .agents/monorepo-agents-harness/core/scripts/task-state.sh check-intent-self-approvable <intent.md>`
        (read-only; it uses the intent's `pr:`). Exit 1 is a refusal and exit 3 means it could not
        look: report the reason and stop. Write nothing.
     2. Exit 0 → ask **"Self-approve this intent and continue?"** (yes / no). No → stop, write nothing.
     3. Yes → set `status: approved` and append the `## Review` section: Decision `approved`; Reviewer =
        the author login the script printed (mapped with `team.sh resolve github <login>` when there is
        a registry), or, for an intent with no PR, `team.sh whoami`, else the developer's own answer;
        Date = today; Notes `self-approved`.
     4. An **open** PR: commit only the intent file on the PR's own branch as
        `chore(intent): approve <title>` and push that branch, as Approve step 4 does. Never the default
        branch, never a force-push. A **merged** PR: write the file only; commit and push nothing, and
        skip steps 2 and 9. No PR: write the file only.
     5. Run the check at the top of this step again. It must pass before dispatch goes on.
     - When dispatch ends, switch back to the branch you started on; git carries the uncommitted
       `## Dispatch` block and `tracker.md` with you. If git refuses, stay and say which branch holds them.
   - **The approval could not be read** (no mechanism reaches that forge, or the PR is unreadable) →
     the approval is **UNKNOWN**, which is neither a yes nor a no. Report that in those words and stop.
     **Never** re-run without `--pr` to fall through to the file's own `status: approved`: the agent
     that wrote that line is not the human whose approval it claims to record. From 0.4.0-rc.7 the
     script refuses this itself, and you must not route around it.
   - **A project MCP server or skill is the only way in** → the script prints
     `probe result=agent-only` and exits 3, naming the config file and the server (or the skill path).
     A shell script cannot call an MCP tool, so **you** make that call with your own tools, apply the
     same rule (at least one approving review, and no reviewer whose *latest* review requests
     changes), and report what you read. Merge only on the developer's explicit yes in the current
     turn, and only with a merge commit. If you cannot read it either, say the approval is unknown.
   - **Accepted from a PR** (`source: PR …`) while the file still says `pending` → set `status:
     approved` and append the `## Review` section, taking **Reviewer** and **Date** from the script's
     output. Never invent either.
   - **Already `approved` in the file** → change nothing. The section is already there.
   - **Accepted as `self-approved by <login>`** → the project or the intent allows it, the PR author is
     the logged-in user and the intent's `## Review` section already says `Notes: self-approved`. That is a
     complete approval: do not stop on the missing forge review and do not ask for one. The file must
     already carry it (written by `--approve`, or by the steps above); if it does not, the script
     refuses and says why.
   - **Self-approval check (registry only).** This is a different thing from the opt-in above: Resolve the approver's forge login with
     `team.sh resolve github <login>` and the intent's `author:` with `team.sh resolve name "<author>"`.
     When both resolve to the **same key**, say "self-approval" in the run report, naming the person.
     It is a fact to report, not a block — whether self-approval counts is the project's rule. If
     either side does not resolve (exit 3), say the check could not be made; never infer a match
     from similar spellings.
2. **Hand the approval to the PR, if the intent names one.** An intent may carry an optional `pr:`
   frontmatter field. When it is present, push the commit that carries the approval (the one adding
   its `## Review` section) to that PR's branch with `git push <remote> <sha>:<branch>`, then report
   the remote ref. No `pr:` field → skip this step silently. Never force-push, never guess a branch,
   never push anywhere the user did not name in this turn.
3. **Settle the workspace scope.** Derive the **primary** workspace the way `agent-workflow` does
   (`apps/<name>` or `packages/<name>`), list any **secondary** workspaces the intent touches, and
   ask the user to confirm — present your recommendation first. Write nothing before they answer.
   - **Do not take the secondary workspaces from the intent's wording alone.** An intent that changes
     a contract (an API response, an event, a shared type, a schema, a config shape) usually has
     consumers its text never names — especially when its Problem is written from a user's point of
     view ("a user cannot see X") and its Proposed outcome from a producer's. **Before proposing
     phases**, list every workspace that consumes what the intent touches. Find them with the
     workspace list, `.harness-map.json`, the workspaces' own `AGENTS.md`, or a grep of the contract's
     name across the repo — read-only, and say which you used.
   - **Record one decision per consumer: a phase, or "no change" with a reason** ("reads the field
     but ignores unknown ones"; "ships in a later release, tracked in #N"). A consumer with neither is
     an unanswered question, not a "no" — ask the developer in this step. Show the decisions next to
     the workspace scope so a missing client phase is visible *before* the table in step 5, not after
     the developer has to ask for it.
4. **Split into phases: 3 to 5.** Each phase needs a title, its workspace, a 2-4 sentence scope, a
   verification command, and its issue title + body. **A phase is worth its own review.** If it is one
   edit, one file, or something no reviewer would look at separately, it is not a phase — fold it into
   a neighbour. Equally, do not split a phase that only makes sense as a whole. Give every phase a
   `snake_case` slug (3-5 words, `[a-z0-9_]`), unique across the **whole intent**, so two issues never
   describe the same work.
5. **Get the sign-off.** Show the phase table — number, title, workspace, verification, and (with a
   team registry) **assignee** — and ask
   **"Start these N phases?"** (yes / edit / fewer). A "fewer" answer means re-split and ask again.
   No issue exists before an explicit yes in the current turn.
   - **Open questions that change the issue tree are asked here, before any issue exists.** If the
     intent (its Open questions, or anything you found in step 3) leaves undecided something that
     would change the **number, order or workspace** of the phases — "does a client show this in the
     same release?", "is this one change or two?", "which workspace owns it?" — ask it in this step,
     with your recommendation first, and fold the answer into the table. **Never copy such a question
     into an issue body** and file anyway: an issue that opens with the question its own split depends
     on was filed too early. Questions that do **not** change the tree (naming, wording, an
     implementation detail a phase will settle) may stay in the issue body.
   - **Two or more phases means one parent issue, so ask about it in the same breath.** At **N ≥ 2**
     the table grows an **Epic** row (its title and the tracker it will live on), and the question
     becomes **"Start these N phases under an epic?"** (`yes` / `no epic` / `edit` / `fewer`). The
     epic is a consent, not a detail: the developer's "no epic" answer is as valid as "yes", and
     without a "yes" no epic is created — the phases are then filed flat, which is exactly what
     happens today.
   - **At N = 1 there is no epic, no epic row and no extra question.** One phase grouped under a
     parent of its own is an extra issue on the board that groups nothing. Never invent a second phase
     to justify one.
   - Propose the epic title yourself: the intent's own short title, since the epic *is* the intent
     on the board. Do not paste the intent's whole body into the epic — the phases carry the detail.
   - **Assignee (team registry only; never assign on a guess).** For each phase run
     `bash .agents/monorepo-agents-harness/core/scripts/team.sh assignee <phase workspace>` and show the
     answer in the table's Assignee column: **one key** → propose that person; **several keys** → the
     developer picks one of them in the same answer as the sign-off; **`ask`** → the developer names
     someone or says "unassigned". No policy ever picks for them. The Assignee column is part of the
     sign-off, so it is not a second consent round. Exit 4 → no column, no question: file as today.
6. **Find the tracker, then confirm it with the developer.** The tracker belongs to **this
   consumer project**, never to the harness. In this order:
   a. **If `<repo-root>/.agents/tracker.md` already records a platform, use it.** Do not ask
      again. The developer can still change it on purpose, with `--tracker <platform>`.
   b. **Otherwise infer it, read-only:**
      `bash .agents/monorepo-agents-harness/core/scripts/tracker-issue.sh --infer` prints
      `platform= target= source= origin=` and exits 0. It reads **this project's** `origin` remote
      only — `github.com` → github, `bitbucket.org` → bitbucket, `gitlab.com` → gitlab, anything
      else → `unknown`. The harness's own repo, `.harness-map.json` and `VERSION` are never a
      source. Show the developer the inferred platform **and** its target.
   c. **Ask, in one question, with three answers:** the inferred one (recommended), **a different
      platform**, or an explicit `--tracker <platform>`. Something like "This project tracks work
      in `<platform>` — is that right, or do you file it somewhere else?" **Never create an issue
      on an unconfirmed guess, and never write the cache before the developer answers in the current
      turn.** A different answer always wins over the inferred one.
   d. **On an answer, write `<repo-root>/.agents/tracker.md`** — frontmatter `tracker:`,
      `target:` (a GitHub `owner/name`, a Jira project key, a Linear team key) and `confirmed:`
      (today's date), plus a line of prose saying the harness reads it and that editing it by hand
      is fine. It is the consumer's own file: not `.harness-map.json`, not a bundle file. Keep every other
      key and line of an existing file; never drop, add or change `self_approval`.
   **If the confirmed platform is not `github`, `jira` or `linear`, ask the developer how their team
   files work in it and what its target is** (a project key, a board, a URL shape, a CLI they
   already run), and record that answer. The harness does not guess at a platform it does not know
   and never falls back to some other repository. For `jira` and `linear` — recognized, but needing
   an MCP server, project skill, or CLI that **the developer** installs — hand off to that tooling;
   if none is available the script prints paste-ready text and the phase records "no issue yet". The
   harness never asks for a credential and never stores one. Only **github** (GitHub Issues, created
   through the `gh` CLI) is implemented for *creation* in this version. The open-work **read** in
   step 7 goes through `core/scripts/forge.sh` and so works on any forge that project can reach —
   but it reads that project's own board, which for a confirmed `jira` or `linear` tracker is still
   the Jira or Linear board, not a GitHub one. Tracker and forge are separate questions (ADR
   `0003-forge_axis_is_separate_from_the_tracker_axis.md`); never answer one with the other.
7. **Check whether the work is already open, then ask.** Read-only, and **before the first issue
   exists** — a duplicate is cheap to prevent here and expensive to notice a week later:
   `bash .agents/monorepo-agents-harness/core/scripts/tracker-issue.sh --list-open --search <word> [--search <word>] --tracker <platform>`
   Pick **1-2 distinctive words** from the intent's *proposed outcome* and the phase titles — nouns a
   search will actually match, not a sentence. It prints `open-match count=<n>`, then one
   `#<number>\t<title>\t<url>` row per open item.
   - **count=0** → nothing to ask. Go to step 7.5, or to step 8 when there is no epic.
   - **count>0** → show **every** row and ask **"This work may already be open — create these phases
     anyway?"** (create anyway / stop / re-split). Nothing is created without an explicit yes in the
     current turn. "stop" and "re-split" both end the dispatch here: leave the intent approved, file
     no issues, and say what is already open so the developer can merge the phase list into it. On
     "create anyway", one of those rows may still become the epic in step 7.5 — but only if the
     developer names it.
    - **exit 3** (no mechanism reaches that tracker — CLI missing or unauthenticated, no token the
      project exports — or a platform the harness recognizes but does not implement) → the check could
      **not** be performed. Say so in those words — "I could not check whether this is already open" —
      name the reason, and continue. The check is advisory, and issue creation on that same path fails
      immediately anyway. Record it in the final report, so a skip is never silent. **Unknown is never
      "nothing is open"**: if the script cannot read the board, do not answer the question yourself
      from memory either.
   - **exit 1** (guard failure — e.g. the harness repo itself as the target) → report and stop.
   - **exit 2** (usage error, e.g. no `--search`) → that is a bug in the call, not a board state.
     Fix the call and retry once; if it still fails, report it and continue.
    This step **writes nothing**: no comment, no label, no assignment, no close, no edit on what it
    finds. It reads the board so the same work is not filed twice. (ADR
    `0002-dispatch_gates_open_work_and_consents_pr_merge.md`.)
7.5. **File the epic, or reuse one. Only when step 5 asked for one and got a "yes".** An epic is
   nothing special to the script: it is an ordinary issue, and the children hang off it with
   `--parent`. It is created **here**, after the open-work check (so a candidate is already known) and
   **before** step 8, because the children's link needs the epic's number. In order:
   - **Reuse the epic this intent already filed.** If the intent's newest `## Dispatch` block names an
     epic, use that number and **create nothing**. This is what makes a re-run of dispatch safe.
     Report that you reused it, and skip to step 8.
   - **Reuse an issue the developer nominates.** If the open-work check in step 7 found a candidate and
     the developer says in this turn that one of those is the epic, that issue becomes the parent and
     no new epic is created. **Only on that answer** — never match a title yourself, and never link
     children under something the developer did not name in this turn.
   - **Otherwise create it.** `core/scripts/tracker-issue.sh --title "<epic title>" --body-file <file>
     --create` with a body carrying the intent's problem in a few lines, a link to the intent file, and
     the list of phase titles it will hold. The script prints `tracker-issue: created number=<n>` and
     then the URL — **keep that number**, step 8 links every child to it.
   - **exit 3** (a `jira`/`linear` tracker the harness does not create on, no `gh`, or an installed
     `gh` too old to set a parent) → **no epic, and the phases are still filed, flat, without
     `--parent`.** The epic is "no issue yet" in the report and in the `## Dispatch` block. The
     grouping is worth having; it is never worth blocking the work for. **Never** skip a phase because
     its parent is missing.
   - **exit 1** (guard failure, e.g. the harness repo as the target) → report and stop, as step 7 does.
8. **Open the issues, then record them on the intent.** Three parts, in this order:
   - **Open all phases' issues before reporting back**, not one phase per turn. For each approved phase,
     compose the issue title and body from the phase row — scope, workspace, verification command, and
     a link to the intent file — then run
     `core/scripts/tracker-issue.sh --title "<issue title>" --body-file <file> [--parent <epic number>]
     [--assignee <id>] --create`. Pass `--parent` **only** when step 7.5 produced an epic number, and pass the same
     number to every phase. Pass `--assignee` **only** with the person the developer confirmed in step 5,
     as that tracker's own ID — `team.sh get <key> ids.<tracker platform>` (`ids.github` for GitHub,
     `ids.jira` for Jira, and so on); the epic itself is not assigned. No ID recorded for that tracker →
     file the phase unassigned and say so. The script prints `created number=<n>` and then the URL;
     **keep both**.
   - **Append the `## Dispatch` block to the intent file.** One block per run, appended after any
     existing one, never rewritten, holding today's date, the tracker, the epic (omitted entirely when
     there is no epic) and one line per phase slug with the `#<number>` and URL the create actually
     returned — or `no issue yet (<reason>)` for a phase that did not get filed. Format and rules:
     `core/governance/intents/AGENTS.md`. **Only what the script printed goes in it**: never infer a key
     from a title, never carry one over from an earlier turn, never invent one for a phase that
     returned exit 3. A dispatch that filed two of three phases records two keys and one
     `no issue yet` — a partial run records the partial truth, which is the truth.
   - **Write no other file.** The body is the phase record; the `## Dispatch` block is only a pointer
     at the issues. Do not create `task_<YYYY_MM_DD>_<phase_slug>/`, do not write `0_intent.md`,
     `1_spec.md` or `2_plan.md`, and do not add a row to `artifacts/index.md`: those are
     `/monorepo-harness-spec` and `/monorepo-harness-plan`'s to write, one task at a time, and an
     `index.md` row indexes a task directory that does not exist here. Delete the throwaway body files
     you passed to `--body-file`.
9. **Ask whether to merge the intent PR — and merge only on a yes.** The intent's PR is where the
   approval is visible to other people, and leaving it open forever is the one piece of unfinished
   business this command creates. So it is the **last** step, and it is a question:
   - **No `pr:` field on the intent** → skip this step silently; there is nothing to merge.
   - Otherwise first show what *would* happen, read-only and with nothing merged:
     `bash .agents/monorepo-agents-harness/core/scripts/task-state.sh merge-intent-pr <intent.md> [--pr <ref>]`
     It prints the ref, the title, who approved it and when, and the merge state. Then ask
     **"Merge the intent PR (#N) now?"** (yes / no / later).
   - On **yes**, re-run the same command **with `--yes`**. That flag is the developer's in-turn answer
     and the script refuses to merge without it. On **no** or **later**, skip it and name the PR URL in
     the report so it is not forgotten.
   - The script re-checks the approval itself and will not be talked out of it: a PR with no
     approving review — or one whose reviewer asked for changes *after* approving — is never merged.
     The only exception is a self-approved PR (allowed by the project or the intent, author is the
     logged-in user, `Notes: self-approved` on the intent), which the script names as such.
     It merges with a merge commit and nothing else: **no `--admin`** (bypassing branch protection is
     the developer's decision, not the harness's), **no `--delete-branch`** (never asked for), no
     squash, rebase or auto. A repository that forbids merge commits makes it exit 1 with the PR
     still open — report that and stop, do not try another method.
   - An **already-merged** PR is a no-op whatever its reviews say: the script reads the PR's state
     before the gate, prints "already merged" and exits 0. A re-run therefore never fails on a PR that
     is already done, which is what makes the step safe to repeat.
   - **exit 3** → nothing was merged, and the reason is on stderr: the harness could not read the PR
     at all, so it could not verify an approval. **This is the normal answer on a project whose PR
     lives behind an MCP server or a project skill** — the script names the config and the server, and
     you make the call with your own tools using the same rule (at least one approving review, no
     reviewer's *latest* review requesting changes), merge only on the developer's explicit yes in
     this turn, and only with a merge commit. If you cannot read it either, say the approval is
     unknown and give the developer the PR URL to merge by hand. **Never** report a merge that did not
     happen, and never fall back to the intent file's own `status: approved`.
   Merging last is deliberate: if a phase fails to file, or the duplicate check stopped the run, the
   approval is still sitting on an open PR where a human can pick it up — rather than merged as work
   that was never dispatched.
10. **Hand off and stop.** Report the epic (its number and URL, or that there was none, or "no issue
     yet" with the reason), each phase's issue number and URL, the `## Dispatch` block you wrote on the
     intent, whether the open-work check could be run, and what happened to the intent PR (merged, left
     open with its URL, or no `pr:` field), then the command that starts the work:
     `/monorepo-harness-spec <intent.md>` — it refuses an unapproved intent, links the intent as
     `0_intent.md`, and writes `1_spec.md`; then `/monorepo-harness-plan` and `/monorepo-harness-build`,
     one phase at a time. There is no `<2_plan.md>` to hand over, because dispatch never writes one. A
     phase's scope is re-derived from its issue plus the intent, so read the issue before scoping it —
     and start with the epic issue, which is the parent of all of them.

**`tracker-issue.sh` exit codes** — 0 done (tracker inferred, open work listed, dry-run printed, or
the issue created), 1 guard failure, 2 usage error, **3 not done** (no mechanism can read that
board — CLI missing or unauthenticated, or no token the project exports; a confirmed platform the
harness recognizes but does not implement, such as `jira` or `linear`; or an installed `gh` too old
to set a parent, which only bites when `--parent` is passed). On 3
from step 8, tell the user how to open the phase by hand or with their own tooling, note it in your
report, and continue with the remaining phases; on 3 from step 7, say the duplicate check could not
run; on 3 from step 7.5, say the epic could not be filed and carry on **without** `--parent` on the
phases. On 1, report and stop — including a phase whose `--parent` link the tracker refused, which
means that phase was **not** created, so the report must not name it. Never report an issue that does
not exist, and never report a merge that
did not happen.

**`merge-intent-pr` exit codes** — 0 the PR is merged, or already was, or (without `--yes`) nothing
was merged and the summary was printed; 1 refused, with the reason (no approving review, not open,
conflicts, or the forge refused the merge — the PR is still open in every one of those cases); **3 not
done** — no mechanism could read the PR, so the approval is unknown and nothing was merged. 1 and 3
are different answers: 1 means the harness looked and said no, 3 means it could not look. Handle them
differently and never report either as a merge.

**Hard never's for this phase:** no source-file edits, no `task_<date>_<slug>/` directory, no
`0_intent.md` / `1_spec.md` / `2_plan.md` / `3_memory.md` / `4_verify.md`, no `artifacts/index.md`
row, no new or renamed intent file, no implementation of any phase, no issue without an explicit yes,
**no epic unless the sign-off table asked for one and got a "yes"**, **no epic for a single-phase
dispatch**, **no second epic when the intent's newest `## Dispatch` block already names one**, **no
child linked to a parent the developer did not name in this turn** (whether that is a created epic or
a nominated existing issue), **no issue key in a `## Dispatch` block that the script did not print**,
**no automatic duplicate matching** (show the candidates, let the developer decide — never skip, merge
or silently retitle a phase because an issue looks similar), **no comment, label, assignment, close or
edit on any issue the open-work check finds**, **no phase list proposed before the consumers of the contract are listed and decided**, **no open question that changes the number, order or workspace of the phases carried into an issue body**, **no PR merge without an explicit yes in this turn**,
**no `--admin`**, no branch deletion, no token or credential read or write, no push to a branch the
user did not name, no re-splitting of an approved phase list behind the user's back, and — **the
harness repo (`monorepo-agents-harness`) is never an issue target and is never offered as a choice.**
It is a template, not a consumer project's task tracker. `tracker-issue.sh` refuses it as a target on
every path, `--list-open` included; do not offer it in the question either, however prominent it is in
the harness docs or the session history.

## Connection to `agent-workflow`

An approved intent is optional input to plan-mode work, not a requirement — see
`core/governance/intents/AGENTS.md`'s "Relationship to the plan/spec/memory/verify workflow" and
`core/skills/agent-workflow/SKILL.md` Phase 1. **Capture** and **Review** create nothing beyond the
intent file itself (**Capture with `--pr`** adds only the `intent/<slug>` branch and its push, the pull
request through `forge.sh create`, and the `pr:` line on the intent), **Approve** adds only the intent's status/`## Review` section (on the PR branch),
a real forge approving review (via `forge.sh approve`), and (on yes) the PR merge through
`task-state.sh merge-intent-pr` (the file never substitutes for that review); **Reject** adds only
the intent's status/`## Review` section (on the PR branch) and the merge; and **Dispatch** adds only
the intent's status/`## Review` section (step 1) and `## Dispatch` section (step 8), and the
tracker cache (step 6). Every task artifact — `0_intent.md`, `1_spec.md`, `2_plan.md`, the
`index.md` row —belongs to `/monorepo-harness-spec` and `/monorepo-harness-plan`, which run one task
at a time with their own gates, exactly as they do for an ad-hoc task. Dispatch is the step that
decides how many tasks there are and files each one as an issue; it is not a faster route through
the chain. (ADR `0001-dispatch_creates_issues_not_plan_artifacts.md`.) It also asks three questions
the rest of the chain never has to: **is this work already open on the tracker** (step 7), **should
the phases be grouped under an epic** (step 5, when there is more than one) and **should the intent's
PR be merged now** (step 9). Each one ends in a write to a shared system that cannot be undone by
re-reading the conversation, which is why each is a question first and a script second. (ADR
`0002-dispatch_gates_open_work_and_consents_pr_merge.md`; the epic is ADR
`0001-the-epic-is-a-parent-issue-on-the-ordinary-create-path.md`.)

## Edge cases

- **`--pr` and `intent/<slug>` already exists** (locally or on the remote): stop before writing
  anything and ask for another slug. Never reuse, reset or overwrite the branch.
- **`--pr` with other changes in the working tree**: only the intent file is staged and committed; say
  that the rest was left alone. Never `git add -A` or `git commit -a`.
- **`--pr` and the push fails**: the local commit stays, no PR is opened, and git's error is reported.
- **`--pr` opened the PR but the `pr:` commit or its push failed**: report the PR url first, then the
  failure. The intent is still valid without `pr:`.
- **`--pr` and the forge cannot be reached by the script** (exit 3): not a failure of the capture. The
  intent is committed and the branch is pushed; hand over the request or the paste-ready steps.
- **`--pr` is never a review decision**: it does not write `status:` or `## Review`, submit a review
  or merge anything. Approval and merge stay with `--approve` / `--reject` / Dispatch.
- **No `<workspace>/.agents/intents/` yet**: run
  `core/scripts/scaffold-workspace-agents.sh` first (it seeds `intents/AGENTS.md` for every
  discovered workspace), or create the directory manually before writing the first intent.
- **Author doesn't know the workspace**: the capture step still always asks — present your
  recommendation, and if the author genuinely can't decide, note the ambiguity in "Open questions"
  and confirm the most likely target before writing. Never silently file under the most likely
  workspace without the explicit in-turn answer step 1 requires. Same convention as cross-workspace
  plan-mode tasks.
- **Reviewer wants to bulk-approve**: still ask per intent — a single "approve all" answer is fine
  as the consent for the whole batch, but each file's `## Review` section is still written
  individually with its own timestamp.
- **A marked intent with no `pr:` field**: there is no author to check. The pre-check needs only the
  opt-in, and the yes is the decision, as in Review.
- **A marked PR intent that `review` already approved**: its `## Review` section has no `self-approved`
  note, so the gate still needs a real approving review. Say so; never add a second section or edit it.
- **`--approve` and `--reject` in the same call**: refuse as a usage error before any read or
  write, and say which flag to use.
- **`--approve` on an already-merged PR**: skip git/forge operations, report it, and do not open a
  merge question for it.
- **`--approve` on a forge that cannot accept a review**: the decision is still recorded and pushed
  (if the branch/files could be updated), but `forge.sh approve` exits 3 and that PR is excluded from
  the merge question; the PR stays open with its URL reported.
- **`--approve` where the intent says `approved` but has no `## Review` section**: skip and report
  the malformed state (do not invent a section).
- **The intent is too big for 3-5 phases**: say so and propose a different split rather than padding
  the list or running two rounds. A follow-up intent is a valid answer when the work is genuinely two
  projects.
- **The intent is too small to be a phase list**: one phase is allowed. Do not invent extra phases to
  reach three — and note that a single phase means **no epic at all**, so reaching three would also be
  the only reason an epic would appear.
- **Dispatch is re-run on an intent that already has a `## Dispatch` block**: the epic is **reused**,
  never filed twice, and the phases are re-filed as new sibling issues under the same epic. That is
  existing behaviour (re-running re-opens issues rather than overwriting anything), and the epic reuse
  is what keeps it from becoming a problem. Append a **new** block; never edit the old one.
- **The recorded epic no longer matches the current split**: the split changed, the epic did not. Reuse
  it, say in the report that the epic now covers a different phase list, and let the developer open a
  new epic by hand if they want one. Do not close, retitle or edit the old epic.
- **The developer says "no epic" to the step 5 question**: file the phases flat, write no epic in the
  `## Dispatch` block, and do not raise the question again in this run.
- **The epic was filed but the developer's token cannot set a parent** (the tracker's create is
  atomic, so this means the child was **not** created): that phase is `no issue yet (<reason>)` in the
  block and in the report. Re-run just that phase without `--parent` and say so — never report a phase
  as filed when the create failed.
- **The `gh` on this machine is too old for `--parent`**: exit 3 on the epic's children. File the
  phases flat, report that the epic exists but is unlinked, and move on. This is the designed
  degradation, not a failure to work around.
- **The intent's PR was approved but the local file still says `pending`**: normal, and the reason
  step 1 checks the PR first. Take the reviewer and date from the script's output rather than asking
  again, and report which source the approval came from.
- **The PR carries `CHANGES_REQUESTED` or only comments**: that is not an approval. The script
  refuses it; say what the PR actually says and stop. Never treat a comment or a dismissed review as
  consent.
- **The intent's `pr:` names a PR on a forge this machine cannot reach**: the script says the
  approval is **UNKNOWN** and refuses. This is correct, and there is no fallback to the intent file —
  an agent that wrote `status: approved` is not the human whose approval the field claims to record.
  Read the PR with the project's own MCP server or skill (the script names which one), or ask the
  developer. **Never** re-run without `--pr` to get a "yes" out of the file.
- **The approval came from the file because the intent has no `pr:` field at all**: still correct, and
  the one case the file is authoritative in. The script names the source; report it as you found it.
- **A phase's slug matches an existing task directory**: not a collision any more, since dispatch
  creates no directory. If `/monorepo-harness-spec` later refuses for that reason, propose a
  different slug; never overwrite an existing `1_spec.md` / `2_plan.md`.
- **A task directory already exists for this intent** from an earlier `0.4.0-rc.4` run: leave it.
  Those files are valid work; this version simply stops producing new ones. Say so rather than
  deleting them.
- **No git remote, or a non-GitHub one**: `--infer` reports `platform=unknown` (or `bitbucket` /
  `gitlab`) and step 6 asks the developer where this project's work is tracked. On a non-GitHub
  origin with `tracker: github` the script still needs `--repo <owner/name>`; with no remote at all
  there is no issue to file, so every phase is recorded "no issue yet" and left to the developer.
- **The developer names a tracker the harness does not implement**: ask how they work in it (step
  6d), record the answer, and let their own MCP server, project skill, or CLI create the issue — or
  print the paste-ready text and record "no issue yet". Never substitute a GitHub repository they
  did not ask for.
- **The developer wants the phases built now**: that is `/monorepo-harness-build <2_plan.md>` per
  phase, in the main session. Dispatch does not implement.
- **The open-work check finds something that looks like the same work**: show it and let the
  developer decide — usually the answer is one phase merged into an existing issue, which you cannot
  do (dispatch never edits an issue it did not create). Offer the honest options: stop and let them
  do it, re-split, or create the phase anyway. Never decide that two titles are "the same work". If
  they say to file the phases under one of those candidates, that is their answer, not yours — use
  that issue as the parent in step 7.5.
- **The search finds nothing but you expected it to**: the keyword was too generic. Try once more
  with a word from the proposed outcome, then move on. Do not keep searching until something turns
  up — a check that hunts for a match will find one.
- **The intent's PR was already merged**: report it and skip the merge question. The script exits 0
  for that case, so re-running dispatch on a merged intent is harmless.
- **The developer answers "later" to the merge**: the PR stays open and the report names its URL. That
  is a complete outcome, not a pending step — do not offer to merge it again later in the same run.
- **The intent has no `pr:` field**: step 9 does not exist. Do not invent a PR to merge and do not
  offer to open one.
- **`--reject` on a PR whose branch carries no `intent_*.md`**: skip that PR and say so — there is
  nothing to record the decision on. Never create an intent file inside a reject run.
- **`--reject` on an intent that was already reviewed interactively** (it has a `## Review`
  section): refuse. The interactive `review` session is the only route that changes a reviewed
  intent; a batch flag never re-decides one.
- **`--reject` with an empty reason**: valid. The `## Review` section is still written, with
  empty Notes — the decision is the record, the reason is optional, exactly as in Review step 3.
- **One PR in a `--reject` batch fails** (unreadable, no intent file, guard refusal): continue
  with the rest and name every skip in the final report. Never abort a batch half-written without
  saying which PRs were written and which were not.
- **The `--reject` merge exits 3**: nothing was merged for that PR and the reason is on stderr —
  the harness could not read the PR. Hand the developer the PR URL; the decision commit is already
  on the branch, so merging by hand loses nothing. Never retry by routing around the script.
