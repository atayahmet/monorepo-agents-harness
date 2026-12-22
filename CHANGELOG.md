# Changelog

All notable changes to the agent harness are documented in this file. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project adheres to
[Semantic Versioning](https://semver.org/), prereleases included (`0.1.0-rc.0` precedes `0.1.0`).

Every release MUST include an **Upgrade Notes** section describing anything an installed copy needs
to do beyond the normal sync (behavior changes, artifact-layout changes, manual merges).

Release procedure (harness maintainers):

1. Update `VERSION` at the repo root (SemVer: MAJOR = workflow/artifact-layout breakers, MINOR = new
   capabilities, PATCH = fixes/docs; `-rc.N` while stabilizing a release).
2. Add a `CHANGELOG.md` section with Upgrade Notes.
3. Add `changelogs/version-X.Y.Z.md` if the release needs anything the manifests cannot express —
   commands to run or manual follow-ups. Files added to the bundle or an adapter need **no** prompt:
   add the manifest row instead (`changelogs/README.md`).
4. Commit and tag the upstream repo as `vX.Y.Z` (`git tag -a vX.Y.Z -m … && git push origin vX.Y.Z`).

## [0.4.0-rc.70] - 2026-12-22

### Changed

- **The memory-gate's Stop hook is faster** (issue #146, follow-up to #144). On a checkout with many
  worktrees and task directories the hook took tens of seconds per stop. Four changes:
  - The Stop hook (`--json`) no longer scans the other checkouts for unfinished builds. That scan
    ran `git` and several processes per worktree on every stop. Default mode (commit and CI) still
    runs it and prints the warning on stderr.
  - `task-state.sh stages <dir>...` answers the stage of many task directories in one process. The
    gate uses it once instead of starting one process per directory.
  - `harness_sort_task_dirs` makes one `stat` call for all directories and no process per directory.
    Its order is unchanged.
  - `plan_may_be_build` reads each plan once instead of line by line.

### Upgrade Notes

- **Behavior change for the Stop hook.** The Stop hook no longer reports an unfinished build in
  another worktree. It still blocks on the checkout's own unfinished build. Commit and CI still
  report the other worktrees' builds as before. No manual steps.

## [0.4.0-rc.69] - 2026-12-22

### Fixed

- **The memory-gate's Stop hook no longer starts a process per finished task dir** (issue #144). The
  main candidate loop sorted every task dir in the checkout and ran `task-state.sh stage` on each one,
  so a checkout with hundreds of old task dirs took tens of seconds per stop. The gate now applies the
  same process-free prefilter that issue #138 added to the cross-checkout scan: only a plan that
  carries `build_started` is sorted or staged. The decision is unchanged, and when the stage reader is
  unreadable the gate still enforces the newest dir.

### Upgrade Notes

- No manual steps. An installed copy picks up the fix on sync, and no command needs to run.

## [0.4.0-rc.68] - 2026-12-14

### Added

- **`/monorepo-harness-intent --self-approval`** (issue #141). The flag writes `self_approval: true` on
  one intent, with or without `--pr`. Its author may then approve it with no review from another person.
  Only this flag writes the field. With `--approve`, `--reject` or `review` it is a usage error.
- **`task-state.sh check-intent-self-approvable`**: a read-only check for a marked intent. It runs before
  anything is written and checks the intent, the opt-in, the PR state, the review board and the author.
  Exit 0 allowed, 1 refused, 3 cannot tell.
- **`forge.sh self-approval`** takes `--intent <file>`, and `--opt-in-only` for an intent with no PR.

### Changed

- **Dispatch** can record the approval of a marked intent itself, after one yes. No `--approve` run is
  needed. An intent with no `pr:` field has no author to check.
- **`merge-intent-pr`** and **`check-intent-approved`** pass the intent to `forge.sh`, so they accept a
  marked intent. The other locks stay: the PR author is the logged-in user, the board is readable and
  nobody asked for changes.
- **A self-approved PR must change intent files only**, the intent itself included. This also applies to
  the project-wide setting from #135. `forge.sh self-approval <ref>` now needs `--intent <file>`.
- **A `self_approval` value other than `true` forbids self-approval wherever it is written**: this
  checkout, the main checkout or the default branch, also without the `---` lines.

### Upgrade Notes

- **The flag works in every project by default.** A project where authors must not approve their own
  intents sets `self_approval: false` in `.agents/tracker.md`. Any value but `true` forbids the flag.
- A project with `self_approval: true` that self-approved a PR with other files in it now needs a real
  review for that PR.
- The follow-ups are in `changelogs/version-0.4.0-rc.68.md`.

## [0.4.0-rc.67] - 2026-12-11

### Added

- **A rule: ask the developer as a choice first, free text last** (issue #137). Several flows asked
  open questions whose answer was one of a few known options, such as the workspace of an intent or a
  yes/no. `core/governance/rules/ask-as-choice.md` now says: a known finite set is a selectable question
  (2–4 options, the recommended one first and marked "(Recommended)"); an open value (a slug, a
  description, a ticket key) is free text; an answer that does not change the outcome is not asked, and
  the default is named in the final report. A larger set shows the top candidates and keeps "Other".
  Claude Code uses `AskUserQuestion`; an agent with no such tool prints a numbered list.

### Changed

- **`core/root-AGENTS.md`** has a new Critical Gotcha 10 and a Reference Map row for the rule, and
  Gotcha 9 asks its two worktree questions as a choice list.
- **`intent-workflow`** capture steps 1, 3 and 4 (workspace, branch, commit) ask as a choice list. The
  workspace list holds the recommended workspace and up to three that the repo really has. The skill still
  writes nothing before an in-turn answer, and `--pr` still skips the branch and commit questions.
- **`agent-workflow`** asks the worktree questions and the plan-mode question (`"Enable plan mode?"`
  keeps its text) as a choice list.
- Hard-to-reverse or outward-facing actions (push, PR, merge, delete) keep an explicit yes/no
  confirmation, with Yes and No only: an answer that is neither is not a yes. A question a skill or gate
  requires is still asked; the rule only changes how. No other skill is rewritten; they follow the rule
  through Gotcha 10.
- The workspace question handles a repo with fewer than two workspaces (a yes/no, and the repo root counts
  as a workspace). The plan-mode and intent entry points of the three adapters, and `docs/worktrees.md`,
  say "as a choice list".

### Upgrade Notes

- `core/root-AGENTS.md` changed, so the update's root `AGENTS.md` merge (step 9) offers Gotcha 10 and
  the Reference Map row. A project that edited those parts keeps its own text until it accepts the merge.
  The follow-up is in `changelogs/version-0.4.0-rc.67.md`.

## [0.4.0-rc.66] - 2026-12-11

### Fixed

- **The memory-gate's cross-checkout scan no longer starts a process per old task dir** (issue #138).
  `other_checkout_warnings` ran `task-state.sh stage` (a new bash process, about 16 ms) for every task
  dir of every other worktree that lacked `3_memory.md` or `4_verify.md`. With many old task dirs that
  made the Stop hook take about 25 s. A built-in prefilter, `plan_may_be_build`, now skips a dir whose
  plan frontmatter has no `build_started:` line, with no process. `stage` still decides for every dir
  that passes, so the warnings are the same. On a scratch repo with 800 such dirs the gate went from
  7.6 s to 0.45 s.

### Upgrade Notes

- Nothing is required. `core/scripts/memory-gate.sh` changes and reaches the project in the normal sync.
  The follow-up is in `changelogs/version-0.4.0-rc.66.md`.

## [0.4.0-rc.65] - 2026-12-09

### Added

- **Self-approval for a one-maintainer project** (issue #135). The forge refuses a review on one's own
  PR, so `/monorepo-harness-intent --approve` could not finish there. Now the developer can set
  `self_approval: true` in `.agents/tracker.md` by hand. When `forge.sh self-approval <ref>` then
  confirms that the PR author is the logged-in forge user (GitHub and GitLab), `--approve` skips
  `forge.sh approve`, writes `Notes: self-approved` in the `## Review` section, and asks the merge
  question. `task-state.sh merge-intent-pr` and `check-intent-approved` accept that PR, so
  `/monorepo-harness-intent-dispatch` does not stop on the missing review.
- **`forge.sh self-approval <ref>`**: read-only. Exit 0 when both locks hold, 1 when not, 3 when the
  author or the user cannot be read.

### Changed

- The gates still refuse a PR when a reviewer asked for changes, when the intent file lacks
  `status: approved` and the `self-approved` Review note, and when the board cannot be read. Any PR
  written by someone else still needs a real approving review.

### Upgrade Notes

- Nothing is required. A project where the author is the only reviewer can add `self_approval: true` to
  `.agents/tracker.md` (no script writes that field). A project with other reviewers should not. The
  follow-up is in `changelogs/version-0.4.0-rc.65.md`.

## [0.4.0-rc.64] - 2026-12-08

### Added

- **`core/scripts/reconcile-review-md.sh`** (issue #133): the update step that was missing for the
  root `REVIEW.md`. It moves the version marker when nothing else has to change, and writes
  `REVIEW.md.harness-proposed` when the template changed. `/monorepo-harness-update` runs it.

### Fixed

- **`agents-md-merge` reads a prerelease marker** such as `v0.4.0-rc.58` (issue #133). Before, the
  base version came out empty, so the additive adoption merge ran instead of the three-way merge and
  changes the template made to existing rules did not reach `AGENTS.md`.
- **`audit-install.sh` no longer reports a `REVIEW.md` gap that no step could close.** A file with no
  marker, or a symlink, is now a warning. A stale-marker gap names the command to run.
- **`agents-md-merge` cleanup moves its scratch folder to `.agents/.harness-trash/`** instead of
  `rm -rf` (issue #133).
- **A project name is now plain text when it fills a template placeholder.** The name comes from a
  heading or `package.json` and went into a `sed` program unescaped. A `|`, `&` or `\` broke or
  changed the result, and a crafted heading could make `sed` write a file. This affects the installer
  and the `AGENTS.md` merge.

### Upgrade Notes

- Run `reconcile-review-md.sh` once, and check `AGENTS.md` for rules that an earlier update left old.
  Both are in `changelogs/version-0.4.0-rc.64.md`.

## [0.4.0-rc.63] - 2026-12-08

### Added

- **`/monorepo-harness-security-review --auto-fix`** (issue #124), with `--fix-nits` and
  `--max-rounds <n>` as on the review command. It fixes the findings in bounded rounds and commits
  locally as `fix(security): round <k> — …`. It never pushes, comments, merges or approves. After a
  loop with fix commits, the review passes run once on them, report-only.
- **`review-fix-loop.sh decision-due <ref>`**: refuses a security fix that touches a lockfile, a
  dependency manifest, a migration or schema file, an env file, or a deployment or CI file.

### Changed

- **Some security findings are no longer fixed automatically**, also by
  `/monorepo-harness-review --auto-fix`. A change to auth, a key or secret, dependencies, a schema or
  a deployment setting is reported as `needs a decision`. So is a hardening nit that changes behavior.
- **A secret in the diff is reported as `rotate the secret`** by both review commands, also without
  `--auto-fix`. The report never shows its value.
- **`--auto-fix` needs a diff that ends at `HEAD`.** With another branch or an earlier range it stops,
  because the fix commits would fall outside the review.
- The loop is now written once, in `core/skills/pr-review/review-fix-loop.md`.

### Upgrade Notes

- Nothing to run. The sync and the adapter refresh bring the new files.
- See `changelogs/version-0.4.0-rc.63.md` for what to check.

## [0.4.0-rc.62] - 2026-12-08

### Fixed

- **A stage no longer asks for a worktree git cannot create** (issue #129). When the task branch is
  checked out in the main checkout, `worktree.sh create` creates nothing and exits **5** (it exited 1
  before). The stage asks once whether to continue there, and does not switch to the default branch.
- **`worktree.sh create` checks the stage's input files itself**: `--need <file>`, once per file. It
  creates nothing unless the start ref has each one as your checkout does, and lists the files that are
  not committed apart from the committed ones. Agents did this with a shell line before, which could
  not tell the two apart.
- **`create --check`** runs the refusals and creates nothing, so the agent learns all of this before it
  asks you.
- A task that already has a branch passes it with `--branch`, and `--check` names the main checkout's
  branch before it offers a new one. A rebase or bisect stopped on the branch counts as checked out.
- **`/monorepo-harness-spec`, `-plan` and `-build` settle the checkout before their first write**, on
  all three adapters. The worktree rule, the agent-workflow skill, `docs/worktrees.md` and the
  `/monorepo-harness-worktree` entry points say the same.

### Upgrade Notes

- `core/root-AGENTS.md` changed (the gotcha "Worktrees go through the harness script"): accept it in the
  update's `AGENTS.md` merge step.
- A script of your own that expects exit 1 for a branch in the main checkout must accept 5.

## [0.4.0-rc.61] - 2026-12-08

### Added

- **`/monorepo-harness-spec` and intent capture start from an up-to-date default branch** (issue
  #123). Before anything is written, `core/scripts/sync-default-branch.sh` switches the main checkout
  to the default branch and fast-forwards it, and says so in one line. On the default branch it only
  fast-forwards.
- It changes nothing and asks on uncommitted changes, unpushed commits, a detached head, a merge,
  rebase, cherry-pick or revert (a sequence included) or bisect in progress, a diverged default branch, no remote or a failed
  fetch, and an intent that exists only on the current branch. It never rebases, resets, stashes or
  deletes, and never overwrites an ignored file.
- In a worktree it asks first. On a yes it prints the main checkout and the command that moves the
  session; the developer runs it.
- Revising a spec keeps the current branch, in a worktree too, while the branch holds a version of
  the spec that the default branch does not.
- The fetch runs `ssh` in batch mode, so a password prompt cannot hang the command; a project's own
  `GIT_SSH_COMMAND`, `GIT_SSH` or `core.sshCommand` is used as it is. Submodules are not updated: the
  ones left behind are named.

Unchanged: `--approve`, `--reject`, `review`, `--pr`, `-plan`, `-build`, `-intent-dispatch` and a
spec written on plan-mode exit.

### Upgrade Notes

- Behavior change: the two commands now leave a clean, pushed feature branch for the default branch.
  There is no setting that turns this off. Run `/monorepo-harness-update` as usual; nothing else to do.

## [0.4.0-rc.60] - 2026-12-08

### Added

- **`/monorepo-harness-review` applies the project's own code-review skills** (issue #122). Each match
  is one extra pass after the built-in ones, in the report-only run and in every `--auto-fix` pass. The
  report has an `Extra review skills:` line and each finding names its skill. `REVIEW.md` stays the
  policy: an extra skill only adds passes.
- A skill matches on the `name` or `description` in its frontmatter: `code review`, `pr review`,
  `pull request review`, `diff review`; `review`/`reviewing` followed by `code`, `diff`,
  `pull request` or `PR`; `coding conventions`, `code conventions`, `coding standards`, `code style`,
  `style guide` or `review checklist`. A bare `review`, `conventions` or `checklist` does not match.
  Nothing has to be added to a skill.

### Changed

- `core/scripts/security-skills.sh` is now `core/scripts/project-skills.sh <security|review>
  <base-ref> [<head-ref>]`, one lookup for both commands. Folders, merge-base reading and the
  security rule are unchanged.

### Fixed

- The `--auto-fix` loop now says which ref the skill lookups get: the left side of the diff, never the
  `base:` sha that `preflight` prints. That sha holds the diff under review, so a lookup given it would
  load skills that the diff added.

### Upgrade Notes

- Update as usual; the new script comes with the bundle and the old one goes with it.
- The review can now load skills that you already have. Check the `Extra review skills:` line of your
  next review.
- If your own tooling calls `security-skills.sh <base-ref>`, change it to
  `project-skills.sh security <base-ref>`.

## [0.4.0-rc.59] - 2026-12-08

### Added

- **`security-review` applies the project's own security skills** (issue #121). The new read-only
  `core/scripts/security-skills.sh` looks in `.agents/skills`, `.claude/skills`, `.codex/skills`,
  `.opencode/skill(s)` and the `skill` entries of `.agents/.harness-map.json`. Each match is one extra
  pass after the built-in ones, and the report has an `Extra security skills:` line. The closing
  security pass of `/monorepo-harness-review --auto-fix` does the same.
- A skill matches on its frontmatter only: `security`, `owasp`, `vulnerability`, `threat model` or
  `secret scan` in the `name`; `security review/audit/check/checklist/scan`, `threat model`,
  `vulnerability scan`, `secret scan` or `owasp` in a `description` sentence with no negation. There is
  no marker to add. A skill that does not match is skipped.
- Skills are listed and read from the merge base, so a pull request cannot add or change the
  instructions of its own review. An extra skill only adds checks; it takes no action.

### Upgrade Notes

Nothing to run. From now on a matching project skill is applied in security reviews: the report names
it. A skill that should apply but does not needs one of the phrases above in its `description`. A
project skill may reuse a harness skill's name (for example `security-review`). The names
`monorepo-harness-*` and `monorepo-self-improve` stay the harness's own and are never picked.

## [0.4.0-rc.58] - 2026-12-07

### Changed

- **One yes, then the stage continues inside the worktree** (issue #125, Claude Code). Until now the agent
  stopped after `worktree.sh create`, you typed `/cd <path>` and ran the stage command again. Now the agent
  asks one question before the stage writes anything; after a yes it creates the worktree, moves the
  session with Claude Code's `EnterWorktree` tool and starts the stage again there. Claude Code also shows
  its own permission prompt for that move. The yes covers one stage.
- Before it asks, it checks that the stage's input files are the same at the ref the worktree starts
  from, and creates nothing when one is missing or differs. After a no it creates and writes nothing.
- It asks again after you review the branch when the branch already existed or `create` reports differing
  agent files. A failed `create` never moves the session. It still shows the command instead when the
  tool is missing or refuses, or the run is unattended.
- Codex and OpenCode are unchanged: you perform the move. No adapter setting is written.
- The worktree rule, the agent-workflow skill, the three `/monorepo-harness-worktree` entry points,
  `docs/worktrees.md`, `PORTABILITY.md` and the Claude Code adapter README say so.

### Upgrade Notes

`core/root-AGENTS.md` changed (the gotcha "Worktrees go through the harness script"). `worktree.sh` did
not change. Upgrade prompt: `changelogs/version-0.4.0-rc.58.md` (accept the new gotcha text in the
`AGENTS.md` merge step, or the agent keeps stopping after `create`).

## [0.4.0-rc.57] - 2026-12-05

### Added

- **A fresh install seeds each workspace's `AGENTS.md` and pointer file** (issue #115). For every workspace
  except the repo root that has no `AGENTS.md`, `scaffold-workspace-agents.sh` (so `install-harness.sh`)
  writes a short one from facts a script can read: the package name, the `package.json` scripts as a
  commands table (`pnpm --filter`, `yarn workspace` or `npm run -w`, from the lockfile), and a link to the
  root `AGENTS.md`. Line 1 marks it as a seed, so `/monorepo-harness-init` replaces it through its usual
  diff. The pointer link comes from `agents-tree.sh link`. An existing `AGENTS.md` or a plain `CLAUDE.md`
  is never changed.
- **`install-harness.sh --adapter <claude-code|codex|opencode>`** (repeatable) installs the core, then each
  adapter, with one combined `Needs you:` list, then runs `audit-install.sh`. An unknown name exits 2
  before anything is written; a failing step exits 1. Without the flag nothing changes.
  `install-adapter.sh --followups-file <path>` is how the adapter hands its follow-ups to the caller.
- **`.agents/pointers.txt`** names the pointer files, one per line. `agents-tree.sh` `survey`, `link` and
  `lint` read it; an unlisted pointer is not created and not required. A new adapter-manifest verb,
  `pointer <name>`, adds a name to it (claude-code: `pointer CLAUDE.md`), so Claude Code always keeps
  `CLAUDE.md`. `audit-install.sh` reports an existing list that leaves it out.

### Changed

- **No `.agents/pointers.txt` means `CLAUDE.md` only.** `link` stops creating `GEMINI.md`, and `lint` stops
  failing when it is missing. Existing `GEMINI.md` links stay. A Gemini project lists `GEMINI.md` in the file.
- `audit-install.sh` reports a workspace without an `AGENTS.md` as a gap.
- `INSTALL.md` and the README quickstart are one command; `INSTALL.md` stays under 100 lines.

### Upgrade Notes

`core/root-AGENTS.md` did not change. The bundle sync copies the scripts, the seed template
`core/workspace-agents-template/AGENTS.md` and the new adapter manifest row. Upgrade prompt:
`changelogs/version-0.4.0-rc.57.md` (a workspace without an `AGENTS.md` shows up in the audit; Gemini users
create `.agents/pointers.txt`).

## [0.4.0-rc.56] - 2026-12-05

### Changed

- **The worktree rule says how the session gets into the worktree** (issue #108). Until now the rule and
  the agent-workflow skill said "work in the path it prints" and nothing about the move, so an agent
  that ran `worktree.sh create` alone could keep working from the main checkout, where the stop gate
  only warns about the worktree's task. The rule and the skill now say: show the developer the printed
  path and the command that moves the session there, run the task's stages only after the session is
  inside the worktree, and never run the move yourself. In an unattended run, with no developer to move
  the session, the agent stops after `create`, hands off the path and the command, and runs no stage
  from the main checkout.
- **`worktree.sh create` ends with one stderr line**, `your session stays where it is`, that says to
  move the session into the printed path, run the task's stages there, and read `docs/worktrees.md`
  ("Move work into the worktree") for the commands. It is printed for a new worktree and on a re-run.
  stdout is still the path alone and the exit code does not change.
- `docs/worktrees.md` documents the line and the unattended case.

### Upgrade Notes

`core/root-AGENTS.md` changed (Critical Gotcha "Worktrees go through the harness script"). The update's
`AGENTS.md` merge step offers the new text with your approval. The bundle sync copies
`core/scripts/worktree.sh`, `core/skills/agent-workflow/SKILL.md` and `docs/worktrees.md`. Upgrade
prompt: `changelogs/version-0.4.0-rc.56.md`.

## [0.4.0-rc.55] - 2026-12-05

### Added

- **`forge.sh create` prints a one-click new-PR link when nothing can open the PR** (issue #114). With no
  CLI, token, MCP server or project skill, `create` still exits 3 and opens nothing, but the paste-ready
  block now has a link built from the `origin` remote with every value percent-encoded (`&`, `#`, `%`,
  space, newline, non-ASCII), then the title and the description as plain text. On GitHub the link also
  fills in the title and the description (`compare/<base>...<head>?quick_pull=1&title=...&body=...`, on
  the remote's own host); a description that would push the link past 6000 characters is left out of it
  and printed instead. Bitbucket Cloud ignores `title` and `description` in the URL (tested), and GitLab
  and Gitea are unconfirmed, so their links carry no prefill and the output says the form will not be
  prefilled from the link; for Bitbucket it adds that a one-commit branch is prefilled from its commit
  message. A forge gets title/body parameters only after a test on a real repository.
- **`forge.sh create --open` and `--copy`**: open that link (`open` or `xdg-open`) and put the
  description on the clipboard (`pbcopy`, `wl-copy` or `xclip`). Both are optional, create-only, ignored
  when the harness can open the PR itself, skipped with one line when the tool is missing, and never run
  under `--explain`. `create` still never pushes.

### Changed

- The paste-ready link for GitLab, Bitbucket and Gitea now percent-encodes branch names (the `/` stays),
  and the GitHub link uses the remote's host instead of `github.com`.

### Upgrade Notes

Nothing to run. The bundle sync copies `core/scripts/forge.sh` and `core/skills/intent-workflow/SKILL.md`.
`core/root-AGENTS.md` is unchanged. Upgrade prompt: `changelogs/version-0.4.0-rc.55.md`. Not verified: GitLab and Gitea prefill, and Bitbucket with several
commits. GitLab push options (`-o merge_request.create`) are a separate decision.

## [0.4.0-rc.54] - 2026-12-05

### Fixed

- **`forge.sh` builds pull-request URLs from the web host, not the SSH endpoint** (issue #113). A
  Bitbucket remote such as `git@ssh.bitbucket.org:o/n.git` made the paste-ready URL
  `https://ssh.bitbucket.org/o/n/pull-requests/new?...`, which opens no page. The SSH-only endpoints of
  the hosted forges (`ssh.bitbucket.org`, `altssh.bitbucket.org`, `ssh.github.com`,
  `altssh.gitlab.com`) now map to `bitbucket.org`, `github.com` and `gitlab.com`. Any other host,
  including a self-hosted `ssh.*` one, is used as written.
- **`forge.sh` no longer mistakes the harness's own skills for a project's procedure** (issue #113).
  `find_project_skill` matched any skill whose name contains `pr`, `pull` or `merge`, so
  `self-improvement-workflow` made `probe` report `agent-only mechanism=skill` and made `create` tell
  the agent to follow a procedure that did not exist and not to use a generic command. A project skill
  now matches only when its directory name or `SKILL.md` names the forge, and a skill that resolves
  into the harness bundle is skipped.

### Added

- `tests/forge-host-skill.test.sh` (repo-local; not installed) covers both fixes.

### Upgrade Notes

- Nothing to run. The bundle sync copies `core/scripts/forge.sh`. `core/root-AGENTS.md` is unchanged.
  Upgrade prompt: `changelogs/version-0.4.0-rc.54.md`.
- A project that relied on a skill named only `*pr*`, `*pull*` or `*merge*` to hand off a forge write
  must now name the forge in the skill's directory name or in its `SKILL.md`.

## [0.4.0-rc.53] - 2026-12-05

### Changed

- **`/monorepo-harness-intent-dispatch` lists the consumers of a changed contract before it proposes
  phases** (issue #111). The secondary workspaces no longer come from the intent's wording alone: an
  intent about a backend response, whose Problem is written from a user's point of view, used to be
  split into backend-only phases, and the client phase appeared only after the developer asked. Step 3
  now lists every workspace that consumes what the intent touches (the workspace list,
  `.harness-map.json`, or a grep of the contract's name) and records one decision per consumer: a
  phase, or "no change" with a reason. A consumer with neither is a question for the developer.
- **Open questions that change the number, order or workspace of the phases are asked before any issue
  exists** (step 5), with a recommendation first. They are no longer copied into issue bodies as open
  questions. Questions that leave the tree alone may still stay in a body.
- The change is in `core/skills/intent-workflow/SKILL.md` and the three dispatch entry points. No
  project-specific workspace name is added; the harness stays generic. `core/root-AGENTS.md` is
  unchanged.

### Added

- `tests/dispatch-consumers-parity.test.sh` checks that the skill and the three entry points carry
  the same rules (repo-local, never installed).

### Upgrade Notes

- Nothing to run or merge: the bundle sync and the adapter refresh copy the changed files.
- An intent dispatched before this release keeps the phases it already filed; nothing is re-split.
- Optional follow-ups: see `changelogs/version-0.4.0-rc.53.md`.

## [0.4.0-rc.52] - 2026-11-28

### Changed

- **After `create`, `/monorepo-harness-worktree` shows how to move work into the worktree** (issue
  #99): `/cd <path>` on Claude Code and `codex resume --all -C "<path>"` on Codex keep the
  conversation, `opencode "<path>"` starts a new session, and a new session in the path works on every
  adapter. The developer runs that step; the agent never runs it.
- The harness writes no adapter setting for a worktree. The issue asked for a consent step that adds
  the repository's worktree directory to the adapter's local settings; a move needs no setting, and
  Codex has no project-local, git-ignored settings file.
- The docs and the adapter READMEs no longer suggest giving a session the whole worktree root
  (`--add-dir ~/.harness-worktrees`). To edit from the main checkout, name one worktree.
- `docs/worktrees.md` gives the OpenCode 2 default (external directories are allowed) and the shape
  of its rule.

### Upgrade Notes

- Nothing to run or merge: the adapter refresh copies the three entry points.
- No setting is changed. A wider setting you added by hand stays; remove it yourself if you move
  sessions instead.
- `/cd` needs Claude Code 2.1.246 or later to apply the worktree's configuration at once.
- A moved session runs the branch's agent configuration. Review the branch first, above all when
  `create` says agent files differ.
- A moved session keeps its conversation, and the branch's hooks get the path of its record. After
  `/cd` the Claude Code harness hooks still run the scripts of the checkout the session started in.
- Optional follow-ups, for a wider setting you added by hand: see
  `changelogs/version-0.4.0-rc.52.md`.

## [0.4.0-rc.51] - 2026-11-28

### Fixed

- **A commit in a worktree no longer runs that branch's bundle scripts through the shared pre-commit
  hook** (issue #103). The installer wires `.git/hooks/pre-commit` as a symlink to the main
  checkout's `memory-gate.sh`, but the gate loaded `harness-common.sh`, `task-state.sh` and
  `detect-monorepo-framework.sh` from the checkout being committed. It now follows the link and loads
  them from the bundle it runs from. Task folders, the workspace list and `knowledge/` are still read
  from the checkout being committed.
- In a worktree whose bundle is not tracked, the hook found no helpers. It enforced only the newest
  task folder, even a spec-only one, and skipped `check-kb`. The normal rules now apply there.
- The installer's advice for a project with its own pre-commit hook named the gate by a relative
  path, which runs the committed branch's copy. It now names the main checkout's gate through
  `git rev-parse --git-common-dir`.

### Upgrade Notes

- The symlinked hook takes every helper from the main checkout's bundle. A branch that upgrades the
  bundle has its commits checked by the main checkout's version until the main checkout has the
  upgrade. CI and Stop hooks that call the branch's gate still run the branch's code.
- A worktree without a tracked bundle now gets the full gate at commit time. `check-kb` can block a
  commit that passed before.
- A Claude Code Stop hook whose `CLAUDE_PROJECT_DIR` is another checkout than the current folder now
  takes the helpers from `CLAUDE_PROJECT_DIR` too.
- A copied gate or a hand-written hook line is not rewritten. See
  `changelogs/version-0.4.0-rc.51.md`.

## [0.4.0-rc.50] - 2026-11-28

### Fixed

- **`worktree.sh` answers for the folder it names, not for the caller's `GIT_DIR`** (issue #104).
  git sets `GIT_DIR` for a hook and for a shell alias run in a linked worktree, and it beats
  `git -C <dir>`. With git's repository variables in the environment:
  - `create` recorded the caller's `HEAD` as the start commit, so `prune --yes` could remove a
    worktree that was just made;
  - `remove` and `prune` could miss a bisect or a stopped rebase in the worktree, and `remove` could
    delete an ignored file that the caller's checkout tracks;
  - `list` could call a clean worktree dirty, and the copy step could refuse an ignored file
    (exit 4);
  - with `GIT_INDEX_FILE`, `create` overwrote that index and left the new worktree broken;
  - the project's setup script ran git against the caller's checkout.

  The script now drops these variables once, when it starts. `git -c` and CI settings
  (`GIT_CONFIG_PARAMETERS`, `GIT_CONFIG_COUNT`) stay.

### Upgrade Notes

- The project's `.agents/worktree-setup.sh` no longer gets the caller's git repository variables.
- `worktree.sh` works on the repository of the current folder. A `GIT_DIR` or `git --git-dir` that
  names another repository is now ignored; one reachable only through `GIT_DIR` exits 3. Check a CI
  job, hook or alias that points the script at another repository this way, above all one that runs
  `remove` or `prune --yes`.
- Start commits recorded before this release are not corrected. See
  `changelogs/version-0.4.0-rc.50.md`.

## [0.4.0-rc.49] - 2026-11-28

### Added

- **`worktree.sh create` names the agent files that differ** (issue #102). It compares what is
  committed in the main checkout (in a bare repository, your own checkout) and in the new worktree,
  and lists on stderr the differing bundle files, agent settings, hook configuration, commands,
  skills and instruction files, and any differing name a disk could read as one of them (such as
  `AGENTſ.md`). It does so for a new worktree and on a re-run. stdout and exit codes are unchanged,
  and `create` never refuses because of a difference.
- The three `/monorepo-harness-worktree` entry points show those lines to the developer and ask for a
  review before a session is opened in the worktree.

### Fixed

- **The worktree docs no longer suggest more protection than there is** (issue #102). The
  main-checkout rules choose which project files `worktree.sh` reads, not which copy of the script
  runs: inside a worktree of an unreviewed branch, that branch's scripts, hooks and agent
  configuration run. `docs/worktrees.md` states this in "What an unreviewed branch controls".
- The docs also said a commit in any worktree runs the main checkout's copy of the pre-commit hook.
  The hook starts the main checkout's `memory-gate.sh`, but that script loads its helper scripts from
  the committing checkout's bundle. This release corrects the text, not the behavior (follow-up: #103).

### Upgrade Notes

- No setting or file layout changes. A note on stderr does not mean something is broken, and no note
  does not mean a branch is safe.
- Worktrees made before this release are not rechecked. See `changelogs/version-0.4.0-rc.49.md`.

## [0.4.0-rc.48] - 2026-11-27

### Fixed

- **In a bare repository, a harness worktree no longer supplies the copy list or the setup script**
  (issue #95). A bare repository has no main checkout, so `worktree.sh` read both files from the
  checkout it ran in. Run from a harness worktree on an unreviewed branch, `create --setup` and
  `setup <slug>` ran that branch's `.agents/worktree-setup.sh`, and `create` copied the files its
  `.agents/worktree-copy.txt` listed. From a harness worktree of a bare repository:
  - `create` makes the worktree, copies nothing and says why;
  - `create --setup` exits 1 before anything is created;
  - `setup <slug>` exits 1 and copies and runs nothing.
- The check that recognises a harness worktree compares folders, not path text. A
  `HARNESS_WORKTREE_ROOT` written in another letter case (a case-insensitive disk) no longer switches
  it off, here or for the junk list (issue #93).
- Your own checkout of a bare repository, and every non-bare repository, work as before.

### Upgrade Notes

- Bare repositories only: if you ran `create` or `setup` from inside a harness worktree, run them from
  your own checkout (a worktree you added yourself, outside the harness root). See
  `changelogs/version-0.4.0-rc.48.md`.

## [0.4.0-rc.47] - 2026-11-27

### Fixed

- **A session outside a worktree no longer switches its gates off silently** (issue #91). Both gate
  scripts read only the checkout of the session's working directory, so a main-checkout session that
  edited a worktree (`claude --add-dir ~/.harness-worktrees`) never armed the build and never reported
  the missing memory.
  - `hook-arm-build.sh` arms the plan in the checkout that holds the written file, for checkouts of the
    same repository. A write into a checkout nested inside the session's checkout no longer arms the
    outer checkout's plan.
  - `memory-gate.sh` warns about a build-stage task in another checkout that is missing `3_memory.md` or
    a required `4_verify.md`: on stderr by default, as `systemMessage` in `--json` mode. It never blocks
    for another checkout; the commit gate and a session inside that worktree block as before.
  - New `harness_worktree_roots` in `harness-common.sh`, shared by both.
- The Codex `Stop` hook command now passes a warning-only `systemMessage` through.
- `docs/worktrees.md` has a new "Gates and other checkouts" section, and the `agent-workflow` skill says
  to run the spec, plan and build stages from a session inside the worktree.

### Upgrade Notes

- Codex projects: change one command in `.codex/hooks.json` yourself, or the new warnings stay hidden at
  stop. An update never rewrites that file. See `changelogs/version-0.4.0-rc.47.md`.
- A worktree that already holds an unfinished build-stage task now produces a warning at each stop and
  commit until you finish that task or remove the worktree.

## [0.4.0-rc.46] - 2026-11-27

### Fixed

- **Per-workspace state files no longer block `remove` and `prune`** (issue #90). A worktree had no
  `lessons.md`, `session-log.md` or `todo.md`. A lesson or a session log written there was an ignored
  file outside the junk list, so `prune` kept the worktree and `remove` refused it. The policy now:
  - `lessons.md` is tracked. The installer adds `**/.agents/lessons.md merge=union` to
    `.gitattributes` (new `core/gitattributes-fragment.txt`), so lessons that two branches add merge
    without a conflict.
  - `session-log.md` and `todo.md` are git-ignored per checkout (the installer adds two
    `.gitignore` lines). At their `.agents/` paths they count as junk for `remove` and `prune`; a
    project's own file with the same name, such as `docs/todo.md`, does not.
  - `worktree.sh create` and `setup` copy each workspace's `session-log.md` from the main checkout
    into a worktree that has none, when git ignores it there. Otherwise stderr names the file.
- `worktree.sh create`: a tracked file listed in `.agents/worktree-copy.txt` no longer exits 4 with
  "not ignored in the new worktree". An existing destination is kept, never overwritten.
- `audit-install.sh` warns about a workspace `lessons.md` that a project rule git-ignores. It is a
  warning, not a gap.
- `docs/worktrees.md` has a new "Per-workspace state" section. The junk list says the two files count
  only at their `.agents/` paths.
- Root `AGENTS.md` ("Working state is per-workspace") says which files are tracked and how a worktree
  gets its session log.

### Upgrade Notes

- The next sync adds the `.gitattributes` line and the two `.gitignore` lines. It never removes a
  line. Commit both files, so new worktrees see them.
- A project that ignores `lessons.md` keeps that rule until its owner removes it. See
  `changelogs/version-0.4.0-rc.46.md` for the manual follow-up.

## [0.4.0-rc.45] - 2026-11-27

### Added

- **Root `AGENTS.md` Critical Gotcha 9: worktrees go through the harness script** (issue #89). Only
  `/monorepo-harness-worktree` named `core/scripts/worktree.sh`, so an agent that decided on its own
  that a task needed a checkout ran `git worktree add` inside the repository or in a temp directory,
  where `prune` cannot reach it. The new rule applies only when a task needs its own checkout: the
  agent runs `worktree.sh create <slug>` (slug: the tracker key, else the task slug) and never
  `git worktree add`, an agent tool's own worktree option, or a path inside the repository or a temp
  directory. Like the entry point, it passes `--setup` (or runs `setup <slug>`) only when the
  developer asks for it, because that runs the project's setup script (review round 1). A
  developer's explicit request for a tool or path is their call. The `agent-workflow` skill carries
  the same rule as one Edge-cases bullet, which names the gotcha by its title: the `AGENTS.md` merge
  can number it differently in a project with its own gotchas. The entry points are unchanged.
- **`docs/worktrees.md` "Adopting a worktree made elsewhere"**: move an `external` worktree under the
  root yourself (`mkdir -p` the parent of `worktree.sh path <slug>`, `git worktree move`, then
  `setup <slug>`), with the cases git refuses (a locked worktree, submodules, another disk) and the
  fallback. Each step was run in a scratch repository first. The harness itself still never moves
  an external worktree.

### Changed

- **`/monorepo-harness-worktree prune` keeps a present worktree with no create record.** A worktree
  adopted with `git worktree move` has no `branch.<b>.harnessStart`, so `prune` listed a fresh one
  while a `create`-made worktree in the same state was kept ("may still be in use"). Now a worktree
  on a branch with no `harnessStart`, or a detached one, is kept with `kept <slug>: no create record
  (adopted, made by hand, or not on the branch create made), so it may still be in use
  ('worktree.sh remove <slug>' removes it)`.
  A detached harness worktree that `prune` used to remove is now kept too. A missing worktree is
  still pruned, and `remove <slug>` still removes either kind after its checks.
- `docs/worktrees.md` no longer says the installer makes no `AGENTS.md` change; its `prune` row and
  "Removal safety" name the new rule. `create`'s warning when it cannot record `harnessStart` now
  says `prune` keeps the worktree until you remove it.

### Upgrade Notes

- **`core/root-AGENTS.md` changed** (Critical Gotcha 9). The update's `AGENTS.md` merge step offers
  the new gotcha with your approval. Nothing to run; a project whose agents never need a worktree
  sees only the new text. See `changelogs/version-0.4.0-rc.45.md` for one optional follow-up: adopt
  the worktrees agents already made inside the repository or in a temp directory.

## [0.4.0-rc.44] - 2026-11-27

### Fixed

- **`/monorepo-harness-worktree remove` and `prune` read `.agents/worktree-junk.txt` from the main
  checkout** (issue #93). They used to read it from the checkout the script ran in. Run from a
  worktree on a branch nobody reviewed, that branch could add `.env` to its own list. `remove` then
  deleted an edited `.env` in another worktree without `--force`, and `prune --yes` removed such
  worktrees. The junk list now follows the copy list and the setup script (issue #88): the main
  checkout's copy is the only one read. When the current checkout's own copy differs, stderr says
  the main checkout's list is used. A bare repository has no main checkout, so the checkout you run
  the script in stands in, except a harness worktree: run from one, only the default list applies,
  and stderr says so (review round 1).
- `docs/worktrees.md` "Junk list" and the note in "After `create`" now say where the list is read
  from.

### Upgrade Notes

- Nothing to run. A normal sync re-copies `core/scripts/worktree.sh` and `docs/worktrees.md`. See
  `changelogs/version-0.4.0-rc.44.md` for one optional check: entries that exist only in a
  worktree's own list no longer count, so make sure the main checkout's list has them.

## [0.4.0-rc.43] - 2026-11-27

### Added

- **`/monorepo-harness-worktree`: a project-owned setup step after `create`** (issue #88). Git checks
  out tracked files only, so every new worktree started without `.env` and `node_modules`. Two
  optional files that belong to the project fill the gap. The harness reads them and never writes
  them, and both are read from the **main checkout**, whatever branch the new worktree is on:
  - `.agents/worktree-copy.txt` lists files to copy from the main checkout into the new worktree (one
    repo-relative path or shell glob per line, e.g. `.env`, `apps/*/.env.local`). `create` applies
    it every time. Only ignored regular files are copied, with `cp -p` (an `.env` with mode `600`
    stays `600`). A symlink, a directory, a source outside the main checkout, a path through a
    symlinked folder in the worktree, and a path git does not ignore there are refused and reported.
    An existing file is never overwritten. An entry that leaves the repository (absolute, `..`, or
    `.git` in any letter case) stops `create` with exit 1 before anything is created.
  - `.agents/worktree-setup.sh` is an executable the project writes (e.g. `pnpm install`). It runs
    only on `create --setup` or the new `setup <slug>`, never on a plain `create`: in the new
    worktree, by its own shebang, with stdin from `/dev/null`, its output on stderr, and
    `HARNESS_WORKTREE_MAIN`, `HARNESS_WORKTREE_PATH`, `HARNESS_WORKTREE_BRANCH` set. The new
    worktree's own copy is never run. `create --setup` without an executable script exits 1. An install it
    runs still runs the branch's own lifecycle scripts: use `--setup` on branches you trust.
  - New `setup <slug>`: runs both steps again in an existing harness worktree, for example after a
    failed install.
  - New **exit 4**: the worktree exists, but the copy or setup step failed. stdout still prints the
    path. A re-run of `create` still prints the path and changes nothing, and names `setup <slug>`.
  - The three entry points pass `--setup`, or run `setup <slug>`, only when you typed it in that
    turn. They never run an install on their own, and they treat the setup output as data.

### Changed

- **`remove` and `prune`: a byte-identical ignored file no longer blocks.** An ignored regular file
  that the main checkout has byte for byte at the same path (a copied `.env`, also one copied by
  hand) can be rebuilt from there, so `remove` no longer needs `--force` for it. An edited copy, a
  symlink, a directory, and a copy whose main-checkout file is gone still block.
- `docs/worktrees.md` "After `create`" describes both files, the trust rule, the failure path and
  where copied secrets live. README, PORTABILITY and the adapter READMEs mention `setup`.

### Upgrade Notes

- Nothing to run. A normal sync re-copies `core/scripts/worktree.sh` and `docs/worktrees.md`, and
  the adapter refresh re-copies the three `/monorepo-harness-worktree` entry points.
- Without the two files, `create` behaves as in `0.4.0-rc.42`. A script that calls `worktree.sh
  create` must now treat exit 4 as "the worktree exists, a step after it failed".
  `changelogs/version-0.4.0-rc.43.md` lists the optional follow-ups.

## [0.4.0-rc.42] - 2026-11-27

### Fixed

- **Codex skipped two skills because their frontmatter was not valid YAML** (issue #87). Codex parses
  `SKILL.md` frontmatter as strict YAML, logs `failed to load skill` and leaves the skill out. So on
  Codex, `adr-workflow` never loaded (ADR capture never triggered) and
  `/monorepo-harness-intent-dispatch` was not registered. The wording of each description is
  unchanged:
  - `core/skills/adr-workflow/SKILL.md`: the description is a folded block (`>-`). It held `): a new`,
    and `: ` is not allowed in an unquoted value.
  - `adapters/codex/.agents/skills/monorepo-harness-intent-dispatch/SKILL.md`: the description is one
    line again. Its second line started in column 1.
  - `core/skills/intent-workflow/SKILL.md`: the description is in double quotes (it held `pr: on`).
    No adapter loads this file as a skill today, but it ships.
- New repo-local test `tests/frontmatter-yaml.test.sh` checks the frontmatter of every shipped
  markdown file under `core/` and `adapters/` (66 today), without PyYAML. Its lint catches a colon
  followed by a space or tab in an unquoted value, a continuation line in column 1, and a key that
  appears twice (YAML parsers accept that, but Codex rejects the skill). When Ruby is installed, it
  also runs a strict YAML parse and a duplicate-key check of each file. It replaces the narrower
  check in `tests/worktree-parity.test.sh`.

### Upgrade Notes

- Nothing to run. A normal sync re-copies `adr-workflow` and `intent-workflow`, and the codex adapter
  refresh re-copies the dispatch skill.
- Codex: start a new session after the update, so it loads the fixed skills.
  `changelogs/version-0.4.0-rc.42.md` lists this and an optional check of your own skills.

## [0.4.0-rc.41] - 2026-11-26

### Added

- **`/monorepo-harness-worktree`: one worktree root for every adapter** (issue #85). Claude Code,
  OpenCode and Codex put the worktrees the harness creates in one place outside the repository:
  `~/.harness-worktrees/<repo-id>/<slug>`. `<repo-id>` is `<name>-<hash8>` of the shared git
  directory, so every worktree of a repo gets the same id and two clones with the same name never
  collide.
  - `create <slug> [--base <ref>] [--branch <name>]`: a new branch from the default branch (or
    `--base`) with no upstream, or an existing branch. A re-run prints the existing path and changes
    nothing; a branch checked out in the main checkout or another tool's worktree exits 1. A branch
    that several remotes have needs `checkout.defaultRemote`, as in git.
  - `list [--all]`: kind, slug, branch, state (`clean`/`dirty`/`missing`), merged, last commit,
    path. `--all` adds the worktrees an agent tool made itself (`external`); the harness never
    touches those.
  - `remove <slug> [--delete-branch] [--force]`: refuses uncommitted work, ignored files outside the
    junk list (an `.env`) and unmerged commits unless you pass `--force`. It never removes a locked
    worktree, one outside the root, or the one you are in, and stops on a rebase, merge or bisect in
    progress. `--delete-branch` deletes only a merged branch (merge commit, rebase-merge or
    one-commit squash), and never the default branch.
  - `prune [--yes]`: a dry run until `--yes`. It removes the clean and merged, and the missing,
    harness worktrees one path at a time, and never deletes a branch. A worktree with no commit since
    `create` is kept, since another session may still be using it.
  - `path <slug>`: prints the path and writes nothing.
- `core/scripts/worktree.sh` does all of it; the three entry points only call it.
  `docs/worktrees.md` covers the layout, the safety rules, what to do after `create` (ignored files
  such as `node_modules` and `.env` are not copied, so run the project's install there) and
  per-adapter notes.
- `HARNESS_WORKTREE_ROOT` moves the root for CI and containers where `$HOME` does not work. It must be
  an absolute path outside the repository.
- `.agents/worktree-junk.txt` (optional, project-owned) adds names to the list of ignored files
  `remove` may delete. An entry matches the ignored file or folder's own name, never a folder above
  it, so an ignored key inside a tracked `build/` folder still stops `remove`.

### Upgrade Notes

- Nothing to do. The command arrives with the adapter refresh, and nothing changes until you run
  it: no `.gitignore`, settings or `AGENTS.md` change.
- To edit a worktree from a session in the main checkout, Claude Code and Codex need the root as an
  extra directory (`--add-dir ~/.harness-worktrees`). A new session started in the worktree needs no
  setup. See `docs/worktrees.md`; `changelogs/version-0.4.0-rc.41.md` lists these optional
  follow-ups.

## [0.4.0-rc.40] - 2026-11-24

### Added

- **`.agents/workspaces.txt`: declare your workspaces, in any language and layout** (issue #83). One
  repo-relative path or glob per line (`crates/*`, `services/*`, `billing`, `.` for a single-package
  repo). When the file has at least one usable line it replaces detection. It is project-owned and
  optional; the harness never writes it.
- `detect-monorepo-framework.sh --workspace-dirs`: prints the existing workspace directories. All
  harness scripts now use it. `--workspaces` (parent directories) stays for outside callers.
- A warning when no workspace is found: in scaffold, in the installer's `Needs you:` list, and in
  `audit-install.sh` (`warnings` in `--json`). It does not change the audit exit code.

### Changed

- **The memory-gate finds a task wherever it lives.** Besides the workspaces and the repo root it reads
  every task dir git can see, also when `.agents/` is git-ignored. Skipped: the bundle, nested repos,
  git-ignored parent directories, and paths under `node_modules`, `vendor`, `fixtures`,
  `__fixtures__`, `testdata`, `test-fixtures` (unless that directory is a workspace).
- `hook-arm-build.sh` finds the plan by walking up from the written file. It no longer needs detection.
- `kb-ingest.sh` names the module page after the workspace directory in layouts other than
  `apps|packages|libs`. Before, all of them went into `modules/project.md`.
- `core/root-AGENTS.md`: says that `.agents/workspaces.txt` defines the workspaces, and that the repo
  root holds working state only when the file lists `.`.
- README and INSTALL no longer require a JS/TS monorepo. Auto-detection is still JS/TS-only.

### Fixed

- Outside `apps/`, `packages/` and `libs/` the memory-gate found no task and passed silently.
- Turborepo: the workspace list in `pnpm-workspace.yaml` (or `package.json`) is read. Before,
  `apps/*` and `packages/*` were assumed.
- `pnpm-workspace.yaml` is read without PyYAML, and `!` exclusions are respected. Without PyYAML the
  list was ignored without a message.
- `package.json` `{"workspaces": {"packages": []}}` is read.
- An exact workspace path (`tools/cli`) no longer makes its sibling directories workspaces, and a `.`
  entry no longer makes every top-level directory one.
- A workspace entry that leaves the repo (`../x`, an absolute path, a symlink to somewhere else) or points
  into `.git` is skipped with a warning. Before, scaffolding could write `.agents/` files outside the repo.
- `audit-install.sh --json` stays valid when a path contains a control character.
- The symlinked pre-commit hook could not find `harness-common.sh`, so it ran without the shared task
  order. It now loads the library from the installed bundle.
- A repo path with `[` or other glob characters no longer hides tasks from the gate and the hook.

### Upgrade Notes

- **Needs attention: the memory-gate can block on old tasks it could not see before.** A task with
  `build_started` and no `3_memory.md` (or no required `4_verify.md`) now blocks in any folder.
  `changelogs/version-0.4.0-rc.40.md` says how to clear it.
- Not a JS/TS repo, or workspaces outside the detected folders: create `.agents/workspaces.txt`, then
  run `core/scripts/scaffold-workspace-agents.sh`.
- `core/root-AGENTS.md` changed. The update's `AGENTS.md` merge step offers it.

## [0.4.0-rc.39] - 2026-11-23

### Added

- **"What's new" summary at the end of `/monorepo-harness-update`** (issue #81). After a successful
  upgrade, the last block of output is a short, plain-language summary of every version in
  `installed < X ≤ latest`:
  - One block per version, oldest first, with 1–3 bullets on what the developer can now do or what
    works differently.
  - A renamed or removed command, a new blocking check, or a hand-applied config change starts
    with `Needs attention:`.
  - It is written from the new release's `CHANGELOG.md`, so a release with no changelog prompt is
    still covered. A release tag with no `CHANGELOG.md` section gets one "no entry" line.
  - No summary when the harness is current, upstream is unreachable, the upgrade is declined or it
    fails. A declined `AGENTS.md` merge still shows it.
  The workflow is in `core/skills/harness-update/SKILL.md` (step 3 collects, step 4 drafts, new
  step 12 prints). `core/prompts/harness-update.md` now allows the closing summary.
- **`harness-update.sh changelog-range <from> <to> <changelog.md>`**: a read-only subcommand that
  prints the `CHANGELOG.md` section of every version in `from < V ≤ to`, oldest first, by SemVer
  precedence. It merges in upstream release tags and marks a tag with no section. It fails open:
  exit 0 when upstream or the changelog cannot be read, exit 2 only on bad arguments.

### Fixed

- `harness-update.sh` with no or an unknown subcommand now prints its whole usage list, not only
  the first line.

### Upgrade Notes

- Nothing to run. A normal sync installs the new skill, prompt and script.
- The summary first appears on your **next** upgrade. The upgrade to `0.4.0-rc.39` still runs the
  skill you have installed now, which has no step 12. `changelogs/version-0.4.0-rc.39.md` describes
  the summary and lists this as a follow-up, with a link to `CHANGELOG.md` for this one upgrade.

## [0.4.0-rc.38] - 2026-11-22

### Added

- **`/monorepo-harness-review --auto-fix`** (issue #77): an opt-in, bounded review-fix loop. It
  reviews, fixes the Important findings, verifies each fix, commits locally, and reviews again. Rules:
  - It refuses to start on a dirty working tree.
  - It stops after `--max-rounds <n>` fix rounds (1–5, default 2).
  - It reproduces every finding before fixing it. An unreproducible finding is reported as
    **disputed** and is not fixed.
  - It stops and asks on a scope change, a new non-test file, 2 failed fix attempts, or evidence
    that conflicts with the reproduction.
  - Nits stay report-only unless `--fix-nits` is passed, and a nit that contradicts a spec scope
    decision is never fixed.
  - The security pass runs only on the closing pass, or when a round touched security-sensitive
    paths.
  - `3_memory.md` / `4_verify.md` are written once, at the end, and only for a matching task.
  - It never pushes, comments on a PR, merges or approves.
  Without `--auto-fix` the command is report-only, as before. The loop is described once in
  `core/skills/pr-review/SKILL.md`; the three review entry points carry the same text, and the
  claude-code `argument-hint` is `[diff-range] [--auto-fix] [--fix-nits] [--max-rounds <n>]`. The
  `/monorepo-harness-build` "After the build" question also offers the loop.
- **`core/scripts/review-fix-loop.sh`**: the loop's deterministic checks — `preflight` (clean tree,
  round limit), `check-fix` (new non-test file) and `security-due` (security-sensitive paths changed).
  Listed in `core/install-manifest.txt`.

### Upgrade Notes

- Nothing to run. A normal sync installs `core/scripts/review-fix-loop.sh` and updates the three
  `/monorepo-harness-review` entry points. `changelogs/version-0.4.0-rc.38.md` describes the flag and
  lists one optional follow-up.

## [0.4.0-rc.37] - 2026-11-22

### Added

- **`/monorepo-harness-plan <spec.md> --no-plan-mode`** (issue #76): an opt-out flag that skips the
  "Enable plan mode?" question and never enters plan mode. It is accepted in any position after the
  command name. Already in plan mode, the flag is a no-op (one short note, then continue). Without
  the flag nothing changes. `check-spec`, the knowledge-base query and the stop after `2_plan.md`
  are unchanged — the flag never skips plan approval. Same text in all three adapters and in
  `agent-workflow` Phase 2; the claude-code `argument-hint` is now `<1_spec.md> [--no-plan-mode]`.

### Upgrade Notes

- Nothing to run. A normal sync updates the three `/monorepo-harness-plan` entry points.
  `changelogs/version-0.4.0-rc.37.md` describes the flag and lists one optional follow-up.

## [0.4.0-rc.36] - 2026-11-22

### Fixed

- **`kb-ingest.sh` writes clean `knowledge/index.md` catalog rows** (issue #75):
  - A section's `| Page | Overview |` header pair is written only when the section has no table yet.
    A new row goes after the section's last table row; it no longer adds a header pair per row.
  - A Decision records row's overview is the ADR's title (the first `# ` line after the frontmatter),
    not its first line (`---`). A `|` in the title is escaped.
  - The duplicate check matches the row's link target (for example `(decision-records/0001-x.md)`)
    within its section, not the whole row text. A re-run leaves a row whose overview you edited alone.
- **`task-state.sh check-kb` lints the catalog**: a second table header in one `### ` section, or two
  rows linking the same page in one section, is reported and fails the check.
- Repo-local test: `tests/kb-ingest-catalog.test.sh` (new).

### Upgrade Notes

- Nothing to run. An `index.md` that earlier versions already damaged now fails `check-kb`; see
  `changelogs/version-0.4.0-rc.36.md` for the cleanup.

## [0.4.0-rc.35] - 2026-11-09

### Changed

- **`/monorepo-harness-agents-init` is now `/monorepo-harness-init`** (issue #73), on claude-code,
  opencode and codex (bodies still byte-identical; the codex skill's `name:` changed too). Its
  description now says it builds a workspace's `AGENTS.md` tree, not the harness install. No alias: the
  old name is gone. The shared skill stays at `core/skills/agents-init/SKILL.md`.
- The `agents-tree.sh lint` message, the `scaffold-workspace-agents.sh` `next:` hint, `INSTALL.md`,
  `README.md`, `PORTABILITY.md` and each adapter's `INSTALL.md` and `README.md` use the new name.

### Added

- **`retire` adapter-manifest verb**: `retire <path> <sha256> [<sha256> ...]`. `install-adapter.sh`
  (install and `--refresh`) moves the file to `.agents/.harness-trash/` when its sha256 matches a listed
  shipped version, removes the directory it leaves empty, and leaves an edited file in place with a
  `Needs you:` line. `audit-install.sh` reports a retired file that is still present as a gap. Each
  adapter manifest retires its rc.34 entry point. `harness-common.sh` gains `harness_sha256`.
- Docs: root `AGENTS.md` gotcha 7, `adapters/AGENTS.md`, `PORTABILITY.md`, `changelogs/README.md` and
  the `harness-update` skill (step 7.5) describe the verb.
- Repo-local tests: `tests/retire-row.test.sh` (new); `tests/agents-init-parity.test.sh` and
  `tests/argument-hint.test.sh` use the new name and check the `retire` rows.

### Upgrade Notes

- Nothing to run. Step 7.5 of `/monorepo-harness-update` installs `/monorepo-harness-init` and moves an
  unedited `/monorepo-harness-agents-init` file to the harness trash. If you edited the old file, it
  stays and the update lists it under `Needs you:`: copy what you need, then delete it.
- `changelogs/version-0.4.0-rc.34.md` still names the old command; use `/monorepo-harness-init` instead.
- No change to `core/root-AGENTS.md`.

## [0.4.0-rc.34] - 2026-11-09

### Added

- **`/monorepo-harness-agents-init <workspace> [--audit]`** (issue #71): builds the nested `AGENTS.md` tree
  for one workspace. The agent surveys the repo's instruction files, ranks candidate directories, shows a
  directory map and writes nothing until the developer says yes. It then writes a short workspace-root
  `AGENTS.md` (scope, commands, gotchas, routing table) and nested files near the code, adds the
  `CLAUDE.md`/`GEMINI.md` symlinks, and lints the result. `--audit` reports drift and writes nothing. The
  approved map is the plan: a run creates no task directory. Plain nested `CLAUDE.md` files are reported
  as drift, never moved.
- `core/scripts/agents-tree.sh`: `survey` (path, lines, headings, symlink state, drift), `candidates`
  (source files, index file, tests, importers, name hint), `link` (creates missing symlinks, never
  replaces a plain file), `lint` (80 / 150 line budgets, symlinks, broken path references, nested files
  missing from the parent's routing table, blocks copied from the root `AGENTS.md` or `.agents/rules/*.md`).
- `core/skills/agents-init/SKILL.md`, and the command on claude-code, opencode and codex (bodies kept
  byte-identical).

### Changed

- `core/scripts/scaffold-workspace-agents.sh` ends with a one-line `next:` hint naming the workspaces
  that have no `AGENTS.md` of their own.
- `INSTALL.md`, `README.md`, `PORTABILITY.md` and each adapter's `INSTALL.md` and `README.md` list the
  command.
- Repo-local tests: `tests/agents-tree.test.sh`, `tests/agents-init-parity.test.sh` (new), and
  `tests/argument-hint.test.sh` (new hint).

### Upgrade Notes

- Nothing to run. `/monorepo-harness-update` ships the new script, skill and command through their new
  manifest rows. `changelogs/version-0.4.0-rc.34.md` lists optional follow-ups only: a read-only
  `agents-tree.sh survey` to see existing drift, and the first `/monorepo-harness-agents-init` run.
- No change to `core/root-AGENTS.md`.

## [0.4.0-rc.33] - 2026-10-31

### Changed

- **`/monorepo-harness-spec` takes a phase number**: the second argument is now
  `[<phase-number> | <task-issue-url>]`. A number is the 1-based position of a phase in the `Phases:` list of
  the intent's newest `## Dispatch` block; the command reads that phase's issue with
  `tracker-issue.sh --show` and writes one spec for it. A number is only meaningful inside one intent, so an
  intent is required: the path given, else the single approved intent with a `## Dispatch` block (none or
  several: it asks, never guesses). A number outside the list writes nothing and reports
  `Phase N not found`. A phase recorded as `no issue yet (<reason>)` has no issue to read, so the command asks
  what the spec covers instead of failing, which the issue-URL form could not do. The several-tasks question
  now shows each phase's number so it can be answered with one. The task-issue-URL form is unchanged.
- Updated in the three spec bodies (claude-code, opencode, codex, kept byte-identical), the claude-code
  `argument-hint`, and `core/skills/agent-workflow/SKILL.md` (stage table and Phase 1 check 3).
- Repo-local tests: `tests/argument-hint.test.sh` covers the new hint and phase-number text.

### Upgrade Notes

- Nothing to run. `/monorepo-harness-update` syncs the changed command/skill files; no manifest row was
  added and no `changelogs/version-0.4.0-rc.33.md` is needed.
- Existing intents need no edit: the number is the position in the `Phases:` list, so `## Dispatch` blocks
  keep their format.
- No change to `core/root-AGENTS.md`.

## [0.4.0-rc.32] - 2026-10-30

### Added

- **`kb-index.sh add <path>...` (issue #63)**: upserts single `knowledge/` pages into the SQLite FTS5 index in
  one transaction. For each page the old `docs` row, its `docs_fts` entry (FTS5 `'delete'` command with the old
  values) and its `links` rows are replaced, so repeating an add duplicates nothing. Paths may be absolute,
  cwd-relative or `knowledge/`-relative. No index yet is a quiet no-op (the first `query` builds it); no
  `sqlite3`/FTS5 exits 1 with the usual single warning. If any page other than the ones given changed since the
  index was written, `add` rebuilds in full instead, so a bumped database mtime can never hide an unindexed page
  from `query`. Rows come from the same `page_sql` function `rebuild` uses, so an index grown page by page equals
  a full rebuild.
- Repo-local tests: `tests/kb-ingest-index.test.sh`; `tests/kb-index.test.sh` gains an `add` section.

### Changed

- **`kb-ingest.sh`** now upserts every page it writes or leaves in place (module, sources, verified-facts, ADR
  copies, `log.md`, `index.md`) with `kb-index.sh add`, so a task's pages are queryable the moment ingest ends,
  with no full rebuild. The step is best-effort: a missing `sqlite3`/FTS5 or a failed add is reported and never
  fails the ingest: it says so when there is no index yet, and prints the reason when an add fails for any
  cause other than a missing `sqlite3`/FTS5. `--dry-run` names the pages it would index and writes nothing.
- `core/knowledge-template/schema.md` (index-layer rules: ingest used to be documented as never touching the
  index) and `core/skills/knowledge-base/SKILL.md` (query step 1).

### Fixed

- **`kb-index.sh` relative links**: `norm_path` dropped the last segment of a path whose text had no trailing
  newline, so `[x](../concepts/foo.md)` was stored as an edge to `concepts` and `links --missing` / `--orphans`
  misjudged such pages. It now resolves to `concepts/foo`. Found while testing `add`, whose path handling
  uses the same function; run `kb-index.sh rebuild` once to refresh edges already stored.

### Upgrade Notes

- Nothing to run. `/monorepo-harness-update` syncs the changed scripts and skill; no manifest row was added.
  An existing `knowledge/.index.sqlite` stays valid and is updated in place by the next ingest.
  `changelogs/version-0.4.0-rc.32.md` lists one optional follow-up: `knowledge/schema.md` in a consumer
  project is seeded once and not overwritten, so its index-layer bullet still says ingest never touches the
  index. Nothing depends on that sentence.
- No change to `core/root-AGENTS.md`.

## [0.4.0-rc.31] - 2026-10-30

### Added

- **`/monorepo-harness-intent --pr [--draft]` (issue #60)**: capture can now carry an intent through to an
  open pull request. The flag is the author's consent to branch, commit, push and open the PR: the harness
  creates `intent/<slug>` from the default branch, commits only the intent file, pushes with
  `git push -u`, opens the PR on the project's forge, then records `pr: <url>` in a second commit
  (`chore(intent): record PR link`) so `--approve` / `--reject` / dispatch find it without asking. The
  workspace question is still asked. It is never a review decision: it writes no `status:` or `## Review`,
  and never approves or merges. Guards: an existing `intent/<slug>` stops the run, only the intent file is
  staged, a failed push opens no PR, and a failed `pr:` commit still reports the PR url. A capture session
  with several intents opens one PR per intent.
- **`forge.sh create`**: opens the pull request. Same mechanism ladder as `approve` / `merge`: `gh` / `glab`
  / `tea`, then REST with the project's existing token variable, then a handoff for MCP and project-skill
  forges (it prints the whole request and exits 3), then paste-ready steps. Dry-run unless `--yes`;
  `--explain` prints the plan. An open PR for the head branch is reported, not duplicated, and a create is
  confirmed by the url the forge returns (a response with no url exits 1). `--draft` works on GitHub,
  GitLab and Gitea; Bitbucket has no draft state and exits 3. It never pushes, approves, merges or
  assigns reviewers.
- **`forge.sh default-branch`**: prints the branch a PR targets (`origin/HEAD`, then `main`, then `master`), so
  the capture flow and `create` use the same base.
- Repo-local tests: `tests/forge-create.test.sh` and `tests/intent-pr-parity.test.sh`;
  `tests/argument-hint.test.sh` follows the new hint.

### Changed

- `core/skills/intent-workflow/SKILL.md` (Capture steps 3-4, new "With `--pr`" section, edge cases),
  the three `monorepo-harness-intent` adapter entry points, `core/governance/intents/AGENTS.md`, `README.md`,
  `INSTALL.md`, `PORTABILITY.md` and `docs/intents.md`.

### Upgrade Notes

- Nothing to run. `/monorepo-harness-update` syncs the changed files; no manifest row was added.
  `changelogs/version-0.4.0-rc.31.md` lists one follow-up: re-apply local edits to the intent command copy.
- No change to `core/root-AGENTS.md`.
- Reviewers from the team registry (#55) are not added to the PR; the forge's default reviewers apply.

## [0.4.0-rc.30] - 2026-10-30

### Fixed

- **Codex adapter shipped a manifest row without its file (issue #66)**: `v0.4.0-rc.29` listed
  `.agents/skills/monorepo-harness-team/SKILL.md` in `adapters/codex/manifest.txt`, but the file was never
  committed: the bare `.agents/` rule in `.gitignore` also matched `adapters/codex/.agents/`. So
  `install-adapter.sh codex --refresh` failed and `/monorepo-harness-update` stopped at step 7.5 for every
  project with the Codex adapter. The skill is now tracked and `.gitignore` has an exception for adapter
  payloads (`!/adapters/*/.agents/`).
- `tests/manifest-sources-tracked.test.sh` (new, repo-local) fails when a manifest row's source is not
  tracked by git or when anything under `adapters/` or `core/` is ignored; the team parity test now checks
  git tracking instead of the working tree.

### Upgrade Notes

- **Codex projects on `0.4.0-rc.29`**: update to this release. Nothing else to run; step 7.5 of the update
  flow (`install-adapter.sh codex --refresh`) now installs `/monorepo-harness-team`. The `v0.4.0-rc.29` tag
  is not moved.
- No change to `core/root-AGENTS.md`. Claude Code and opencode adapters are unaffected.

## [0.4.0-rc.29] - 2026-10-30

### Added

- **Team registry (issue #55)**: `<repo-root>/.agents/team.yml` is one consumer-owned source for people,
  roles, platform IDs and workspace → assignee routing. The harness owns the format and the tools; the
  project owns the data, and the installer never creates the file (it holds personal data).
  - `core/scripts/team.sh` (read-only): `whoami`, `get`, `find --role`, `resolve <platform|key|name> <id>`
    (`match` is an alias), `assignee <workspace>`, `lint`, `refs <key>`. Workspace keys are paths from the
    repo root; a lookup matches the exact path first, then the longest glob (`*` = one segment, `**` = any
    depth). Exit 4 = no registry (carry on as before), 5 = unreadable registry, 3 = not found (ask, never guess).
  - `core/scripts/team-infer.sh` (read-only draft for `init`): workspaces, commit authors in a window
    (default 6 months; bots, stale people and one-email-two-names flagged) and `CODEOWNERS` seeds.
    Inference is only ever a suggestion.
  - `/monorepo-harness-team [init|add|remove <key>|lint|migrate]` in every adapter (Claude Code, opencode,
    Codex). Detect, show, ask, then write — nothing is written without an explicit yes in the current turn;
    `remove` lists forward-looking files that still name the person and never edits intents, task artifacts,
    fixtures or history; an existing `team.yml` in another shape is never overwritten (`team.yml.proposed`).
  - Integration points (all optional; no registry = today's behavior, with a one-line hint): intent
    `author:` and `Reviewer:` are filled with the registry **name**; Dispatch reports self-approval when the
    approver and the author resolve to the same key; Dispatch proposes assignees per phase workspace (one key:
    propose, several: the developer picks, `ask`: the developer answers) and passes the chosen person's ID to
    the new `tracker-issue.sh --assignee`. An assignee the tracker refuses never costs the issue: it is filed
    unassigned with a note. `/monorepo-self-improve` flags hardcoded names and IDs in project-owned files.
- **`core/root-AGENTS.md`** gains rule 8 (skills and commands never hardcode people or IDs; forward-only
  departure procedure) and a Reference Map row.
- **Files** — `core/scripts/{team.sh,team-infer.sh,tracker-issue.sh}`, `core/team/{AGENTS.md,team.example.yml}`,
  `core/skills/{team-registry,intent-workflow,self-improvement-workflow}/SKILL.md`,
  `core/governance/intents/AGENTS.md`, `core/root-AGENTS.md`, `adapters/{claude-code,opencode,codex}/` command
  entry points and manifests, `README.md`, `INSTALL.md`, `PORTABILITY.md`, `tests/team*.test.sh`.

### Changed

- `team.sh` (shipped unreleased in the previous merge) is rewritten to match the issue: `resolve`, full
  `lint` (unknown or contact assignees, duplicate IDs, unmatched workspace warnings), segment-aware globs,
  exit 5 for a registry it cannot read, and no gawk-only awk. After review: the most specific glob wins
  (not the longest string), registry keys are normalized like lookups, quoted names keep their escapes
  (and `--json` escapes them), unknown top-level keys are ignored with a lint warning, and `team-infer.sh`
  reads CODEOWNERS in GitHub's order (`.github/` first, last matching line wins). Also: `lint` no longer
  warns falsely for repo paths with regex characters or a `*` workspace glob and skips build-output dirs,
  IDs are case-folded only for git/github/gitlab/bitbucket (Jira and chat IDs are exact), `refs` sets no
  shell trap, and `tracker-issue.sh` retries unassigned only on gh's real assignee-refusal wording.
- `tests/argument-hint.test.sh` classifies `monorepo-harness-security-review` (it was failing on `main`).

### Upgrade Notes

- **Version note:** the `v0.4.0-rc.28` tag sits on the earlier read-only registry core (#62) and has no
  changelog entry; everything above ships in `0.4.0-rc.29`.
- **Nothing to run.** New files ship through the bundle and adapter manifests: run
  `core/scripts/install-harness.sh --sync-only` and `core/scripts/install-adapter.sh <agent> --refresh`.
- `core/root-AGENTS.md` changed (new rule 8): the update flow's consent-gated `AGENTS.md` merge offers it.
- To use the registry, run `/monorepo-harness-team`. Existing intents are not rewritten; a project that
  already has a `team.yml` in another shape is offered a migration, never overwritten.

## [0.4.0-rc.27] - 2026-10-26

### Added

- **Security review at end of build (issue #53)**: added a dedicated `security-review` skill under `core/skills/security-review/` for deeper security audits (authn/authz, injection, secrets, unsafe deserialization, webhooks/dependencies, OWASP Top 10-class issues) using task artifacts and diff scope. Added `monorepo-harness-security-review` command in every adapter that has `monorepo-harness-review` (Claude Code, Codex, OpenCode). Wired into the build closing stage: `build-review-tier.sh` behavior unchanged; for `simple` builds both reviews are mentioned as optional, for `comprehensive` builds the developer is asked and offered both `/monorepo-harness-review` (`pr-review`) and `/monorepo-harness-security-review` (`security-review`) to run inline if desired. The security review is report-only with the same advisory contract as `pr-review`. Added pointer from `pr-review` to `security-review`. New files added to adapter manifests.

### Upgrade Notes

- **Instruction/script-only release; nothing to run.** Changed skill, adapter commands and stubs ship via manifests/bundle; run `core/scripts/install-harness.sh --sync-only` and `core/scripts/install-adapter.sh <agent> --refresh` as usual.

## [0.4.0-rc.26] - 2026-10-24

### Added

- **Intent approve from a PR link (issue #51)**: `/monorepo-harness-intent --approve <PR-url>...`
  records `status: approved` plus a `## Review` section on the PR's own branch, commits and pushes
  it, submits a real approving review through `core/scripts/forge.sh approve` (cli/rest; MCP/skill
  forges hand off at exit 3, idempotent, dry-run by default, confirmed by re-reading, never
  merges), then asks a separate merge question and runs
  `task-state.sh merge-intent-pr <intent.md> --pr <ref> --yes`. The merge gate is **unchanged** —
  the intent file's `status: approved` never substitutes for a PR approval; a review must exist for
  the merge to pass. Guards mirror `--reject` (one `## Review` ever, already approved is a no-op,
  rejected/refused, already merged skipped), mixed flags refused, partial batches continue, and
  the command stops to hand off to `/monorepo-harness-intent-dispatch` (no inline dispatch).
- **Files** — `core/scripts/forge.sh` (`approve`), `core/skills/intent-workflow/SKILL.md` ("Workflow — Approve", description, connection, edge cases), `adapters/{claude-code,opencode,codex}/.*/monorepo-harness-intent.*`, `core/governance/intents/AGENTS.md`, `README.md`, `INSTALL.md`, `PORTABILITY.md`, `tests/forge-approve.test.sh`, `tests/intent-approve-parity.test.sh`, `tests/argument-hint.test.sh`. No new installed file requires a manifest row.
  is added at the maintainer's request to document the upgrade steps below.

### Upgrade Notes

- **Instruction/script-only release; nothing to run.** The changed adapter commands and the new
  `tracker-issue.sh --show` mode ship in the bundle/adapters already tracked by manifests. Run
  `core/scripts/install-harness.sh --sync-only` and `core/scripts/install-adapter.sh <agent> --refresh`
  as usual, or just pull the updated tree. If your Claude Code command menu does not pick up hints
  immediately, re-run the adapter refresh for `claude-code`. `--show` works with an authenticated
  `gh` on GitHub projects and exits 3 with a handoff on other trackers or when `gh` is unreachable.

## [0.4.0-rc.24] - 2026-10-22

### Added

- **A tiered red-first test rule** (issue #46). The workflow said what to build and what to verify,
  but not **when** a test is written. One agent writing code and then the test can mirror the bug, so
  the suite stays green. Specs now declare a tier on the first line of `## Test / verification plan`:
  `Tier: red-first` for bug fixes and new behavior with a clear contract (write the failing test,
  record the failure, then implement), or `Tier: evidence-only` for UI, config, glue and exploration
  (manual or browser evidence is enough). `2_plan.md` orders red-first steps as failing test →
  implementation pairs, `4_verify.md` gains `## Red evidence` for the verbatim pre-implementation
  failure, and every adapter's build command writes and runs the test before touching implementation.
  The fallback records an after-the-fact negative check (save work, revert only the fix, watch it
  fail, restore) when red was missed. `task-state.sh check-red-evidence <task_dir>` prints an
  advisory when a red-first task has no evidence and **always exits 0**; a spec with no tier line is
  a legacy task and produces no warning, so existing task dirs keep passing.
- **Files** — `core/skills/agent-workflow/templates/{1_spec,2_plan,4_verify}.md`;
  `core/skills/agent-workflow/SKILL.md`; the three adapter build entry points (byte-identical
  bodies); `core/root-AGENTS.md` Critical Gotcha 5; `core/scripts/task-state.sh`
  (`check-red-evidence`); docs sync in `README.md`, `PORTABILITY.md`. Repo-local suite
  `tests/red-first-rule.test.sh` (88 cases, including parser scoping, CRLF, legacy layout, silence
  where the rule must not fire, file immutability and four mutation checks). No new installed file,
  so no manifest row. `changelogs/version-0.4.0-rc.24.md` is included at the maintainer's request —
  the release needs no command or manual follow-up.

### Upgrade Notes

- **Instruction/script-only release; nothing to run.** The changed templates, skill, root `AGENTS.md`,
  `task-state.sh` and the adapter stubs all already ship: `harness-update`'s normal bundle re-sync
  (`install-harness.sh --sync-only`) carries the core files, and step 7.5
  (`install-adapter.sh <agent> --refresh`) re-applies the three build entry points. The
  `agents-md-merge` skill carries the Gotcha 5 clause into an existing root `AGENTS.md` on upgrade.
  No gate changes, no artifact-layout changes, and no hard enforcement: the new check is advisory,
  fail-open, and silent for every task without a tier line.

## [0.4.0-rc.23] - 2026-10-18

### Added

- **Intents that travel as PRs can now be rejected** (issue #45). `/monorepo-harness-intent` had an
  approve-and-merge route (`intent-dispatch`) but no decline route, so a rejected intent's PR was
  either merged with a decision nobody could see or left open forever. The command now takes
  `--reject <PR-url> [<PR-url> ...]` and follows the skill's new `## Workflow — Reject`: resolve the
  PR's head, guard (a reviewed intent is refused — one `## Review` section ever; already `rejected` is
  a no-op; an already-merged PR is skipped by name), ask one batch consent plus an optional reason,
  write `status: rejected` and the `## Review` section on the PR's own branch, commit and push it,
  then ask a separate merge question. Merges go through `task-state.sh merge-intent-pr --reject
  [--yes]`, whose gate is the intent file's own `status: rejected` plus the in-turn `--yes` — a PR
  approval is expected to be absent and is **never** read in this mode (ADR
  `task_2026_10_18_intent_reject_flag/adr/0001`). Exit semantics 0/1/3 stay identical to the approve
  route, and `--reject` on any other subcommand exits 2.
- **Files** — `core/scripts/task-state.sh` (`--reject` option + gate swap in `merge-intent-pr`);
  `core/skills/intent-workflow/SKILL.md` (new `## Workflow — Reject` section, description triggers,
  edge cases); the three adapter intent entry points (one identical `--reject` bullet each);
  `core/governance/intents/AGENTS.md` (the PR-based reject path and the one-`## Review` invariant);
  docs sync in `README.md`, `INSTALL.md`, `PORTABILITY.md`. Repo-local test suite
  `tests/merge-intent-reject.test.sh` (never installed). No new manifest row: every touched file
  already ships.

### Upgrade Notes

- **Instruction/script-only release; nothing to run.** No new file reaches a consumer project, so
  there is no manifest row: `harness-update`'s normal bundle re-sync (`install-harness.sh
  --sync-only`) carries `task-state.sh` and the skill, and step 7.5 (`install-adapter.sh <agent>
  --refresh`) re-applies the three entry points. Nothing is gated, no artifact layout changes, and
  the approve route's behaviour is unchanged — `--reject` only reads when it is passed.
  `changelogs/version-0.4.0-rc.23.md` is included at the maintainer's request — the release needs no
  command or manual follow-up, so `changelogs/README.md` would normally omit it.

## [0.4.0-rc.22] - 2026-10-13

### Added

- **An objectivity rule: never flatter, never agree without evidence** (issue #42). The harness told
  the agent how to plan, build, verify and write, but never how to **judge** the developer's input —
  so nothing stopped it from agreeing with a weak design, dropping a correct answer under pushback,
  opening replies with praise ("Great idea!"), or hiding a failed test. Added the shared rule
  `core/governance/rules/objectivity.md` (judge the input not the person; say "no" with evidence; hold
  a correct position under pushback; no flattery openers; report outcomes as they are; do not
  over-correct), surfaced through a new numbered Critical Gotcha in `core/root-AGENTS.md` so it stays
  in context every turn, plus a Reference Map row.
- **Files** — `core/governance/rules/objectivity.md` (new); `core/root-AGENTS.md` (Critical Gotcha 7 +
  Reference Map row); `core/install-manifest.txt` (explicit audited row). No script, no gate, no
  adapter change.

### Upgrade Notes

- **File/instruction-only release; nothing to run.** No command and no gate or artifact-layout
  change. An installed project picks up the rule when `harness-update` re-syncs the bundle; the
  `agents-md-merge` skill carries the new Critical Gotcha into an existing root `AGENTS.md` on upgrade
  (its Step 4 inserts every `MISSING` gotcha and Step 5 treats harness-matching gotchas as
  harness-owned), so no skill change is needed. `changelogs/version-0.4.0-rc.22.md` is included at
  the maintainer's request — the release needs no command or manual follow-up, so `changelogs/README.md`
  would normally omit it.

## [0.4.0-rc.21] - 2026-10-13

### Added

- **A finished build now suggests a review, decided deterministically** (issue #41).
  `/monorepo-harness-build` ended silently, so a developer had to remember
  `/monorepo-harness-review`; nothing connected the two. It now ends by running the new agent-neutral
  `core/scripts/build-review-tier.sh <task_dir>`, which prints `simple` or `comprehensive` from two
  signals — the task's changed-file count (from the `3_memory.md` `commits:`, falling back to the
  plan's `## Affected files / modules`) and the spec's architectural signals (an `adr/` file, or a
  non-`N/A` `## Architectural decisions` / `## API / contracts` / `## Data model` section). A
  **simple** change (≤3 files, no signal) gets a one-line informational suggestion; a
  **comprehensive** one gets a direct question to run the review now — on yes, the `pr-review` skill
  runs inline. The step is advisory: it never blocks, never writes a file, and never runs without the
  developer's choice.
- **Files** — `core/scripts/build-review-tier.sh` (new); `core/skills/agent-workflow/SKILL.md`
  ("After the build" subsection + `-build` row note); `core/skills/pr-review/SKILL.md` (end-of-build
  note); `adapters/{claude-code,opencode,codex}` build stubs (new final step); `README.md`,
  `PORTABILITY.md` (docs sync); `tests/build-review-tier.test.sh` (16 cases). No manifest row changes
  (`core/` is a directory row).

### Upgrade Notes

- **Script/instruction-only release; nothing to run.** No command, no manifest row, no gate or
  artifact-layout change. An installed project picks up the new build step when `harness-update`
  re-syncs the bundle and re-applies its adapter. This is a **deviation from issue #41**: the issue
  asked for an automatic, blocking review before the unit-test phase, but the harness has no separate
  unit-test phase (tests are part of the implementation, and `4_verify.md` records their run) — so the
  review is a conditional, non-blocking suggestion at the end of the build. The issue text/title
  should be updated to match.

## [0.4.0-rc.20] - 2026-10-12

### Changed

- **The intent stage now queries the knowledge base** (issue #39). `/monorepo-harness-intent` capture
  ran straight to writing the intent file, and review only grepped the intent frontmatter — neither
  reached the repo-root `knowledge/`, so an intent could be filed over prior compiled knowledge
  without reading it. Now **Capture** runs `core/scripts/kb-index.sh query` (the ranked SQLite FTS5
  index over `knowledge/`, grep fallback without `sqlite3`/FTS5) *before* it writes the file, and
  records the result in a new `## Prior art` section — `- KB: [[<page>]] (knowledge/…)` per hit, or
  `- KB: no relevant pages` when there are none. **Review** runs the same query per pending intent,
  shows the ranked hits, and fills in `## Prior art` when it is missing. Capture is the section's only
  writer; review only fills a gap. This mirrors the plan's `- KB:` trace (#32) one stage earlier, the
  same way #27/#28 moved the query into the spec stage.
- **Files** — `core/skills/intent-workflow/SKILL.md` (Capture step 5 + Review step 2);
  `core/governance/intents/AGENTS.md` (the `## Prior art` section in the intent format + its rule);
  `adapters/{claude-code,opencode,codex}` intent stubs (name the query step); `README.md` Scenario 1,
  `PORTABILITY.md`, `INSTALL.md` (docs sync); `tests/prior-art.test.sh` (text guards). No manifest row
  changes.

### Upgrade Notes

- **Instruction- and text-only release; nothing to run.** No command, no manifest row, no gate change.
  An installed project picks up the new intent instructions when `harness-update` re-syncs the bundle
  and re-applies its adapter. On a project with no committed `knowledge/` yet, the query finds nothing
  and the intent records `- KB: no relevant pages`, exactly as before this release.

## [0.4.0-rc.19] - 2026-10-11

### Added

- **The harness now detects a pointer file that stopped importing `AGENTS.md`** (issue #31). The
  claude-code adapter reaches the single source of truth through the root `CLAUDE.md`'s `@AGENTS.md`
  import, but that file is a `tmpl` manifest row — never overwritten — so a repo that already had its
  own `CLAUDE.md` without the import silently got none of the root `AGENTS.md`: no "Before You Start"
  checklist, no gotchas, no KB-first rule. `audit-install.sh` gains `check_pointer_imports` (Check 7):
  for every adapter `tmpl`/`merge` row it reads the `@<path>` import token from the **shipped
  template** and reports the project file when it is missing, so a future pointer-based adapter is
  covered with no change to `core/`. `install-adapter.sh` adds a `Needs you:` line naming the exact
  one-line fix when an existing config file lacks the template's import.

### Changed

- **Files** — `core/scripts/audit-install.sh` (new `check_pointer_imports` + call site);
  `core/scripts/install-adapter.sh` (import-aware `Needs you:` note in the `merge`/`tmpl` branch);
  `core/skills/harness-update/SKILL.md` (step 9.5 `@AGENTS.md` import-gap bullet — updates skip the
  `tmpl` row, so the audit is the only catcher); `adapters/claude-code/INSTALL.md` and `PORTABILITY.md`
  (the pointer must import `AGENTS.md`). No manifest row changes.

### Upgrade Notes

- **Manual follow-up if your root `CLAUDE.md` has no `@AGENTS.md` line.** The adapter never overwrites
  the file; add the one line `@AGENTS.md` (or merge `CLAUDE.md.harness-proposed`). The audit now
  reports the gap by exact path, so it surfaces on the next check even if you skip the prompt. See
  `changelogs/version-0.4.0-rc.19.md`.

## [0.4.0-rc.18] - 2026-10-11

### Changed

- **A plan now records that the knowledge base was queried, and the gate surfaces a missing record**
  (issue #32). Even with the Phase 1 instructions fixed (#27), nothing showed whether the KB was
  actually queried before a spec or plan: `check-spec`/`check-plan` verified `phase:` and `check-adr`
  verified the ADR section, so a skipped prior-art step left no trace. `2_plan.md`'s existing
  `## Related prior work` section now carries a `- KB:` line — `- KB: [[<page>]] (knowledge/…)` naming
  the pages the query returned, or the explicit `- KB: no relevant pages` for none. New advisory in
  `task-state.sh check-plan` and `check-chain` (run by `-build`): when the `KB:` line is missing it
  prints a `— advisory: …` line and **still exits 0**, the same fail-open contract as `check-adr`, so
  an in-flight plan written before the convention is never blocked. The `pr-review` skill adds a
  Prior-art pass that raises a **Nit** when a matched task's plan has no KB citation.
- **Files** — `core/scripts/task-state.sh` (new `prior_art_warning` helper + two call sites + usage
  header); `core/skills/agent-workflow/templates/2_plan.md` (`- KB:` line contract);
  `core/skills/agent-workflow/SKILL.md` (Phase 1/2 wording + edge case);
  `core/skills/knowledge-base/SKILL.md` (query fast-path record step); `core/skills/pr-review/SKILL.md`
  (Prior-art pass + Nit); `PORTABILITY.md` (KB row + semantic note). No adapter change and no new
  manifest row — the rule lives in the shared template, script and skill.
- **Test** — repo-local `tests/prior-art.test.sh`: the `KB:` citation and `no relevant pages` forms are
  silent, a missing section or missing `KB:` line warns while exiting 0, `check-chain` advises without
  failing the chain, a wrong `phase:` still hard-fails (the gate is not weakened), and text guards on
  the template and the review skill.

### Upgrade Notes

- **No action required.** The check is advisory (`check-plan`/`check-chain` still exit 0 without it),
  and the template/script/skill changes are `copy` rows carried by the existing `core/` install row.
  A plan written before this convention is never blocked; it only gets the advisory line. See
  `changelogs/version-0.4.0-rc.18.md`.

## [0.4.0-rc.17] - 2026-10-11

### Changed

- **The start-of-task reminder is now read live from the root `AGENTS.md`, not hand-copied** (issue
  #29). The Claude Code `PostToolUse[ExitPlanMode]` hook embedded a 7-item checklist that had drifted
  from the template's 9 items — the target-workspace and knowledge-base-first items were missing — and
  the same kind of hand-written summary sat behind the codex reminders. New agent-neutral script
  `core/scripts/checklist-reminder.sh` extracts the `## Before You Start — Mandatory Checklist`
  section of the installed root `AGENTS.md` and emits it (Claude hook JSON by default, plain markdown
  with `--text`). The `ExitPlanMode` hook calls it, and every adapter's `-spec` stub runs it before
  writing `1_spec.md`, so the checklist is shown on the plan-mode path **and** the command-driven path,
  on all three adapters. A consumer's own edit to their root `AGENTS.md` checklist now flows through
  with no code change. Fail-open: missing `AGENTS.md`, missing section, or missing `jq` prints nothing
  and exits 0.
- **Files** — new `core/scripts/checklist-reminder.sh` (carried by the existing `core/` install row, no
  new manifest row); `adapters/claude-code/.claude/settings.json` (the `ExitPlanMode` reminder command
  now names the script; a `merge` row); `-spec` stubs on all three adapters
  (`adapters/claude-code/.claude/commands/monorepo-harness-spec.md`,
  `adapters/opencode/.opencode/commands/monorepo-harness-spec.md`,
  `adapters/codex/.agents/skills/monorepo-harness-spec/SKILL.md`).
- **Docs** — `adapters/claude-code/INSTALL.md` (merge note + capability row), `adapters/claude-code/README.md`,
  `adapters/AGENTS.md` (expectation 2), `PORTABILITY.md` (matrix row + semantic note), `README.md`.
- **Test** — repo-local `tests/checklist-reminder.test.sh`: item-count parity with `core/root-AGENTS.md`,
  the two items the old hook dropped, a simulated template edit, JSON validity, fail-open, and a
  reintroduction guard that fails if a checklist is hard-coded back into `settings.json` or a stub
  stops naming the script.

### Upgrade Notes

- **Claude Code — merge the proposed `settings.json`.** `.claude/settings.json` is a `merge` row, so an
  installed copy stages the change as `settings.json.harness-proposed` instead of applying it. Keep the
  `PostToolUse[ExitPlanMode]` entry whose command runs
  `core/scripts/checklist-reminder.sh` (replacing the old inline `jq` checklist). Without it nothing
  breaks: the `/monorepo-harness-spec` command still prints the checklist.
- **The `-spec` step arrives automatically** on all three adapters — the `-spec` stubs are `copy` rows
  and sync on the normal adapter refresh. No manual step for codex or opencode.

## [0.4.0-rc.16] - 2026-10-11

### Changed

- **The `-spec` and `-plan` stubs name the knowledge-base query** (issue #28). The stage command
  stubs are what the agent reads on every stage run, but none named the KB: only `-build` touched it,
  and only to write (`kb-ingest.sh` / `check-kb`), so from the stubs' point of view the KB was
  write-only. Each of the six stubs now has a step — **before** writing `1_spec.md` / `2_plan.md` —
  that runs `bash .agents/monorepo-agents-harness/core/scripts/kb-index.sh query "<1–3 keywords>"` and
  points at `core/skills/agent-workflow/SKILL.md` Phase 1 check 1 (the single source of the check, per
  `0.4.0-rc.15`): `-spec` keeps the top hits ready to cite; `-plan` cites the `knowledge/…` pages
  under `## Related prior work`. Files: `adapters/claude-code/.claude/commands/monorepo-harness-{spec,plan}.md`,
  `adapters/opencode/.opencode/commands/monorepo-harness-{spec,plan}.md`,
  `adapters/codex/.agents/skills/monorepo-harness-{spec,plan}/SKILL.md`. All six are existing `copy`
  rows — no manifest change.
- **Consistency sync** — `PORTABILITY.md` (Knowledge-base row and its semantic-difference note) and
  the `INSTALL.md` §6 Knowledge-base bullet no longer imply the KB is build-only; both now name the
  `-spec`/`-plan` read step. The Knowledge-base row's `-build` ingest step number is corrected to 6
  (it read `step 5`).

### Upgrade Notes

- No command and no manual step: this release changes stage stubs, two docs, and the release files —
  all carried by the normal bundle sync. No script, manifest, adapter row, hook, or gate change.
- Instruction-only: existing specs and plans are untouched. See
  `changelogs/version-0.4.0-rc.16.md` (records the change; nothing to run, no manual follow-up).

## [0.4.0-rc.15] - 2026-10-11

### Changed

- **The spec stage now reaches the knowledge base** (issue #27). `core/skills/agent-workflow/SKILL.md`
  Phase 1 check 1 only told the agent to grep `<workspace>/.agents/artifacts/index.md`, so the spec and
  plan stages never ran the ranked `kb-index.sh query` the root rule points at — the first query
  happened at build time. Phase 1 now runs **four** checks: (1) query the repo-root knowledge base
  first (`bash <bundle>/core/scripts/kb-index.sh query "<1–3 keywords>"`, BM25-ranked, grep fallback)
  and read the top pages; (2) grep the task indexes for what the knowledge base does not cover. Check 2
  also defines the **new-workspace** case (no index yet → grep every existing workspace index) and the
  **cross-cutting** case (also grep sibling workspace indexes); the repo-root index is read when the
  project has no `apps/`/`packages/`.
- **The plan template asks for knowledge-base citations** (issue #27).
  `core/skills/agent-workflow/templates/2_plan.md`'s `## Related prior work` now asks for a
  `[[page]]` (`knowledge/…`) line first, then the task-dir line, and keeps `- none found`.
- **Consistency sync** — `core/governance/artifacts/AGENTS.md` search-rule 6 names the knowledge-base
  query first, and `README.md` (Phase 1 prose and its `## Related prior work` examples) no longer
  describes the old single-grep behavior.

### Upgrade Notes

- No command and no manual step: this release changes stage instructions, a plan template, a governance
  doc, and the README only — all carried by the normal bundle sync. No script, manifest, adapter, or
  gate change.
- This is a guide-text change: existing specs and plans are untouched. See
  `changelogs/version-0.4.0-rc.15.md` (records the change; nothing to run, no manual follow-up).

## [0.4.0-rc.14] - 2026-10-11

### Changed

- **The root "Query Knowledge First" rule now names the ranked index** (issue #30). Since
  `0.4.0-rc.13` the knowledge base has a SQLite FTS5 index (`core/scripts/kb-index.sh query`), but
  both mentions in `core/root-AGENTS.md` — the Before You Start checklist and Agent Lifecycle 9 —
  still told the agent to read `knowledge/index.md` by hand and grep pages: the slow path the index
  was built to replace. Both now make the ranked query the first step
  (`bash .agents/monorepo-agents-harness/core/scripts/kb-index.sh query "<keywords>"`, BM25-ranked
  with a grep fallback when `sqlite3`/FTS5 is unavailable), then read the top pages. `knowledge/index.md`
  stays the browsing path for the full catalog.
- **The knowledge-base skill triggers at task start** (issue #30). Its `description` now includes
  "at the start of a spec or a plan (query prior art first)", so the skill loads when the KB-first
  rule is due instead of only at task end or on an unrelated knowledge question.

### Upgrade Notes

- No command and no manual step: this release changes the root `AGENTS.md` template and a skill
  description only. On the next update, `core/skills/harness-update/SKILL.md` step 9 reconciles your
  root `AGENTS.md` with the fresh template through a consent-gated merge
  (`core/skills/agents-md-merge/SKILL.md`) — it keeps all of your content and asks before writing.
  Accept the new "Query Knowledge First" wording when it is offered.
- No script, manifest, or adapter file changes, so there is nothing to install by hand.
- Upgrade prompt: `changelogs/version-0.4.0-rc.14.md` (records the changed text for reference; no
  hand-run command and no follow-up beyond the automatic `AGENTS.md` merge).

## [0.4.0-rc.13] - 2026-10-07

### Added

- **Ranked search over the knowledge base** (issue #25) — new `core/scripts/kb-index.sh` builds a
  gitignored SQLite FTS5 cache (`knowledge/.index.sqlite`) over `knowledge/**/*.md` and answers from
  it: `rebuild` (deterministic `find | sort`, temp file + `mv`, so an interrupted run can never
  leave an empty or half-written index), `query "<terms>"` (BM25-ordered paths with `snippet()` hits,
  `--kind` / `--workspace` / `--limit`), and `links --missing` / `links --orphans` (one SQL pass each
  over the `[[wiki-link]]` and markdown link edges). Query and lint **self-heal staleness first** — a
  page `kb-ingest.sh` just wrote is found with no manual rebuild — while `kb-ingest.sh` itself stays
  untouched, so task-end cost is still zero. `kind`, `workspace`, `task_slug` and `date` are derived
  from the page shapes in `knowledge/schema.md`; indexing raw `.agents/artifacts/` trees is
  deliberately left to phase 2 (the schema already carries those columns, so no migration then).
- **`/monorepo-harness-kb-index` in all three adapters** — a thin command over `kb-index.sh` that
  follows `core/skills/knowledge-base/SKILL.md` (three new `copy` manifest rows, and the Hard Rule 7
  enumeration in `adapters/AGENTS.md`).
- **`knowledge/.index.sqlite*` never reaches git** — new bundle row `core/gitignore-fragment.txt`,
  whose lines `install-harness.sh` merges into the consumer's root `.gitignore` idempotently (absent
  lines only) and `audit-install.sh` verifies verbatim in Check 5c, alongside an explicit
  `kb-index.sh`-in-bundle check.
- **`tests/kb-index.test.sh`** (34 cases): a double rebuild yields identical rows and query output, a
  failed and a `SIGKILL`ed rebuild leave the previous index answering, staleness self-heals on both
  add and delete, a `PATH` without `sqlite3` exits 1 with exactly one warning while the grep fallback
  still answers, and both link lints report what they should (README seeds and the root `index.md`
  are never orphans).

### Upgrade Notes

- The new script ships inside `core/`, so the normal update is enough
  (`/monorepo-harness-update`, or `install-harness.sh --sync-only`); refresh each adapter as usual —
  the three `/monorepo-harness-kb-index` files arrive from `copy` rows via
  `install-adapter.sh --refresh`. Upgrade prompt: `changelogs/version-0.4.0-rc.13.md` (no command
  to run by hand — the manifest-driven update covers everything; it records the `.gitignore` check
  and the `sqlite3`/FTS5 ranking note).
- **Your root `.gitignore` gains two lines** (`# Derived harness caches …` and
  `knowledge/.index.sqlite*`) on the next `install-harness.sh` run, sync-only included. They are
  appended only when absent, and `audit-install.sh` names any line you delete.
- **No schema migration and no manual indexing step.** The index does not exist yet on an installed
  copy; the first `query` builds it (sub-second at KB scale). Deleting `knowledge/.index.sqlite` at
  any time is safe — it is a cache, and the next query rebuilds it. A machine without `sqlite3`, or
  with a build lacking FTS5, gets one warning and a non-zero exit from `kb-index.sh`, and the skill
  falls back to `index.md` + grep exactly as before — same results, only the ranking is lost.
- Docs changed in the same release: `core/skills/knowledge-base/SKILL.md` (principle, query and lint
  workflows, never-do), a new index-layer section in `knowledge/schema.md`, `PORTABILITY.md`
  (matrix row + a new semantic-difference note), `README.md`, `INSTALL.md`, the three adapter
  READMEs and INSTALL.md tables, and `adapters/AGENTS.md` Hard Rule 7.

## [0.4.0-rc.12] - 2026-10-07

### Fixed

- **A repo-root task dir is now read by the gate and armed by the hook** (issue #22).
  `memory-gate.sh` and `hook-arm-build.sh` discovered task directories only under workspace parents
  (`apps/*`, `packages/*`, whatever `detect-monorepo-framework.sh` reports), so the directory the
  root `AGENTS.md` allows at the repository root — `<repo>/.agents/artifacts/task_<YYYY_MM_DD>_<slug>/`,
  the workspace of a repo with no `apps/` and no `packages/` — was invisible: the `-build` command
  wrote `build_started` and nothing ever enforced it. Both scripts now add
  `$ROOT/.agents/artifacts/task_*` to the same scan set, so arming and enforcing cannot disagree
  about it again.
- **A write into a directory that does not exist yet arms its plan** (`hook-arm-build.sh`). The
  written path was resolved by `dirname` and only when that parent already existed — while the first
  write of a build is normally a brand-new file in a brand-new directory. With a spelling the repo
  root does not share (a doubled slash from `TMPDIR`, a symlinked checkout) such a path matched
  neither the physical root nor `PWD`, the workspace rule failed closed and the plan stayed unarmed.
  The hook now walks up to the deepest directory that exists, resolves that one physically, and
  re-appends the part below it.

### Added

- **Regression tests for both halves** (`tests/memory-gate.test.sh`, 12 new cases): a repo-root
  build-stage dir is enforced by default mode and blocked by `--json`, in a fixture with `apps/` and
  in one with neither `apps/` nor `packages/`; a repo-root plan is armed by an ordinary write, never
  by an artifact write, and not by a write that belongs to a workspace plan; new-file writes arm in
  both layouts. Reverting either fix fails the cases that cover it.

### Upgrade Notes

- No new bundle or adapter file, so no manifest row and no copy step: `core/` ships whole. Run the
  normal update (`/monorepo-harness-update`, or `core/scripts/install-harness.sh --sync-only`) and
  refresh the adapter as usual.
- **The gate can now reach a repo-root task.** If a build-stage task lives in
  `<repo>/.agents/artifacts/`, commits and the Stop hook will start demanding its `3_memory.md`
  (and `4_verify.md` when the spec asks for one) — the enforcement that was always meant for it.
  Nothing to do when that directory does not exist or its tasks are already finished.

## [0.4.0-rc.10] - 2026-10-03

### Fixed

- **The arming hook now arms only what the gate would enforce** (issues #19, #20). `rc.9` gave the
  memory gate a build-stage marker, but the hook that writes it was left unscoped: it marked the
  newest task dir of **any** date, in **any** workspace, ordered by file modification time. Three
  consequences, all fixed by making the hook's candidate list identical to the gate's:
  - **A finished task was marked again by an unrelated write.** A task that already has
    `3_memory.md` is skipped, so a later edit anywhere in the repo can no longer stamp
    `build_started` into a committed, finished task dir and dirty it.
  - **A write in one workspace armed another workspace's plan.** A plan is now armed only when the
    written path is inside that plan's own workspace — the path in front of the task's own
    `.agents/artifacts/`, so the rule needs no lookup table and cannot disagree with where the dir
    lives. A path that cannot be placed arms nothing.
  - **An old task dir with a fresh mtime won.** "Newest" is now the **date in the directory name**
    (`task_<YYYY_MM_DD>_<slug>`), with mtime only as a tie-break inside one date, and only among
    dirs created today — the gate reads no other date. A `git checkout`, rebase or stash pop rewrites
    mtime, so mtime is not the task's age.
  - The stage question is no longer re-implemented in the hook: it calls `task-state.sh stage`, the
    same reader the gate uses, legacy plan filenames included.
  - `harness_task_dirs_newest_first` in `core/scripts/harness-common.sh` is the single order both
    scripts use, so the hook and the gate cannot drift apart. Each script falls back to its previous
    order when that library is absent — a shared library must never be able to switch a gate off.

### Added

- **`task-state.sh sync-commits <3_memory.md>` — keeps a memory's `commits:` list true after a
  rewritten history** (issue #21). A sha is a name a commit has on one branch: a rebase, squash or
  force-push leaves it pointing at nothing while the change itself survives, so a finished task's
  memory silently became a list of dead references.
  - **Identity by content.** A sha still reachable from the ref is kept as is; one that is not is
    matched by `git patch-id --stable` — the identity of the change rather than of one branch's
    history — and rewritten to the sha carrying the same content.
  - **Refused to guess.** `--ref` defaults to `origin/HEAD`, then `main`, then `master`, and the ref
    used is always printed. A sha with no unique match is left exactly as written, named in the
    report, and the command exits 1; a history that is not reachable at all exits 3 with nothing
    compared. Dry run by default, `--write` applies.
  - **`patch_ids:` in the memory frontmatter**, the durable join key for tools, written by
    `sync-commits` next to the shas it verified. The memory-gate does not require it, so a memory
    written before this version stays valid.

### Changed

- `core/root-AGENTS.md` (installed as the consumer's `AGENTS.md`): the memory bullet now names
  `patch_ids:` and points at `sync-commits` for a rewritten history. Follow-up: a few files the
  `-build` command writes are not covered by the file-write hook (`4_verify.md`, `index.md`).
- `hook-arm-build.sh` is now documented as workspace-scoped and today-scoped in `PORTABILITY.md`,
  `adapters/AGENTS.md` and the claude-code README, so an adapter author reads the real contract.
- The `agent-workflow` skill says plainly that `ls -t` orders by mtime, not by task age, and keeps
  it only as a same-day tie-break.

### Upgrade Notes

- No new bundle or adapter file, so no manifest row and no copy step: `core/` ships whole and
  `sync-commits` is a new subcommand of a script that already ships. Run the normal update
  (`/monorepo-harness-update`, or `core/scripts/install-harness.sh --sync-only`) and refresh the
  adapter.
- Behaviour change with no action needed: a `PreToolUse` hook in an installed claude-code copy will
  now arm **less** often — only for today's plans, in the workspace being written to, without a
  `3_memory.md`. If arming seems too quiet, check that the workspace really has a task dir created
  today: `ls -d apps/*/.agents/artifacts/task_$(date +%Y_%m_%d)_*`.
- To repair memories whose commits were already rewritten:
  `bash .agents/monorepo-agents-harness/core/scripts/task-state.sh sync-commits <task_dir>/3_memory.md --write`
  (dry run without `--write`).

## [0.4.0-rc.9] - 2026-09-29

### Fixed

- **The memory gate no longer blocks a task that never started building** (issue #17). `/monorepo-
  harness-spec` and `/monorepo-harness-plan` are supposed to end at a stage boundary, but the gate
  asked every task dir created that day for `3_memory.md` — so a legitimate spec-only turn was
  blocked, and on claude-code the block could repeat, because the Stop hook only ever saw "this task
  is missing its artifacts". The gate now asks **one question, read from one place**: has this task
  reached the build stage?
  - **The marker is one field, written once.** `build_started: <ISO-8601>` in `2_plan.md` frontmatter,
    written by the new `task-state.sh mark-build <2_plan.md>`. No new file, nothing in the artifact
    index, and a re-run never restamps it.
  - **`task-state.sh stage <task_dir>` is the single stage reader**, answering `none`, `spec`, `plan`
    or `build`. `memory-gate.sh`, `hook-arm-build.sh` and every doc read the same answer; the marker
    wins over file presence, so a build whose spec was later deleted is still a build.
  - **The newest task dir no longer masks an in-flight build.** The gate scans every task dir created
    today and keeps the ones at build stage, newest first, instead of enforcing whichever dir `ls -t`
    happened to return. Opening a fresh spec while yesterday's build is still open no longer hides it.
  - **Both modes are stage-scoped.** `--json` (Claude Stop hook) and the default mode (git
    pre-commit / CI) answer the same question, so CI cannot reject a commit a local hook allowed.
  - **The block still cannot repeat.** The gate reads its own hook input and stands down silently when
    `stop_hook_active` is true. Anything unreadable — absent, `false`, or malformed — still enforces:
    a fix for a blocking loop must never double as a switch to turn the gate off. A `jq` that is
    present but broken now also fails open instead of crashing the hook.
  - **Enforcement at build stage is unchanged**, including `4_verify.md` when the spec's verification
    plan is not `N/A` and the knowledge-base coverage check. If the stage reader cannot be found, the
    gate falls back to its old "newest task dir" behaviour rather than silently passing.

### Added

- **`core/scripts/hook-arm-build.sh` — the gate arms itself when implementation starts.** A `PreToolUse`
  hook for `Write`/`Edit`/`MultiEdit`/`NotebookEdit` watches the first write that is **not** a task
  artifact and calls `mark-build` on the newest plan. This covers the one path the marker cannot:
  an agent that leaves plan mode, writes `1_spec.md` + `2_plan.md` and edits code without ever
  running `/monorepo-harness-build`. It edits nothing itself, depends only on coreutils (jq when
  present, a unique-match fallback when not), and always exits 0 — a hook that cannot answer must
  never stand between an agent and its edit.
  - **Wired for claude-code** in `.claude/settings.json` (`Write|Edit|MultiEdit|NotebookEdit`).
  - **Codex keeps the prose path**, by design: Codex has no equivalent file-write hook whose matcher
    could be verified, so its `update_plan` reminder names `task-state.sh mark-build` explicitly. The
    gate itself is identical on every agent — only the arming differs (`PORTABILITY.md`).
- **`tests/memory-gate.test.sh` — 40 cases, repo-local.** Spec-only and plan-only pass; a build without
  memory or verify is blocked; `stop_hook_active` true is silent and false/malformed/absent still
  blocks; `N/A` verification plans need memory alone; kb coverage is unchanged; a newer spec-only dir
  does not mask a build; `stage` and `mark-build` are write-once; the hook arms on a code write, never
  on a `.agents/` write, and arms nothing when it cannot tell which file was edited. Each case runs
  against a throwaway installed-layout git fixture. The file is deliberately **not** in
  `core/install-manifest.txt` — `core/` ships whole, and a test tree must not reach a consumer.

### Changed

- **`core/root-AGENTS.md` (the installable root guidelines) — gotcha 5 now describes the real
  contract**: the memory gate scans every workspace and blocks a task from ending only once it has
  `build_started` and is missing `3_memory.md` (and `4_verify.md` when required) — a spec-only or
  plan-only task is never blocked, and a spec-only task is never gated at all.
- `core/skills/agent-workflow/SKILL.md`, `PORTABILITY.md`, `README.md`, `adapters/AGENTS.md`, the
  three adapter READMEs, all three adapter INSTALL guides, the root `INSTALL.md` smoke test, and
  `core/skills/ci-integration/SKILL.md` describe the same staged contract. The build command's
  new step 3 is `task-state.sh mark-build`; the three adapters keep identical step numbers.

### Upgrade Notes

- **One manual step for claude-code and codex installs.** Both adapter settings files are `merge` rows
  and both gained content, so an already-installed copy needs the new `PreToolUse` hook
  (claude-code) or the reworded `update_plan` reminder (codex). Run the normal adapter refresh, then
  accept the `.harness-proposed` changes in `.claude/settings.json` and `.codex/hooks.json`.
- **No commands to run and no manifest rows owed.** `core/install-manifest.txt` already copies the
  whole `core/` directory, so `core/scripts/hook-arm-build.sh` ships with the normal sync; no adapter
  gained or lost a file.
- **Nothing to migrate, and a task already in flight is not retro-blocked.** Plans written before this
  version have no `build_started`, so they read as `plan` and the gate stays quiet until the first
  write outside `.agents/` or the first `/monorepo-harness-build` marks them. That is intentional: a
  finished 0.4.0-rc.8 build keeps its own memory and verify files and needs no marker.
- **CI and pre-commit now allow spec-only and plan-only commits** — the intended effect, not a
  regression. Re-run your gate (`bash .agents/monorepo-agents-harness/core/scripts/memory-gate.sh`) if
  you expected a build-stage task to be blocked and it is not.
- See `changelogs/version-0.4.0-rc.9.md`.

## [0.4.0-rc.8] - 2026-09-29

### Added

- **A multi-phase intent can get one parent issue.** `tracker-issue.sh --create` takes `--parent
  <number-or-url>`, which maps to `gh issue create --parent` — a real parent/child relation on the
  tracker, not a label. Dispatch asks *"Start these N phases under an epic?"* inside the existing
  step 5 sign-off table, so the epic is consented to in the same turn as the phase list; on a "yes"
  it creates the epic (an ordinary issue, no new script) and files every phase as its sub-issue.
  - **At `N >= 2` only.** A single-phase intent gets no epic, no row and no extra question, and a
    second phase is never invented to justify one.
  - **`no epic` is an explicit answer**; it files the phases flat, exactly as before.
  - **A re-run never files a second epic.** The epic named in the intent's newest `## Dispatch` block
    is reused, and an open-work candidate becomes the epic only when the developer nominates it in the
    current turn — the automatic-dedupe prohibition of ADR
    `0002-dispatch_gates_open_work_and_consents_pr_merge.md` is unchanged.
  - **GitHub's create is atomic in its parent field**, so a child and its parent either both exist or
    neither does. There is no "created but unlinked" state to report, and a refused link is an
    ordinary exit-1 create failure recorded as `no issue yet (<reason>)` like any other.
- **`## Dispatch` — the intent records what it produced** (`core/governance/intents/AGENTS.md`).
  One append-only block per dispatch run (newest last) holding the tracker, the `Epic:` line (omitted
  entirely when there is no epic) and one `Phases:` line per phase slug with the key and URL the
  create actually returned, or `no issue yet (<reason>)`. It is the second thing dispatch records on
  the intent file and closes the traceability gap left once the PR is merged — **the number of files
  dispatch writes stays at two** (intent file + tracker cache); `## Dispatch` is a section of the
  existing intent, not a new file. No key is ever inferred from a title or carried over from an
  earlier turn, and a partial run records the partial truth.

### Changed

- **`tracker-issue.sh --create` now prints `tracker-issue: created number=<n>` before the URL.** The
  number is what a parent link and a `## Dispatch` row need, and deriving it from the URL meant every
  caller re-parsed a string it was never meant to parse. The URL is still the last line, so
  `tail -1` keeps working.
- **A `gh` too old for `--parent` degrades to flat, it does not fail.** The script probes
  `gh issue create --help` for the flag when `--parent` is used; without it (present in `gh` 2.100.0)
  it prints paste-ready title and body and exits 3 — the same floor as "`gh` not found". The phases
  are filed without a parent, the report says the epic is unlinked, and no dispatch is blocked. No
  version check exists anywhere else and no floor is pinned.

### Documentation

- `PORTABILITY.md` records the epic decision and the parent link as agent-neutral: same sign-off
  question, same `--parent` flag, same reuse rule on claude-code, opencode and codex, with the
  `tracker` subagent and the two inline agents changed together.
- The three adapter READMEs and the shared workflow paragraph in `README.md` describe the epic
  question, the sub-issue link and the `## Dispatch` record. `INSTALL.md` needed no change — no file
  was added to either manifest, so installation is unchanged.

### Upgrade Notes

- No commands, no manifest rows, no artifact-layout change, and nothing to migrate: intents dispatched
  under earlier versions simply have no `## Dispatch` block, and the first dispatch that follows writes
  one with no earlier epic to reuse.
- Optional: if you want the epic link, `gh` must be **2.100.0 or newer** (`gh --version`). On an older
  `gh` every phase still gets an issue, just without the parent link — there is no harness setting to
  change.
- See `changelogs/version-0.4.0-rc.8.md`.

## [0.4.0-rc.7] - 2026-09-28

### Added

- **`core/scripts/forge.sh` — the intent PR's forge is resolved, never assumed.** A new agent-neutral
  script owns every read of a pull request and the merge itself, so `task-state.sh` and
  `tracker-issue.sh` no longer hard-code GitHub. Subcommands: `resolve`, `probe`, `state`, `reviews`,
  `issues`, `merge`, `paste`.
  - **Platforms:** GitHub, GitLab (including nested groups), Bitbucket, Gitea and self-hosted hosts.
  - **Forge precedence:** the host in the `pr:` value itself, then a `forge:` line in
    `<repo-root>/.agents/tracker.md`, then this repo's `origin` remote. A bare `#42` with no
    `origin` is refused rather than assumed to be GitHub.
  - **Mechanism ladder, each rung probe-verified with a real read before any write is considered:**
    the platform's own CLI (`gh` / `glab` / `bb` / `tea`), then that platform's REST API using a token
    the project **already exports** (`GITHUB_TOKEN`, `GITLAB_TOKEN`, `BITBUCKET_TOKEN`,
    `GITEA_TOKEN`), then a project MCP server or a project skill. The harness installs, prompts for
    and stores no credential.
  - **Agent-only handoff:** a shell script cannot call an MCP tool, so when only the last rung exists
    the script names the config file and the server, states plainly that it cannot verify an approval
    and will not merge, and the agent makes the call with its own tools under the same rule. A project
    skill outranks a generic command, because the project's own procedure wins.
  - **Exit codes:** `0` done (resolved / probed / read / listed / merged / already merged), `1`
    refused or usage error, `3` not done — no mechanism could read it, which is a different answer
    from "the harness looked and said no".
- **`task-state.sh check-intent-approved` and `merge-intent-pr` work on any forge.** Both delegate
  every PR read to `forge.sh`. A cross-repository ref keeps its `owner/name` or full URL so it can
  never resolve against the current project, and `merge --explain` prints the exact command it would
  run (`gh pr merge 10 --merge`) so the write is inspectable before `--yes`.
- **`tracker-issue.sh --list-open` reads the board through `forge.sh`**, so the already-open
  duplicate check works on self-hosted and non-GitHub forges. Multi-word search terms and results
  matched across terms are de-duplicated. Issue **creation** remains GitHub-only in this release —
  reading a board and writing to it are separate axes (ADR
  `0003-forge_axis_is_separate_from_the_tracker_axis.md`).

### Changed

- **An approval the harness cannot read is no longer replaced by the intent file's own
  `status: approved`.** This is the one deliberate reversal in this release. In rc.6, if the PR could
  not be read, dispatch fell back to the file — so on **any** project whose PR the harness could not
  reach (which is every MCP-only or self-hosted setup, i.e. the setup this release exists to support)
  the file stood in for a human's decision, every single time. That was a standing permission slip
  with a success message attached. An unreadable approval is now `UNKNOWN`: `check-intent-approved`
  exits 1 and names the fact, `merge-intent-pr` exits 3 and hands off. The file is still
  authoritative in the one case it is meant to be — an intent with **no** `pr:` field at all — and
  the script reports which source it used.
- **A read that cannot happen is never a board state.** `--list-open` and `forge.sh` reads exit 3 on
  an unreadable board, and the skill says "unknown is never nothing is open" so an agent cannot
  answer the duplicate question from memory either.
- **A project skill outranks a generic command when both are available**, and a conflict is reported
  rather than silently resolved.
- **`merge-intent-pr` separates "refused" from "could not look".** Exit 1 means the harness read the
  PR and said no (still open); exit 3 means it could not read it at all, so the approval is unknown
  and nothing was merged. The three adapter entry points, the shared skill, the intents governance
  doc, `PORTABILITY.md`, `README.md`, `INSTALL.md` and the three adapter READMEs now describe the
  merge this way.

### Fixed

- **PR refs are normalized once, and the host in the ref wins.** A trailing `/files` or `/commits`
  suffix on a GitHub or Gitea PR URL, a scp-style URL (`git@host:owner/name/pull/42`), an `owner/name`
  pair containing dashes or digits, and GitLab nested groups all resolve to the same ref instead of
  being refused or misread.
- **Review state is a single uppercase vocabulary.** `CHANGES_REQUESTED` and `REQUEST_CHANGES` are
  both recognized as a request for changes; `OPEN` / `open` and `MERGED` / `merged` normalize, so a
  platform's own casing cannot silently satisfy the gate.
- **GitLab and Gitea REST merges no longer fail on the request itself.** The JSON body was being
  appended to the URL, so the request was malformed before the endpoint was ever reached; Gitea's
  merge field is now `{"Do":"merge"}` rather than GitHub's `{"merge_method":"merge"}`. A REST merge
  also confirms the response state before reporting success, instead of reporting on a 2xx alone.
- **A quoted or multi-word `pr:` survives end to end.** A `pr:` value wrapped in quotes reaches
  `forge.sh` unquoted, and a multi-word `--search` term on the duplicate check is one term rather
  than several.
- **`forge.sh` is executable in the installed bundle.** It was created non-executable, so a direct
  invocation failed with exit 126 while `bash forge.sh` worked — an inconsistency every other script
  in `core/scripts/` does not have.

### Upgrade Notes

- **`core/install-manifest.txt` already copies the whole `core/` directory**, so the new
  `core/scripts/forge.sh` needs **no** manifest row. Run the normal `/monorepo-harness-update` sync
  and the adapter refresh; see `changelogs/version-0.4.0-rc.7.md` for the `forge:` line you may want
  to add to `.agents/tracker.md`, and for the one manual follow-up that matters: if you relied on the
  rc.6 file fallback, an intent whose `pr:` the harness could not read is now refused rather than
  approved.

## [0.4.0-rc.6] - 2026-09-28

### Added

- **`/monorepo-harness-intent-dispatch` checks whether the work is already open before filing it.**
  Two asks, both asked on every agent, in this order, after the existing approval / push / scope /
  phase / sign-off steps:
  1. **"This work may already be open — create these phases anyway?"** — the command reads the
     project's own tracker (`tracker-issue.sh --list-open --search <keyword>...`, read-only) and
     shows every open match before creating anything. New read-only mode on `tracker-issue.sh`:
     repeatable `--search` terms, results unioned and de-duplicated by issue number, `count=0` is
     success, and the same tracker resolution and harness-repo refusal as `--create` so the check can
     never read the wrong board. It **writes nothing** — no comment, label, assignment or close —
     and nothing is created without an explicit yes in the current turn.
  2. **"Merge the intent PR (#N) now?"** — asked **last**, once every issue URL has been reported, so
     an unapproved PR never hides behind a successful dispatch. New `task-state.sh merge-intent-pr
     <intent.md> [--pr <ref>] [--yes]`: dry-run by default (prints title, state, approval source and
     the exact `gh pr merge` it would run), re-checks the approval itself, is idempotent on an
     already-merged PR, and merges with `gh pr merge <ref> --merge` only. It never passes
     `--admin`, never deletes the branch, and never squash/rebase/auto-merges.

### Changed

- **An approving review is read per reviewer, newest review wins.** `check-intent-approved` and
  `merge-intent-pr` share one reader: each reviewer's **latest** review decides, at least one must be
  `APPROVED`, and no reviewer may have `CHANGES_REQUESTED` as their latest. `DISMISSED` and
  `COMMENTED` are neutral, and a review superseded by a later one is ignored. Previously any single
  historical `APPROVED` satisfied the gate, so a review that was later retracted still let dispatch
  and a merge through. Exit codes are unchanged: 0 approved, 1 not approved, 3 `gh` missing or
  unauthenticated (the file's own `status:` is the fallback).
- **The two new steps write nothing.** Dispatch still writes exactly two files, and only when
  justified: the existing intent file's `status: approved` + `## Review`, and the
  `<repo-root>/.agents/tracker.md` cache. No task directory, no `0_intent.md`, no `1_spec.md`, no
  `2_plan.md`, no `index.md` row — a task is the tracker issue, and neither the found issues nor the
  merge outcome is recorded anywhere.
- **The advisory open-work check never blocks a dispatch the developer wants.** `gh` missing or
  unauthenticated, or a platform the harness recognizes but does not implement, exits **3**: the
  command says "I could not check whether this is already open", names the reason, records the skip
  in its report, and continues — the same fail-open contract issue creation has always had. A guard
  failure (exit 1) still stops, and a usage error (exit 2, e.g. a missing `--search`) is a call bug
  that must be fixed and retried rather than read as a board state.

### Fixed

- **A quoted `pr:` value is no longer refused.** `pr: "42"`, `pr: '42'` and a quoted PR URL are
  valid hand-written YAML and are what most people write; the value reached `gh` with its quotes
  attached, so `merge-intent-pr` failed on a ref that was perfectly good. One layer of surrounding
  quotes is now stripped before the ref is normalized.
- **An unexpanded `{{PR_URL}}`-style placeholder reads as "no PR", not as a broken ref.** The
  template ships `pr: <optional PR URL or #number>`, and a field filled in by hand is just as easily
  left as `{{PR_URL}}`. Both now take the same path as an absent field — "no PR to merge, pass
  `--pr <ref>`" — instead of "fix the field".
- **`merge-intent-pr` reads the PR's state before its reviews.** An already-merged PR is a no-op
  (exit 0) whatever its reviews say, so re-running the command on a merged PR no longer fails with
  "carries no approving review". The approval still gates the only write, and that write is reachable
  only from an `OPEN` PR.
- **`--list-open` without `--search` is a usage error (exit 2), not a guard failure.** It is a
  mistake in the call, not a fact about the board, and the skill now says so instead of treating it
  as a stop condition.

### Upgrade Notes

- No new file is added to the bundle or to any adapter, so there is **no manifest row to add** — the
  normal `/monorepo-harness-update` sync installs the changed scripts, skill, governance doc and the
  three dispatch entry points, and `--refresh` places the `tracker` subagent note. See
  `changelogs/version-0.4.0-rc.6.md` for the new commands to try and one manual follow-up: an intent
  whose approval was later retracted now fails the gate, by design.

## [0.4.0-rc.5] - 2026-09-28

### Fixed

- **`/monorepo-harness-intent-dispatch` no longer writes intent, spec or plan files.** Found on the
  first real run of `0.4.0-rc.4`: the command created `0_intent.md`, `1_spec.md` and `2_plan.md` per
  phase, plus an `index.md` row. Those files belong to `/monorepo-harness-spec` and
  `/monorepo-harness-plan`, which scope one task at a time — dispatch was running N stage chains in a
  single turn, on N tasks, behind one "Start these N phases?" gate. A task is now the tracker issue.
  - **Dispatch writes exactly two files, and only when justified:** the **existing** intent file's
    `status: approved` + `## Review` section, and the `<repo-root>/.agents/tracker.md` cache added in
    rc.4. It never creates an intent file, a task directory, `0_intent.md`, `1_spec.md`, `2_plan.md`
    or an `index.md` row.
  - Each phase's scope, workspace, verification command and intent link live in its **issue body**,
    which is where a phase is tracked from now on. The hand-off is
    `/monorepo-harness-spec <intent.md>` — the unchanged start of the chain — instead of
    `/monorepo-harness-build <2_plan.md>`, a file dispatch no longer creates.
  - `0_intent.md` keeps **exactly one writer**: `write-intent-ref.sh`, called by
    `/monorepo-harness-spec`. Two writers could let the stub disagree with itself about `source:`, and
    an `index.md` row for a directory nobody scoped indexes work that does not exist.
  - `tracker-issue.sh --plan` is now **optional** (its `tracker:` stays a resolution source when a
    caller has a plan). The `tracker` subagent no longer reads a plan or records a URL in one.
  - ADR `0001-dispatch_creates_issues_not_plan_artifacts.md` supersedes the 2026-09-25 task's ADR 0001
    — "one task directory per phase" is reversed, so the hand-off carries the reversal rather than
    quietly contradicting it.
  - `core/governance/intents/AGENTS.md` names the stub's single writer instead of describing the stub
    as if several commands might write it.

### Added

- **The approval gate now reads the intent's PR before the intent file.** `task-state.sh
  check-intent-approved <intent.md> [--pr <pr-ref>]`. An intent approved on its PR while the local
  file still said `pending` — the ordinary state right after a reviewer clicks "Approve" — was
  refused, and the developer was told the intent was not approved while the approval sat on the PR.
  The PR is the decision; the file is the record of it, and the command writes the record from the
  PR's reviewer and date rather than asking twice.
  - The state is verified in the script, not only in `gh`'s jq filter: a `CHANGES_REQUESTED` or
    comment-only PR is not an approval. Unrecognised output falls through to the file, the safe
    direction.
  - Missing or unauthenticated `gh`, or a non-GitHub `pr:`, warns and falls through to the file — a
    warning, not a failure, since the file is a complete source on its own.
  - A failure now names **both** sources it checked. The old message named only the file, and that is
    the message that misled the first run.
  - `--pr` is accepted only by this subcommand, and an unrecognized option exits 2 rather than being
    ignored — a typo in a gate argument must never read as "no PR, check the file only" and pass.

### Upgrade Notes

- No new installed file, so no manifest row and no command beyond the normal update sync.
- **Behavior change, no action required:** if you ran `/monorepo-harness-intent-dispatch` on
  `0.4.0-rc.4`, the task directories it wrote are still valid tasks and still work with
  `/monorepo-harness-plan` and `/monorepo-harness-build`. Leave them. Re-running dispatch now opens
  issues instead of rewriting those files, so a re-run cannot overwrite a spec or plan you revised.
- A phase's scope is re-derived from its issue plus the intent when you scope it with
  `/monorepo-harness-spec`, so read the issue body first — the phase's written spec now lives there
  rather than on disk.

## [0.4.0-rc.4] - 2026-09-28

### Added

- **Ship a repo-root knowledge base (Karpathy "LLM Wiki" pattern) compiled incrementally at task
  end.** Agents answer questions against a compiled, interlinked markdown layer (`knowledge/` at the
  consumer repo root) instead of re-deriving from per-workspace artifact trees on every query. Built
  on the existing artifact machinery rather than new tooling — markdown + grep only, no vector DB.
  - `core/knowledge-template/` — the seeded skeleton: `index.md` (master catalog), `log.md`
    (append-only ingest history), `overview.md`, `schema.md` (the KB constitution: page types,
    naming, link/citation rules), and `sources/`, `concepts/`, `modules/`, `decision-records/`,
    `verified-facts/` subdirectories. Raw task artifacts stay immutable; `knowledge/` is
    regenerable compiled output.
  - `core/skills/knowledge-base/SKILL.md` — the Karpathy "schema" as a skill: the task-end ingest
    workflow, the query fast-path (read `knowledge/index.md` + linked pages first), the periodic lint
    workflow (contradiction / stale / orphan detection, two-position documents on conflict), and the
    never-do floor.
  - `core/scripts/kb-ingest.sh` — the mechanical task-end ingest (structure, catalog rows, log entry,
    ADR copies, page skeletons); the agent authors the page prose per the skill and `knowledge/schema.md`.
    `core/scripts/scaffold-knowledge.sh` seeds `knowledge/` idempotently, never overwriting consumer
    content; `install-harness.sh` runs it in step 4c.
  - `core/scripts/task-state.sh check-kb <task_dir>` — read-only coverage gate (source synopsis,
    one decision-record per raw ADR, verified-facts when `4_verify.md` exists) plus a
    `core/scripts/memory-gate.sh` scope extension so a task that wrote `3_memory.md` but left
    `knowledge/` untouched fails the same universal gate as memory/verify.
  - Adapter `-build` stubs gain step 5 (run `kb-ingest.sh` + verify `check-kb` in the same commit);
    `core/root-AGENTS.md` gains Agent Lifecycle 9 (Query Knowledge First), a pre-plan checklist hit,
    a Reference Map row, and an Additional Context bullet.
  - New manifest rows (`core/knowledge-template`, `core/skills/knowledge-base/SKILL.md`), a
    `.claude/skills/` + `.agents/skills/` symlink and `opencode.jsonc` `instructions` entry per
    adapter, `audit-install.sh` Check 5c, `harness-update/SKILL.md` step 9.5 remediation, and
    `PORTABILITY.md` capability + semantic-difference rows.
- **The tracker a project uses is now inferred, confirmed, and cached (issue #9).**
  `tracker-issue.sh --infer` reads the **consumer project's** own `origin` remote and prints
  `platform= target= source= origin=` — `github.com` → `github`, `bitbucket.org` → `bitbucket`,
  `gitlab.com` → `gitlab`, anything else → `unknown`. Read-only, always exit 0, so an inference is a
  suggestion with a visible source rather than a silent decision. The new confirmed answer is
  remembered in `<repo-root>/.agents/tracker.md` (`tracker:`, `target:`, `confirmed:`) — a
  consumer-owned file, read with the awk frontmatter helper the script already had, so no `jq`, no
  manifest row, and no `.gitignore` work. Resolution order is now `--tracker` → project cache → the
  phase plan's `tracker:` (an audit record, not the cache). `jira` and `linear` became recognized
  platforms that end at exit 3 with paste-ready text and a handoff hint; any other platform is
  refused with a message that tells the caller to ask the developer, never silently redirected to a
  GitHub repository.

### Fixed

- **The harness repo is never an issue target (issue #9).** `/monorepo-harness-intent-dispatch` in a
  consumer project on v0.4.0-rc.3 was asked an open "which GitHub repo?" question, and the agent
  offered `atayahmet/monorepo-agents-harness` **first** — it is the most salient string in the
  harness's own context. Picking it would have filed a consumer app's tasks in the template's
  tracker. `tracker-issue.sh` now refuses a target matching the harness upstream on every path
  (`--repo`, the cached `target:`, the `origin` default) and in `--dry-run` as well as `--create`, so
  the refusal holds on every agent and every future caller rather than relying on an instruction; the
  skill, the `tracker` subagent and the three dispatch entry points all state it. The refusal matches
  the bundle's own `origin` too, so a fork or re-hosted bundle is covered.

### Changed

- `/monorepo-harness-intent-dispatch` asks "is `<inferred>` right, or do you file it somewhere else?"
  before any issue exists, and writes nothing to `.agents/tracker.md` before the developer answers in
  the current turn. A later run reuses the cached answer without asking; `--tracker` still overrides
  it deliberately.
- `PORTABILITY.md` gains a semantic-difference note: tracker resolution has no per-agent variance —
  inference, confirmation, cache and refusal are script- and skill-driven, so only the delivery of
  the script call differs (claude-code subagent, opencode/codex inline).

### Removed

### Upgrade Notes

- **Backwards-compatible, no manifest change, no prompt.** No file was added to the bundle or to any
  adapter, so there is no `core/install-manifest.txt` / `manifest.txt` row and no
  `changelogs/version-0.4.0-rc.4.md` prompt — re-run the normal `install-harness.sh --sync-only` +
  `install-adapter.sh <agent> --refresh` (or a fresh install) and the update flow carries it.
  - An existing phase plan with `tracker: github` still resolves exactly as before: the plan is now
    the last fallback instead of the first, so nothing that used to work stops working.
  - A consumer whose confirmed tracker is `jira` or `linear` now gets paste-ready text and exit 3
    (record "no issue yet", keep the task directories) where the script used to exit 1 and stop. Any
    other platform still exits 1, with a message that says to ask the developer.
  - Knowledge base (this release, from `[Unreleased]`): existing consumers keep their `.agents/`
    working state untouched; a `knowledge/` dir is seeded only on a fresh full install or by running
    `core/scripts/scaffold-knowledge.sh`. Research-only / `N/A` tasks (no `3_memory.md`) are skipped
    by ingest and pass the gate. Tasks that wrote `3_memory.md` after this upgrade must land a
    corresponding `knowledge/` update in the same commit (`check-kb`/memory-gate enforces it); the
    `changelogs/version-0.4.0-rc.0.md` prompt gives the one command for existing installs.

## [0.4.0-rc.3] - 2026-09-25

### Added

- **`/monorepo-harness-intent-dispatch <intent.md>` — an approved intent now becomes real work**
  (issue #5). `/monorepo-harness-intent` captures a problem and `/monorepo-harness-intent review`
  approves it, and then the harness went quiet: choosing the workspaces, splitting the intent into
  reviewable phases and recording the work in the team's tracker were all left to hand. The new
  command does that part — and only that part.
  - `core/skills/intent-workflow/SKILL.md` gains a third phase, `## Workflow — Dispatch`, next to
    Capture and Review. It verifies the approval first (`task-state.sh check-intent-approved`; a
    `pending` intent writes nothing), pushes the approval commit when the intent names a `pr:`
    field, confirms the workspace scope, proposes 3-5 phases (a phase is worth its own review), and
    records an explicit **"Start these N phases?"** sign-off before anything is written.
  - One task directory **and** one tracker issue **per phase**:
    `task_<YYYY_MM_DD>_<phase_slug>/` with `0_intent.md` (reference stub, never a copy), `1_spec.md`
    and `2_plan.md`, plus an index row, and a `## Tracker` section holding the issue URL. Phases stay
    independently buildable and independently closable, so a four-phase intent does not sit behind
    one closing gate.
  - `core/scripts/tracker-issue.sh` — creates the issue through tooling the developer already has
    authenticated. `--dry-run` is the default and creates nothing; `--create` prints the URL. Only
    GitHub Issues (the `gh` CLI) is implemented in this version, and the script is platform-dispatched
    so Linear/Jira is a new branch, not a rewrite. When `gh` is missing or unauthenticated it exits
    **3** with paste-ready issue text — the task directories still stand and the command reports "no
    issue yet", so it never claims an issue that does not exist.
  - `core/governance/intents/AGENTS.md` documents an optional `pr:` frontmatter field. An intent
    without one is complete and valid.
  - Three thin entry points — `.claude/commands/monorepo-harness-intent-dispatch.md` (claude-code),
    `.opencode/commands/monorepo-harness-intent-dispatch.md` (opencode),
    `.agents/skills/monorepo-harness-intent-dispatch/SKILL.md` (codex) — plus a claude-code
    `.claude/agents/tracker.md` subagent that creates the issues and returns the URLs. opencode and
    codex run the same script inline (no subagent primitive), so the capability is identical
    everywhere; see `PORTABILITY.md`.
  - Manifest rows: one `copy` per adapter entry point and one for the subagent. The resolved tracker
    is recorded as `tracker:` in each phase's `2_plan.md`, so **no config file is installed and
    nothing needs a `.gitignore` entry** — the plan is the cache, and `--tracker` overrides it.

### Changed

- `core/skills/intent-workflow/SKILL.md` — title, frontmatter `description`, the
  "Connection to `agent-workflow`" note (Dispatch is the one phase that writes task directories) and
  the edge-case list now cover dispatch. Capture and Review behavior is unchanged.
- Docs updated to match: `PORTABILITY.md` (capability row + two semantic-difference notes),
  `adapters/AGENTS.md` Rule 7 whitelist, `README.md` (feature bullet + all three adapter rows),
  `INSTALL.md` §6, and every adapter `README.md` / `INSTALL.md`.

### Removed

### Upgrade Notes

- **Backwards-compatible, and everything arrives by itself.** All additions are manifest rows, so the
  normal update path delivers them: the bundle sync brings the extended skill, the new script and the
  `pr:` documentation; `install-adapter.sh <agent> --refresh` places the entry point (and the
  `tracker` subagent on claude-code). **No command to run and no manual follow-up** — see
  `changelogs/version-0.4.0-rc.3.md`.
- **opencode needs no `opencode.jsonc` edit.** The command reaches
  `core/skills/intent-workflow/SKILL.md` by path, so the new Dispatch phase needs no new
  `instructions` entry. `audit-install.sh` Check 6 stays clean — a new core skill would have left
  that gap open on every upgrade.
- **Nothing implements a phase.** After `-intent-dispatch` the work still starts with
  `/monorepo-harness-build <2_plan.md>`, one phase at a time. A plan is never approved and executed
  in the same turn.
- **No credential is ever installed, asked for, or stored.** GitHub issues go through the `gh` CLI
  the developer already authenticated; Linear and Jira need an MCP server or API token that the
  **developer** installs. The harness ships neither, and the installer does not require `gh`.

## [0.4.0-rc.2] - 2026-09-25

### Added

- **`/monorepo-harness-update` is back on every adapter, with the README update prompt embedded**
  (issue #4). `0.1.0-rc.4` removed the per-adapter update entry points and left the README
  paste-in prompt as the only way in, so every update meant finding and copying that prompt by
  hand, out of a README copy that may be stale. The workflow never left the bundle — only the
  entry point did. It is now a command again, and the prompt ships with the harness.
  - `core/prompts/harness-update.md` — the paste-in prompt, now the single copy of the procedure
    in this repo. Versionless by design: the version engine is `harness-update.sh`, the file list
    is `core/install-manifest.txt`, the workflow is `harness-update/SKILL.md`.
  - `adapters/claude-code/.claude/commands/monorepo-harness-update.md`,
    `adapters/opencode/.opencode/commands/monorepo-harness-update.md`,
    `adapters/codex/.agents/skills/monorepo-harness-update/SKILL.md` — thin entry points that apply
    that prompt verbatim and then defer to the shared skill. Bodies are byte-identical; only the
    frontmatter differs per agent. The command never restates the workflow, so it cannot drift
    from the skill.
  - Manifest rows: one `copy` row per adapter command, plus an explicit row for the prompt file
    (`audit-install.sh` Check 2 now reports a missing command as a gap).
  - Docs: `PORTABILITY.md` (capability row, Codex note, adapter-authoring note), `README.md`
    (feature bullet, Scenario 5, the update section, the adapter table), `INSTALL.md` §7, and every
    adapter `README.md` / `INSTALL.md`. The README's 25-line update block is replaced by a link to
    `core/prompts/harness-update.md` — one copy of the prompt, still clickable on GitHub and
    resolvable inside an installed bundle.

### Changed

- `core/skills/harness-update/SKILL.md` states that the entry point exists again and where the
  prompt lives. Its workflow is unchanged.

### Removed

### Upgrade Notes

- **Backwards-compatible, and the new command arrives by itself.** All three additions are
  manifest rows, so the normal update path delivers them: step 7 syncs the bundle (including
  `core/prompts/harness-update.md`), step 7.5 runs `install-adapter.sh <agent> --refresh` and places
  the command. **No command to run and no manual follow-up** — see `changelogs/version-0.4.0-rc.2.md`.
- A project that still carries the pre-`0.1.0-rc.4` `/monorepo-harness:update` file in
  `.claude/commands/monorepo-harness/` keeps it: `--refresh` never deletes. It is harmless (it
  still points at the same skill) and `audit-install.sh` will report it as an extra file, exactly
  as `0.1.0-rc.4` documented. Remove it whenever you like; nothing depends on it.
- claude-code gets the flat `/monorepo-harness-update` name, matching its eight sibling commands
  and the same name on opencode and codex. The namespaced pre-rc.4 name is not resurrected.

## [0.4.0-rc.1] - 2026-09-24

### Added

- **A shared "simple English" writing standard applies to every generated file and every developer
  message.** The harness writes specs, plans, memory files, verify files, intents, ADRs,
  changesets, knowledge-base pages, review reports, and commit messages, and it talks to the
  developer during each step — all of that text must now be simple English (issue #1).
  - `core/governance/rules/simple-english.md` — the shared rule: short sentences, one idea per
    sentence, common words, active voice, lists over long paragraphs; technical terms (file names,
    commands, paths) stay exact. Written in simple English itself, with bad vs good examples —
    a spec paragraph and a developer question.
  - All 11 content-writing skills (agent-workflow, adr-workflow, intent-workflow,
    changeset-workflow, knowledge-base, pr-review, self-improvement-workflow, agents-md-merge,
    harness-update, ci-integration, monorepo) carry one standard reference line that resolves to the
    rule via the bundle-relative path `../../governance/rules/simple-english.md` — correct both in
    this source tree and in an installed `.agents/monorepo-agents-harness/core/` copy.
  - `core/root-AGENTS.md` gains Critical Gotcha 6 and a Reference Map row, so every consumer's
    generated `AGENTS.md` tells its agents to follow the rule.
  - Explicit `core/install-manifest.txt` row (the rule also ships via the `core` directory row).

### Changed

- No script, gate, adapter, or manifest-verb behavior changed; the rule is a writing standard that
  agents apply when generating content and messages.

### Removed

### Upgrade Notes

- **Backwards-compatible.** The rule auto-installs with the regular bundle sync (the `core` row);
  no command needs to run. Each consumer's `AGENTS.md` picks up Gotcha 6 and the Reference Map row
  through the normal step-9 reconciliation (`core/skills/agents-md-merge/SKILL.md`).

## [0.3.0-rc.1] - 2026-09-22

### Added

- **A starter project rule for local `AGENTS.md` upkeep ships with the harness.** The installer now
  seeds `.agents/rules/local-agents-md.md` into every consumer project: when an agent works in any
  directory inside a workspace — the workspace root (`apps/<name>/`, `packages/<name>/`) **or a
  nested subdirectory at any depth** (`apps/<name>/src/components/**`, `packages/<name>/lib/**`) —
  whose current state needs agent instructions, it MUST create an `AGENTS.md` there or update the
  existing one.
  - `core/project-rules-template/local-agents-md.md` — the seed rule (new `core/project-rules-template/`
    directory), shipped to the bundle as an **explicit `core/install-manifest.txt` row** (not just
    inside the `core` directory row) so the consumer-facing seed artifact is a first-class, audited
    install row.
  - `core/scripts/scaffold-project-agents.sh` — seeds `.agents/rules/` from the template, never
    overwrites existing files, and registers each newly created rule in `.agents/.harness-map.json`
    (via `update-harness-map.sh`, best-effort when `jq` is available) so `/monorepo-self-improve`
    inventories it instead of proposing a duplicate.
  - `core/scripts/install-harness.sh` runs the seed as step 4b of a full install; `--sync-only`
    (updates) skips it by design — the update path reaches it through the release prompt below.
  - `core/scripts/audit-install.sh` gains Check 5b: a project-rules seed missing from
    `.agents/rules/` is reported as a gap (presence only — a rule file the project edited is never
    compared).

### Changed

- **`core/root-AGENTS.md` Reference Map now ships one rule.** The "template ships none" wording is
  replaced by the seed explanation, and a `.agents/rules/local-agents-md.md` row is added so agents
  discover the rule; the `.agents/rules/*.md` "Additional Context Locations" bullet now notes the
  seeded starter.

### Removed

### Upgrade Notes

- **Backwards-compatible.** Existing consumers keep all their `.agents/rules/`; the seed step only
  creates files that do not exist yet. The reference-map row lands via the normal `AGENTS.md`
  reconciliation (step 9), which runs after the seed, so it never points at a missing file.
- **Commands to run (updates):** seed the new starter rule with
  `bash .agents/monorepo-agents-harness/core/scripts/scaffold-project-agents.sh` (see
  `changelogs/version-0.3.0-rc.1.md`). Fresh installs do this automatically.

## [0.3.0-rc.0] - 2026-09-22

### Added

- **`/monorepo-harness-changeset <2_plan.md>`** — drafts a changesets-compatible release entry
  (`.changeset/monorepo-harness-<YYYYMMDD>-<slug>-r<N>.md`) for a finished task, derived from its
  artifacts, without adding `@changesets/cli` as a dependency:
  - `core/scripts/draft-changeset.sh` — deterministic generator + guards: `task-state.sh check-plan`
    gate, `.changeset/` preflight (absent → refuse, point at `changeset init`), explicit
    `--package`/`--bump` pairs (packages and bump levels are user-confirmed policy, never
    machine-decided), a duplicate guard keyed on the deterministic filename, and a summary
    auto-derived from `3_memory.md` → `1_spec.md` → `2_plan.md` with `--summary` override.
  - `core/skills/changeset-workflow/SKILL.md` (78 lines) — the proposal + consent workflow, the bump
    heuristic table, the multi-changeset/revision flow, and the hard never-do list (never run
    `changeset`, never create `config.json`, never pick bumps unilaterally). A changeset carries bump
    types only — the `v1.0.0-alpha.0 → v1.0.0-alpha.1` sequence stays the job of the consumer's own
    `changeset pre` + `changeset version`.
  - Adapter entry points on all three adapters (`adapters/{claude-code,opencode,codex}`) gated on
    `check-plan` and user confirmation; skill symlinked for claude-code/codex, `instructions` entry
    added to the opencode template.
- **One plan → many changesets.** Each merged revision of a long-lived plan gets its own changeset via
  `--revision N`, so a pre-release train (`alpha.0`, `alpha.1`, …) accumulates pending entries the
  way stock changesets does.

### Changed

- `adapters/AGENTS.md` Rule 7 whitelist now includes the changeset-draft trigger; `PORTABILITY.md`
  gains a capability-matrix row and a semantic-difference bullet (bumps are user policy identically
  on every agent; file production is script-driven and agent-neutral).

### Removed

### Upgrade Notes

- **Changeset feature auto-installs with the normal sync** — the script and skill ship under the
  existing `core` manifest row; the three adapter stubs are new `copy`/`link` rows that reach the
  project when the installed adapters are refreshed.
- **Commands to run:** re-apply every installed adapter so the new `/monorepo-harness-changeset`
  entry points reach the project. From upgrade runs this is the usual
  `bash .agents/monorepo-agents-harness/core/scripts/install-adapter.sh <agent> --refresh` (see
  `changelogs/version-0.3.0-rc.0.md`).
- **Manual follow-up (opencode only):** the new shared `changeset-workflow` skill reaches opencode
  only through your root `opencode.jsonc` `instructions` array (a `merge` row that is never
  rewritten). Add `.agents/monorepo-agents-harness/core/skills/changeset-workflow/SKILL.md` to it, or
  follow the `opencode.jsonc.harness-proposed` the installer leaves; `audit-install.sh` reports the
  missing entry until you do.

## [0.2.0-rc.7] - 2026-09-21

### Added

- **`core/skills/agent-workflow/templates/`** — the five fill-in artifact templates (`0_intent_ref.md`,
  `1_spec.md`, `2_plan.md`, `3_memory.md`, `4_verify.md`) now live as separate files next to the
  skill, byte-identical to the blocks they replace. Agents read the phase's template file, then
  create the artifact in the task directory; the skill points to each template inline.

### Changed

- **`core/skills/agent-workflow/SKILL.md` reduced from 371 to 240 lines with no capability loss.** The
  inline template blocks were extracted to `templates/` (one pointer line each), the two ASCII
  directory diagrams were consolidated into one tree plus a packages note, and the duplicated
  research-only explanation was collapsed to the Stage-commands paragraph with the edge case pointing
  back. All normative prose is preserved: phase timing, stage-command gates, stop-and-wait,
  Build-scope confinement, edge cases, slug/naming rules, and every script/skill cross-reference.
- `adapters/AGENTS.md` wording corrected: "Templates come from the agent-workflow skill"
  (`SKILL.md` + `templates/`), not "from the SKILL.md" alone (repo-internal guidance, not installed).

### Removed

### Upgrade Notes

- **No manual follow-up required.** The `core` manifest row already installs the whole skill
  directory, and adapter skills are linked wholesale, so `templates/` reaches every consumer with
  the normal harness-update sync — no commands, no re-install, no artifact/gate change. The
  extracted templates are byte-identical to the previous inline blocks, so plan/spec/memory/verify
  artifacts produced before and after this release are interchangeable.

## [0.2.0-rc.6] - 2026-09-21

### Added

### Changed

- **`-build` implementation is now strictly confined to the approved spec/plan scope.** In consumer
  monorepos the implementation started by `/monorepo-harness-build <2_plan.md>` has sometimes built
  applications that are not named in the task's `1_spec.md` and `2_plan.md` (unplanned workspaces/
  apps scaffolded on the agent's own initiative). The guardrail "change only what the task requires"
  was too vague. The harness now enforces a hard boundary at every instruction layer:
  - **`core/skills/agent-workflow/SKILL.md`** gains a **Build scope** rule before Phase 3: the
    implementation touches only what `1_spec.md`'s `## Scope` / `## Acceptance criteria` and
    `2_plan.md`'s `## Affected files / modules` declare; creating any file, app, package, or workspace
    the plan does not name is forbidden; and when scope must genuinely grow the agent must **stop
    implementing**, report, and extend spec+plan (append a `revisions:` log entry) on approval before
    resuming. The stage-command table's `/monorepo-harness-build` row now names the confinement.
  - **`core/root-AGENTS.md`** gains Critical Gotcha 5 — the same boundary, installed into every
    consumer project's root `AGENTS.md`.
  - **All three `/monorepo-harness-build` entry points** (claude-code command, opencode command,
    codex skill) tighten step 3 with byte-identical text pointing at the two artifact sections and
    forbidding unlisted apps/packages/files.

### Removed

### Upgrade Notes

- **Reconcile your root `AGENTS.md`.** This release adds Critical Gotcha 5 to `core/root-AGENTS.md`.
  The normal harness-update flow proposes the merge via `agents-md-merge`; accept it so consumer
  agents enforce build-scope confinement.
- **Re-install installed adapters.** The updated `/monorepo-harness-build` entry point files must
  reach your project. The harness-update workflow does this in step 7.5; otherwise run
  `install-adapter.sh <agent> --refresh` once per installed adapter (`claude-code`, `opencode`,
  `codex`).
- **No artifact or gate migration.** This is an instruction change only — task directories, the
  artifact format, and the `task-state.sh` gates are unchanged.

## [0.2.0-rc.5] - 2026-09-21

### Added

### Changed

- **`core/skills/agent-workflow/SKILL.md`** docs tightened: the frontmatter `description` now counts
  the actual four artifacts (spec, plan, memory, verify), names all driving triggers (stage commands
  plus the plan-mode approval signal), and drops the project-specific example workspace names; the
  `<workspace>` definition now derives from the project's `apps/*` / `packages/*` directories instead
  of a hardcoded list; and the research-only path (hand-written plan, no spec/memory/verify) is
  documented consistently with the `-plan`/`-build` gates.

### Removed

### Upgrade Notes

- **No manual follow-up required.** Docs-only change to an installed skill; it ships with the normal
  harness-update sync and does not change any artifact format or gate behavior.

## [0.2.0-rc.4] - 2026-09-11

### Added

### Changed

- **`core/skills/intent-workflow/SKILL.md`** now authorizes the agent to add an optional `## Visual summary` section with a mermaid diagram to generated intent files when it would clarify the content; diagrams must not be added if they feel forced.
- **`core/governance/intents/AGENTS.md`** intent template now includes the optional `## Visual summary` section for mermaid diagrams.

### Removed

### Upgrade Notes

- **No manual follow-up required.** The intent template and skill instruction change ships with the normal harness-update path; intent files created before this release are unaffected.

## [0.2.0-rc.3] - 2026-09-03

### Added

- **`.agents/.harness-map.json` component map.** The self-improvement workflow (`/monorepo-self-improve`)
  now records every project-owned rule, skill, agent, and command it creates in a machine-readable
  JSON inventory at the consuming project's root.
- **`core/scripts/update-harness-map.sh`.** A deterministic helper that adds or updates map entries,
  prevents duplicates via the `name` + `type` unique key, preserves `createdAt`, and refreshes
  `updatedAt` / `lastUpdated`.

### Changed

- **`core/skills/self-improvement-workflow/SKILL.md`** now reads `.agents/.harness-map.json` before
  proposing components, marks each proposal as `new` or `update`, and invokes
  `update-harness-map.sh` after writing files.
- **`core/governance/rules/rule-template.md`** reminds agents to register each rule in the map.
- **`core/root-AGENTS.md`** documents `.agents/.harness-map.json` in the Reference Map and Additional
  Context.
- **Adapter `/monorepo-self-improve` entry points** (claude-code, codex, opencode) instruct the agent
  to read the map first and update it on apply.

### Removed

### Upgrade Notes

- **Reconcile your root `AGENTS.md`.** This release adds a Reference Map row for
  `.agents/.harness-map.json`. The normal harness-update flow will propose the merge via
  `agents-md-merge`; accept it so future agents know about the component map.
- **Re-install installed adapters.** The updated `/monorepo-self-improve` command files must reach
  your project. The harness-update workflow does this in step 7.5; otherwise run
  `install-adapter.sh <agent> --refresh` once per installed adapter (`claude-code`, `opencode`,
  `codex`).
- **No manual migration of existing components.** Components created before this release are not
  backfilled; only newly created components are recorded.

## [0.2.0-rc.2] - 2026-09-03

Closes the two loose ends left by the `/monorepo-self-improve` release: an output directory that was
referenced but never defined, and an opencode wiring step that existed only as prose in a release
prompt.

### Added

- **`.agents/self-improve-proposals/<YYYY_MM_DD>-<slug>.md` is now a defined output.**
  `core/skills/self-improvement-workflow/SKILL.md` previously mentioned this path once, in the "no"
  branch of its approval gate, with no naming convention, no stated contents, and no entry in root
  `AGENTS.md` — so an agent that saved a report there produced a file nothing else in the harness
  knew how to find. It is now Outputs §4: one file per run, the exact proposal report plus a
  `Status:` line (`declined` / `deferred` / `partially applied — <what landed>`), never overwritten,
  offered rather than written unasked. It is listed in `core/root-AGENTS.md` under Additional
  Context Locations with an instruction to read it *before* re-running the workflow, so a pattern
  the user already declined is cited instead of re-proposed.
- **`audit-install.sh` Check 6 — opencode `instructions` coverage.** opencode installs no skill
  symlinks: shared `SKILL.md` files reach the agent only through the `instructions` array of the
  project's own root `opencode.jsonc`, which is a `merge` manifest row — written once, never
  overwritten. A release that adds a shared skill therefore *cannot* wire it in, and Check 2 could
  not see the gap because merge rows are existence-checked only. The audit now compares the
  project's `opencode.jsonc` (or `opencode.json`) against the adapter's and reports each missing
  `core/skills/*/SKILL.md` entry by exact path. Matching is on the `core/skills/<name>/SKILL.md`
  suffix, so a bundle vendored under a non-default prefix is not a false positive.

### Changed

- **`core/skills/self-improvement-workflow/SKILL.md`** — Scope gains a `Record` step; the approval
  gate's `no` branch and the declined-`AGENTS.md`-merge edge case both point at the now-defined
  report convention (the latter with `Status: partially applied` and the `AGENTS.md.harness-proposed`
  path as the named follow-up); the "no writes without approval" constraint explicitly covers the
  report itself.
- **All three `/monorepo-self-improve` entry points** (claude-code command, codex skill, opencode
  command) gain an identical step 7 for the declined/deferred report, preserving byte-for-byte
  parity below the frontmatter.
- **`core/skills/harness-update/SKILL.md`** — step 7.5 now names the opencode `instructions` case as
  something `--refresh` structurally cannot cover and defers to the audit rather than to guesswork;
  step 9.5 gains an "opencode `instructions` gap" resolution branch (show the line, ask, add only on
  approval, carry to step 11 follow-ups if declined).
- **`adapters/opencode/manifest.txt`, `INSTALL.md`, `README.md`** — the "no skill symlinks" note now
  states the consequence (new shared skills are a manual merge on every upgrade) and names Check 6
  as what keeps it honest, instead of leaving it to a per-release prompt.
- **Docs** — `README.md`, `INSTALL.md`, `PORTABILITY.md` and the three adapter READMEs describe where
  declined proposals land; `PORTABILITY.md`'s opencode column records the `instructions` merge-row
  constraint.
- **`.gitignore`** (this repo's own, dogfooding) ignores `/.agents/self-improve-proposals/`, next to
  `/.agents/artifacts/`. The harness itself still ships no `.gitignore` — whether to track these
  reports stays the consuming monorepo's decision, and the skill says so.

### Upgrade Notes

- **No changelog prompt ships for this release, by design.** The one manual follow-up it touches —
  the opencode `instructions` entry — is exactly what Check 6 now audits and what
  `harness-update` step 9.5 now resolves. Shipping it as prose again would undo the fix
  (`changelogs/README.md`: prompts never carry what the workflow already does).
- **opencode projects may see a new gap on the next audit.** If you upgraded to `0.2.0-rc.0`/`-rc.1`
  and never merged `opencode.jsonc.harness-proposed`, `audit-install.sh` will now report the missing
  `core/skills/self-improvement-workflow/SKILL.md` entry. That is the previously-silent gap becoming
  visible, not a regression: add the line to your `instructions` array. The slash command worked
  without it; the skill was never auto-loaded.
- **Root `AGENTS.md` gains one Additional Context Locations bullet.** The normal step 9
  `agents-md-merge` reconciliation proposes it — no manual diffing.

## [0.2.0-rc.1] - 2026-09-03

### Added

- **`core/scripts/write-intent-ref.sh`** — a helper script that mechanically creates the
  `0_intent.md` reference stub for intent-seeded tasks. It validates that the referenced intent is
  `status: approved`, computes the relative `source:` path from the task directory, and writes the
  stub with `phase: intent-ref`. This removes the agent's discretion at the exact step where the
  intent file was sometimes copied in full.

### Changed

- **`task-state.sh check-chain` now rejects non-stub `0_intent.md` files.** When a task directory
  contains `0_intent.md`, its frontmatter `phase:` must be `intent-ref`; otherwise the chain check
  fails with a clear error. The existing `source:` resolution and original-intent approval checks
  remain in place.
- **All three `/monorepo-harness-spec` adapter commands** now instruct the agent to call
  `write-intent-ref.sh` instead of asking it to hand-write the reference stub.
- **`core/skills/agent-workflow/SKILL.md`** documents the helper script in the reference-stub
  section.

### Removed

### Upgrade Notes

- **Refresh installed adapters.** The updated `/monorepo-harness-spec` command files must reach your
  project. The harness-update workflow does this in step 7.5; otherwise run
  `install-adapter.sh <agent> --refresh` once per installed adapter (`claude-code`, `opencode`,
  `codex`).
- **Copied `0_intent.md` files need conversion.** Any existing task directory that contains a full
  copy of an intent instead of the `phase: intent-ref` stub will now fail `check-chain`. Convert
  such files with
  `write-intent-ref.sh <task_dir> <workspace>/.agents/intents/intent_<YYYY_MM_DD>_<slug>.md`.

## [0.1.0-rc.10] - 2026-09-02

### Added

### Changed

- **`0_intent.md` is now a reference stub, not a copy.** Task directories seeded by an approved
  intent no longer duplicate the intent's content into `0_intent.md`; instead it's a small stub with
  a `source:` frontmatter link pointing back to the real intent file under
  `<workspace>/.agents/intents/`, which stays the single source of truth. `core/scripts/task-state.sh`
  `check-chain` now resolves that `source:` link and checks approval on the **original** intent file
  rather than on the local copy — so an intent rejected after a task was seeded is now caught too.
  Updated in `core/skills/agent-workflow/SKILL.md`, `core/governance/intents/AGENTS.md`,
  `core/scripts/task-state.sh`, the three adapters' `/monorepo-harness-spec` stubs, their READMEs,
  `adapters/AGENTS.md`, `core/governance/artifacts/AGENTS.md`, and the root `README.md`.

### Removed

### Upgrade Notes

- **No manual follow-up required.** Prompt/script change only — no manifest rows, no artifact
  migration (no existing task directory contains a `0_intent.md` yet). Installed projects pick it up
  on the normal harness-update path.

## [0.1.0-rc.9] - 2026-09-02

### Added

### Changed

- **Spec and plan artifacts now explicitly reference the seeding intent.** Intent-seeded tasks must
  include `intent: 0_intent.md` in `1_spec.md` frontmatter and cite the intent in `2_plan.md`'s
  `## Problem` section (e.g. `problem originally captured and approved in [0_intent.md](0_intent.md)`).
  Ad-hoc tasks with no `0_intent.md` omit the frontmatter line and the trailing clause. Updated in
  `core/skills/agent-workflow/SKILL.md` and `core/governance/intents/AGENTS.md`.
- **No manual follow-up required yet.**

## [0.2.0-rc.0] - 2026-09-02

### Added

- **Self-improvement workflow (`/monorepo-self-improve`).** A new harness capability lets consumer
  projects harvest recurring patterns from their own agent working state — `<workspace>/.agents/lessons.md`,
  `<workspace>/.agents/artifacts/index.md`, and recent `3_memory.md` files — and turn them into
  durable, project-owned artifacts:
  - `.agents/rules/<topic>.md` for simple guidelines and constraints.
  - `.agents/skills/<new-skill>/SKILL.md` for multi-step, project-specific workflows.
  - Root `AGENTS.md` Reference Map updates so agents discover the new rules and skills.
- **`core/skills/self-improvement-workflow/SKILL.md`** — shared instructions for pattern detection,
  proposal reporting, and (only after explicit approval) writing consumer-owned files. It explicitly
  forbids modifying `.agents/monorepo-agents-harness/` at runtime.
- **`adapters/opencode/.opencode/commands/monorepo-self-improve.md`** — thin slash command that
  delegates to the shared skill.
- **`core/governance/rules/rule-template.md`** — template for generated `.agents/rules/*.md` files.
- **Reference Map guidance in `core/root-AGENTS.md`** — documents `.agents/rules/*.md` and
  `.agents/skills/*/SKILL.md` as project-owned instruction locations.

### Changed

### Removed

### Upgrade Notes

- **Reconcile your root `AGENTS.md`.** This release adds Reference Map rows for `.agents/rules/*.md`
  and `.agents/skills/*/SKILL.md`. The normal harness-update flow will propose the merge via
  `agents-md-merge`; accept it so future agents know where project-owned rules and skills live.
- **opencode users: merge `opencode.jsonc`.** The self-improvement skill is added to the adapter's
  `instructions` list. The update flow writes `opencode.jsonc.harness-proposed`; merge it to enable
  auto-loading. The `/monorepo-self-improve` command works regardless.
- **Re-install installed adapters.** Run `install-adapter.sh <agent> --refresh` for each agent you
  use so the new `/monorepo-self-improve` entry point and skill symlink land.
- **No gate or artifact-layout migration.** Existing task directories and the memory-gate are
  unchanged.

## [0.1.0-rc.8] - 2026-08-28

### Changed

- **Intent capture now asks before creating (and committing to) a dedicated `intent/<slug>` branch.**
  On capture the workflow already asked which workspace the intent goes under; it now also present a
  slug-derived branch name it **recommends** (e.g. `intent/add_login_form`) and asks the author to
  confirm or decline creating it via `git switch -c` / `git checkout -b`. If a branch is created, it
  then asks **separately** whether to commit the `status: pending` intent file to that branch. Both
  are explicit in-turn consent questions — a branch is never created, and a pending intent is never
  committed, without the author's answer. Whether the intent file is actually tracked by git is left
  to the host project, whose `.gitignore` decides it — the harness does not mandate or force it
  (`install-manifest.txt` deliberately ships no `.gitignore`). This is a single-source-of-truth change
  to `core/skills/intent-workflow/SKILL.md` plus the matching rule in
  `core/governance/intents/AGENTS.md`; the three adapters' `/monorepo-harness-intent` stage files were
  updated to reflect the new workspace → branch → commit consent flow, and `PORTABILITY.md` notes that
  the flow now uses native `git` branch/commit alongside the existing consent questions.

### Upgrade Notes

- **No manual follow-up required.** Prompt/rule change only — no manifest rows, no gate changes, no
  migration. Branch/commit only happen when the author consents during capture; whether a project's
  `.gitignore` excludes `<workspace>/.agents/intents/` is that project's own decision, and the harness
  never force-adds an intent against it. Installed projects pick the behavior up on the normal
  harness-update path (the intent skill + rules + stage files ship in the bundle).

## [0.1.0-rc.7] - 2026-08-28

### Changed

- **Intent capture now always confirms the target workspace with the author.** The intent workflow no
  longer files an intent under the workspace most likely to drive the work by default — on capture it
  always asks which workspace the intent goes under and presents its own recommendation as the prompt
  (e.g. "File this intent under `apps/api`? (my recommendation)"). The intent file is written only
  after the author confirms the workspace in the current turn, so the intent lands in the right review
  inbox and correctly routes the later plan-mode task that consumes an approved intent. This is a
  single-source-of-truth change to `core/skills/intent-workflow/SKILL.md` plus the matching rule in
  `core/governance/intents/AGENTS.md`; all three adapters' `/monorepo-harness-intent` stage files
  already defer to the shared skill, so they inherit the behavior unchanged.

### Upgrade Notes

- **No manual follow-up required.** Prompt/rule change only — no manifest rows, no gate changes, no
  migration. Installed projects pick it up on the normal harness-update path (the intent skill and
  rules ship in the core bundle).

## [0.1.0-rc.6] - 2026-08-28

### Changed

- **Implementation is now gated on an approved plan.** Fixed the gap where a helpful agent, right
  after writing the spec (`1_spec.md`), would jump straight into implementation without an approved
  `2_plan.md`. Every `/monorepo-harness-spec` command now ends by telling the agent to **stop and
  wait** for `/monorepo-harness-plan`, and every `/monorepo-harness-plan` command ends by telling it
  to **stop and wait** for `/monorepo-harness-build` — so implementation never begins before a
  user-approved plan exists, preserving the `intent → spec → plan → memory → verify` SDLC order.
- **Shared skill hardened.** `core/skills/agent-workflow/SKILL.md` Phase 1 and Phase 2 each end with
  an explicit wait/stop step, and its description no longer implies automatic plan-mode-exit
  triggering exists on every agent (it is manual on opencode and codex).
- **Parity across adapters.** The identical STOP text was applied to all three adapters' `-spec`
  and `-plan` stage files (opencode commands, claude-code commands, codex skills) and all three
  READMEs' typical-workflow sections were updated to name the stop/wait points.

### Upgrade Notes

- **No manual follow-up required.** This is a prompt/instruction change only — no manifest rows,
  no gate changes, no migration. Existing installed projects pick it up on the normal harness-update
  path (the `-spec`/`-plan` stage files ship inside the adapter bundle and update on `refresh`).
  Agents that previously skipped the plan will now stop and ask for `/monorepo-harness-plan` first.

## [0.1.0-rc.5] - 2026-08-28

### Added

- **ADR (Architecture Decision Record) workflow, automatically triggered.** A new
  `core/skills/adr-workflow/SKILL.md` fires while the spec (`1_spec.md`) or plan (`2_plan.md`) is
  being written whenever a task makes an architecture-affecting decision — new external dependency
  or service integration, persistent data-model change with cross-workspace ripple, cross-workspace
  API/event contract change, delivery-guarantee change (idempotency/retry/ordering),
  auth/security model change, or any choice between alternatives with material, hard-to-reverse
  consequences. Decisions land as `adr/NNNN-<title>.md` files **inside the task directory**
  (`## Context` / `## Decision` / `## Alternatives considered` / `## Consequences` /
  `## Related prior ADRs`), each referenced from the spec's new `## Architectural decisions` section.
  Tasks with no architecture-affecting decision write `N/A` and are done — the record stays
  conditional, never gated.
- **`core/scripts/task-state.sh check-adr <spec.md>`** — read-only validator (fail-open backcompat:
  a pre-existing spec without the section passes) used by the `agent-workflow` Phase 1 and the PR
  review pass.
- **ADR-compliance pass in review.** `core/skills/pr-review/SKILL.md` and the root `REVIEW.md`
  template (`core/root-REVIEW.md`) now check that every ADR a task's spec references exists with
  `phase: adr` (failing = Important); an architecture-affecting diff with no ADR declared is at most
  a Nit.
- **Spec template integration.** `core/skills/agent-workflow/SKILL.md` gains the
  `## Architectural decisions` section in the `1_spec.md` template, an `adr/` row in its layout
  trees, and Phase 1/2 trigger steps for the new skill.
- **Adapter registration.** The skill ships for all three agents: new `link` rows in
  `adapters/claude-code/manifest.txt` and `adapters/codex/manifest.txt` (auto-registered skill), and
  a new `instructions` entry in `adapters/opencode/opencode.jsonc`. No slash command — triggering is
  automatic (codex auto-registers it in the slash list anyway, same as the other shared skills).
- Docs updated: `PORTABILITY.md` capability matrix + semantic note, `README.md` (feature bullet,
  artifact tree, Scenario 1 ADR example, docs map), the three adapter READMEs, and the installable
  templates (`core/root-AGENTS.md`, `core/governance/artifacts/AGENTS.md`).

### Upgrade Notes

- **New files reach installed projects via the normal update path.** The `adr-workflow` skill
  (bundle, inside `core/`) and the new claude-code/codex `link` rows are applied automatically by
  the harness-update workflow (`install-harness.sh --sync-only` + `install-adapter.sh --refresh`).
- **opencode needs one manual merge.** The new skill reference lives inside `opencode.jsonc`, which
  installs as a `merge` row — the update flow proposes `opencode.jsonc.harness-proposed` but never
  touches your existing file. Add
  `.agents/monorepo-agents-harness/core/skills/adr-workflow/SKILL.md` to the `instructions` array
  (or accept the proposed version); until then opencode just won't auto-load the ADR skill — a soft
  loss, no hard gate (see `changelogs/version-0.1.0-rc.5.md`).
- **Task directories may optionally contain `adr/`.** No migration, nothing renamed: existing tasks
  without the `## Architectural decisions` section are treated as "no ADRs declared" by `check-adr`.

## [0.1.0-rc.4] - 2026-08-27

### Removed

- **Per-adapter harness update commands.** The `/monorepo-harness:update` (claude-code) and
  `/monorepo-harness-update` (opencode, codex) entry points are removed. Updating is now driven by a
  paste-in **"Or update from the repo"** prompt in the project README that points the active agent at
  the (now-versionless) `core/skills/harness-update/SKILL.md` workflow — the same check, consent
  gates, installer re-run, self-healing adapter `--refresh`, AGENTS.md reconciliation, and audit as
  before, just no longer via a registered slash command. The shared skill and
  `core/scripts/harness-update.sh` remain in the bundle.

### Changed

- Adapter install manifests drop the removed update-command rows; the capability matrix
  (`PORTABILITY.md`), the README feature bullets, Scenario 5, the adapter tables, and each adapter's
  README/INSTALL now describe the README-prompt-driven update instead.

### Upgrade Notes

- **No manual follow-up is required.** The removal is manifest-only: an existing installed adapter
  keeps a stale `/monorepo-harness:update` command/skill until you re-run
  `install-adapter.sh <agent> --refresh` (or run the README update prompt, which does this
  automatically). Re-running it is optional — the stale entry point is harmless and still points at
  the valid shared skill — but re-running it matches the new layout. Any consumer using
  `audit-install.sh` against this release will flag a stale update command file as an extra file to
  remove (or re-install), which is expected.

## [0.1.0-rc.3] - 2026-08-27

### Added

- **Per-SDLC-stage slash commands.** The single `/monorepo-harness-build` that wrote spec+plan in
  one step is split into three gated stages, plus a new read-only validator
  `core/scripts/task-state.sh`:
  - `/monorepo-harness-spec <intent.md?>` — writes `1_spec.md`; when an intent path is given it
    refuses (via `check-intent-approved`) unless that intent is `approved`, and copies it as
    `0_intent.md`. Without a path it makes a normal ad-hoc spec.
  - `/monorepo-harness-plan <spec.md>` — writes `2_plan.md`; validates the spec (`check-spec`) and
    asks about plan mode first (proceeding without it if the user declines).
  - `/monorepo-harness-build <2_plan.md>` — runs the implementation gated on the whole chain
    (`check-chain`: spec+plan present; intent approved if the task is intent-seeded), then
    **automatically** writes `3_memory.md` + `4_verify.md` (unless the spec's Test/verification plan
    is `N/A`) and updates the index.
- `task-state.sh` ships inside the bundle automatically (part of the existing `core/` row).
- All three adapters gain the new `-spec`/`-plan` commands and a rewritten `-build` (manifest rows
  added); docs (`PORTABILITY.md`, each adapter `README.md`/`INSTALL.md`, root `README.md`) updated.

### Upgrade Notes

- `/monorepo-harness-build` **no longer writes `1_spec.md`/`2_plan.md`.** If your workflow relied on
  it to create plan/spec artifacts, use `/monorepo-harness-spec` then `/monorepo-harness-plan`
  instead. `-build` now starts implementation (gated) and writes memory/verify on completion.
- The intent-approval requirement is **conditional, not universal**: it is enforced only when a task
  is seeded by an intent (a `0_intent.md` exists). Ad-hoc tasks (no intent) are unaffected — they
  skip the intent gate entirely, preserving the existing lightweight path.
- An existing installed adapter does not get the new commands until you re-run its installer
  (`install-adapter.sh <agent> --refresh`) or upgrade the harness — see
  `changelogs/version-0.1.0-rc.3.md`.

## [0.1.0-rc.2] - 2026-08-27

### Added

- **Root `REVIEW.md` is now installed automatically.** `core/scripts/install-harness.sh` writes the
  review-policy file at the project root from `core/root-REVIEW.md` (provenance marker on line 1,
  `{{PROJECT_NAME}}` resolved), exactly like the existing `AGENTS.md` step. It is no longer a manual
  "copy it yourself" step. `core/scripts/audit-install.sh` now reports a missing or stale
  `REVIEW.md` alongside the existing `AGENTS.md` check.

### Upgrade Notes

- Existing projects that never created a root `REVIEW.md` will get one on their next **full**
  install (a re-run of `install-harness.sh` without `--sync-only`), exactly like `AGENTS.md` — the
  `--sync-only` update path deliberately does not touch root files. A `REVIEW.md` that already exists
  is **never overwritten** — it is left untouched, like `AGENTS.md`. The `{{PROJECT_REVIEW_POLICY}}`
  region is yours to fill in or delete; leaving the defaults in place preserves the current review
  behavior (the skill's built-in defaults match the generated file).

## [0.1.0-rc.1] - 2026-08-27

### Changed

- **Artifact order now matches the AI-native SDLC playbook** (`intent → spec → plan → memory →
  verify`): the per-task files are renamed so the spec is written first. What was `1_plan.md` is now
  `2_plan.md` (the "how") and what was `2_spec.md` is now `1_spec.md` (the "what"). Plan-mode
  approval now produces `1_spec.md` then `2_plan.md` before implementation, matching Design-before-
  Build (`claude.com/blog/the-ai-native-sdlc-playbook`).
- **Propagated the rename everywhere it is read by name:** the `agent-workflow` skill (Phase 1 =
  spec, Phase 2 = plan), `core/scripts/memory-gate.sh`, the task-index format (link target now
  `1_spec.md`; ◆ = `2_plan.md` + `3_memory.md`), the governance rules (`artifacts`, `intents`), the
  root templates (`root-AGENTS.md`, `root-REVIEW.md`, workspace seed), the PR-review skill, and all
  three adapters' build/review commands, the claude-code `verifier` subagent, and the hook messages.
- **Backcompat for legacy task dirs.** `memory-gate.sh` and the review skill accept a pre-rename
  task dir whose spec is still `2_spec.md` when no `1_spec.md` exists, so installed projects with
  in-flight tasks keep passing the gate on upgrade. No forced migration, nothing renamed on disk.

### Upgrade Notes

- New task directories use `1_spec.md` / `2_plan.md`. Existing task dirs are left untouched and keep
  passing the gate via backcompat — you may rename them at leisure; there is no release prompt that
  forces a migration.
- If you grep installed projects for the old `2_spec.md`/`1_plan.md` names you will still match
  legacy dirs — that is expected until they are closed out.

## [0.1.0-rc.0] - 2026-08-27

First release candidate. Versioning starts here.

### Added

- **Plan → spec → memory → verify artifact workflow.** Every non-trivial task produces
  `<workspace>/.agents/artifacts/task_<YYYY_MM_DD>_<slug>/` containing `1_plan.md`, `2_spec.md`,
  `3_memory.md` and `4_verify.md` (the last required unless the spec's verification plan is `N/A`),
  indexed in that workspace's searchable `.agents/artifacts/index.md`.
- **A hard memory-gate.** `core/scripts/memory-gate.sh` scans every workspace and blocks until
  today's task directory is complete — as an agent stop-hook where the agent can block its own stop,
  and as a git `pre-commit` hook / CI step everywhere else. Fail-open on missing dependencies.
- **Manifest-driven install.** What lands in a consumer project is data, not prose:
  `core/install-manifest.txt` (the bundle whitelist) and `adapters/<agent>/manifest.txt` (one row
  per installed file; verbs `copy`, `link`, `merge`, `tmpl`). Executed by
  `core/scripts/install-harness.sh` (Phase 1) and `core/scripts/install-adapter.sh` (Phase 2),
  verified against those same manifests by `core/scripts/audit-install.sh`.
- **Never-destructive install/update.** Nothing is deleted: replaced content is moved to
  `.agents/.harness-trash/<timestamp>_<pid>/`, and purging it is the user's own explicit call via
  `core/scripts/cleanup-harness-trash.sh`. An existing config file is never modified — the adapter's
  version arrives as `<file>.harness-proposed` for a deliberate merge.
- **Root `AGENTS.md` reconciliation.** `core/root-AGENTS.md` is installed as the project's
  `AGENTS.md` with a provenance marker recording the template version, so
  `core/skills/agents-md-merge/SKILL.md` can three-way merge on later upgrades — presented as a
  diff and written only after explicit approval.
- **Consent-gated upgrades.** `core/scripts/harness-update.sh` resolves installed vs. upstream
  version (SemVer precedence, prereleases included); `core/skills/harness-update/SKILL.md` reports
  the diff, asks once, then re-runs the installers and audits the result before claiming success.
- **Adapters for claude-code, opencode and Codex CLI**, under a mandatory-parity rule
  (`PORTABILITY.md`): every harness capability has a live counterpart per agent, or an explicit
  agent-agnostic fallback. Each ships the harness-plumbing commands `/monorepo-harness-build`,
  `-update`, `-ci`, `-review`, `-intent`, plus a `verifier` subagent where the agent supports one.
- **Supporting skills:** `agent-workflow` (artifact templates), `monorepo` (framework-agnostic
  guidance), `ci-integration` (detects the CI provider and wires the gate in), `pr-review` (reviews a
  diff against `REVIEW.md` and the task's own artifacts), `intent-workflow` (stakeholder intent
  capture with an approve/reject gate).
- **Workspace scaffolding.** `core/scripts/scaffold-workspace-agents.sh` seeds every app and package
  with `.agents/{session-log,lessons,todo}.md`, the artifact tree and the intent inbox; it never
  overwrites an existing file and is safe to re-run after adding a workspace.

### Upgrade Notes

- Nothing to upgrade from — this is the first tagged release. Install with `INSTALL.md`.
- While on `-rc.*`, treat the artifact layout and the manifest format as still settling: a breaking
  change may land in a later `rc` without a MAJOR bump.

[Unreleased]: https://github.com/atayahmet/monorepo-agents-harness/compare/v0.3.0-rc.0...HEAD
[0.3.0-rc.0]: https://github.com/atayahmet/monorepo-agents-harness/compare/v0.2.0-rc.7...v0.3.0-rc.0
[0.2.0-rc.7]: https://github.com/atayahmet/monorepo-agents-harness/compare/v0.2.0-rc.6...v0.2.0-rc.7
[0.2.0-rc.6]: https://github.com/atayahmet/monorepo-agents-harness/compare/v0.2.0-rc.5...v0.2.0-rc.6
[0.2.0-rc.5]: https://github.com/atayahmet/monorepo-agents-harness/compare/v0.2.0-rc.4...v0.2.0-rc.5
[0.2.0-rc.4]: https://github.com/atayahmet/monorepo-agents-harness/compare/v0.2.0-rc.3...v0.2.0-rc.4
[0.2.0-rc.3]: https://github.com/atayahmet/monorepo-agents-harness/releases/tag/v0.2.0-rc.3
[0.2.0-rc.2]: https://github.com/atayahmet/monorepo-agents-harness/releases/tag/v0.2.0-rc.2
[0.2.0-rc.1]: https://github.com/atayahmet/monorepo-agents-harness/releases/tag/v0.2.0-rc.1
[0.2.0-rc.0]: https://github.com/atayahmet/monorepo-agents-harness/releases/tag/v0.2.0-rc.0
[0.1.0-rc.8]: https://github.com/atayahmet/monorepo-agents-harness/releases/tag/v0.1.0-rc.8
[0.1.0-rc.7]: https://github.com/atayahmet/monorepo-agents-harness/releases/tag/v0.1.0-rc.7
[0.1.0-rc.6]: https://github.com/atayahmet/monorepo-agents-harness/releases/tag/v0.1.0-rc.6
[0.1.0-rc.5]: https://github.com/atayahmet/monorepo-agents-harness/releases/tag/v0.1.0-rc.5
[0.1.0-rc.4]: https://github.com/atayahmet/monorepo-agents-harness/releases/tag/v0.1.0-rc.4
[0.1.0-rc.3]: https://github.com/atayahmet/monorepo-agents-harness/releases/tag/v0.1.0-rc.3
[0.1.0-rc.2]: https://github.com/atayahmet/monorepo-agents-harness/releases/tag/v0.1.0-rc.2
[0.1.0-rc.1]: https://github.com/atayahmet/monorepo-agents-harness/releases/tag/v0.1.0-rc.1
[0.1.0-rc.0]: https://github.com/atayahmet/monorepo-agents-harness/releases/tag/v0.1.0-rc.0

## 0.4.0-rc.11 (2026-10-03)

- memory-gate.sh and hook-arm-build.sh now enforce/arm build-stage tasks across all dates (not just today), while still excluding finished tasks (closes #23).
- No adapter or manifest changes. Tests cover cross-midnight cases.
