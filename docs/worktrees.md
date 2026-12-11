# Worktrees

`/monorepo-harness-worktree` creates, sets up, lists, removes and prunes git worktrees in **one
place that every adapter shares** (Claude Code, OpenCode, Codex). The command only calls
`core/scripts/worktree.sh`; the script owns the location and every safety rule. Issues #85 and #88.

```bash
bash .agents/monorepo-agents-harness/core/scripts/worktree.sh create feat-login
bash .agents/monorepo-agents-harness/core/scripts/worktree.sh create feat-login --setup  # + the project's setup script
bash .agents/monorepo-agents-harness/core/scripts/worktree.sh setup feat-login          # re-run copy + setup
bash .agents/monorepo-agents-harness/core/scripts/worktree.sh list
bash .agents/monorepo-agents-harness/core/scripts/worktree.sh remove feat-login --delete-branch
bash .agents/monorepo-agents-harness/core/scripts/worktree.sh prune          # dry run
```

The root `AGENTS.md` template has one rule for agents, the Critical Gotcha "Worktrees go through
the harness script". An install writes it into a new `AGENTS.md`. For an existing file, the
`AGENTS.md` merge step of the install or the update offers it, which you can decline. The rule:
when a task needs its own checkout, the agent creates it with `worktree.sh create <slug>`, never
with `git worktree add` inside the repository or in a temp directory, and passes `--setup` only
when you ask for it. A session that needs no worktree does nothing new, and the installer writes no
`.gitignore` line or setting for the feature.

## Where worktrees live

```
~/.harness-worktrees/<repo-id>/<slug>
```

- **One location, always outside the repository.** There is no in-repo mode (see
  [Why not inside the repository](#why-not-inside-the-repository)).
- `<repo-id>` is `<name>-<hash8>`. `<name>` is the repository's directory name; `<hash8>` comes from
  the physical path of the shared git directory (`git rev-parse --git-common-dir`). Every worktree of
  a repository gets the same id, and two clones with the same directory name never collide.
- `<slug>`: letters, digits, `.`, `_` and `-`, starting with a letter or digit, at most 64
  characters. The branch defaults to the slug.
- `HARNESS_WORKTREE_ROOT` moves the root **only** where `$HOME` is not writable or not persistent
  (CI, containers). It must be an absolute path outside the repository. A relative value exits 2; a
  root inside the main checkout or any worktree (also through a symlink) exits 3.
- The harness owns only the worktrees under its root. A worktree an agent tool made itself (Claude
  Code `--worktree`, the Codex app) is `external`: `list --all` shows it, and the harness never
  moves, removes or recreates it. You can move it under the root yourself, once the tool that made
  it no longer uses it (see
  [Adopting a worktree made elsewhere](#adopting-a-worktree-made-elsewhere)).
- Git is the only record. The script keeps no registry file; it reads `git worktree list` every time.

## Subcommands

| Subcommand | What it does |
| --- | --- |
| `path <slug>` | Prints the path. Writes nothing. |
| `create <slug> [--base <ref>] [--branch <name>] [--need <file>]... [--check]` | Adds the worktree and prints its path. A new branch starts from `--base`, else the default branch (`origin/HEAD`, then `main`, then `master`), with no upstream. An existing branch is checked out: a local one, or one a remote has (as a local branch tracking it, by its full ref, so a same-name tag never wins); `--base` with it exits 2. A branch that several remotes have exits 2 unless `checkout.defaultRemote` names one of them, as in git. A branch already checked out in a harness worktree prints that path and changes nothing, so a re-run is safe; one checked out in the main checkout exits 5 (also while a rebase or bisect of it is stopped there), one in an external worktree exits 1, and both say where. `--need <file>` names an input file of a stage: nothing is created (exit 1) unless the start ref, or the existing harness worktree, has it as this checkout does; a file this checkout lacks only has to be there. The reason lists files that are not committed apart from committed ones that are missing or different. Then it copies the files the project lists in `.agents/worktree-copy.txt`; `--setup` also runs the project's `.agents/worktree-setup.sh` (see [After `create`](#after-create)). stderr names the committed agent files that differ from the main checkout's (see [What an unreviewed branch controls](#what-an-unreviewed-branch-controls)). With `--check`, `create` only runs the refusals: it creates, copies and runs nothing. |
| `setup <slug>` | Runs the copy step and the project's setup script again in an existing harness worktree (for example after a failed install) and prints its path. |
| `list [--all]` | A tab-separated table: `kind slug branch state merged last_commit path`. `--all` adds `external` worktrees. |
| `remove <slug> [--delete-branch] [--force]` | Removes one harness worktree after the safety checks below. |
| `prune [--yes]` | Dry run by default: lists the harness worktrees that are clean, merged, have at least one commit since `create` and hold no ignored files outside the junk list, plus the missing ones. A present worktree without a create record (adopted, or made by hand) is kept. `--yes` re-reads the worktree list, checks each one again and removes it. Never deletes a branch. |

stdout carries only the result (a path or a table); notes, refusals and everything the project's
setup script prints go to stderr. The script never fetches or pushes.

The script drops the caller's git repository variables when it starts: every name
`git rev-parse --local-env-vars` lists (`GIT_DIR`, `GIT_WORK_TREE`, `GIT_INDEX_FILE` and so on),
except `GIT_CONFIG_PARAMETERS` and `GIT_CONFIG_COUNT`, which carry `git -c` and CI settings. git sets
such variables for a hook and for a shell alias run in a linked worktree, and they beat `git -C`, so
the script would read and write the caller's checkout instead of the folder it names (issue #104).

Run the script from inside the repository. It works on the repository of the current folder: a
`GIT_DIR` or `git --git-dir` that names another one is ignored. A repository reachable only through
`GIT_DIR` exits 3.

| Exit code | Meaning |
| --- | --- |
| 0 | Done (or nothing to do). |
| 1 | Refused: the script read the state and said no (for example, an input file is not committed). The reason is printed. |
| 2 | Bad call: unknown subcommand or option, invalid slug or branch, `--base` with an existing branch, a branch that several remotes have. |
| 3 | Environment: not inside a git work tree, `HOME` unset, root not writable, root inside the repository. Fix the setup; `--force` never helps here. |
| 4 | The worktree exists, but the copy or setup step failed (`create`, `setup`). stdout still prints the path; stderr says what failed. Fix the cause and run `setup <slug>`. |
| 5 | The branch is checked out in the main checkout, so it gets no worktree. Nothing is created. |

`list` columns:
- `state`: `clean`, `dirty` (uncommitted or untracked files) or `missing` (the directory is gone but
  git still has the record).
- `merged`: `merged`, `unmerged` or `unknown` (no base resolves), by the rule below.

## After `create`

Your session stays where it is. Move the work into the printed path (see
[Move work into the worktree](#move-work-into-the-worktree); Claude Code can do that for you after one
yes), and run the task's stages there (see
[Gates and other checkouts](#gates-and-other-checkouts)). When `create` says agent files differ,
review them first (see [What an unreviewed branch controls](#what-an-unreviewed-branch-controls)).
`create` also says this on stderr, as one line, so an agent that runs the script alone learns it (see
[The note on `create`](#the-note-on-create)).

Git checks out **tracked files only**. Ignored files are not copied by git: `node_modules`, `.env`,
build output and the `.turbo` cache are not in the new worktree. Two optional files let the project
fill that gap (issue #88). Both belong to the project: the harness reads them and never writes them.
Without them, `create` copies only each workspace's session log (see
[Per-workspace state](#per-workspace-state)).

| File | What it does | When it runs |
| --- | --- | --- |
| `.agents/worktree-copy.txt` | Copies files from the main checkout into the new worktree. Runs no code. | On every `create`, and on `setup <slug>` |
| `.agents/worktree-setup.sh` | An executable the project writes, e.g. `pnpm install`. Runs code. | Only on `create --setup` or `setup <slug>` |

Both are read from the **main checkout** (the first entry of `git worktree list`; for a bare
repository see below), whatever branch the new worktree is on. The new
worktree's own copy is never read or run: a `create` you run from a checkout you trust uses the main
checkout's files, not the new branch's. That rule is about these files, not about the script you call
(see [What an unreviewed branch controls](#what-an-unreviewed-branch-controls)). The setup script still
runs in that branch's checkout, though: an install there runs the branch's own lifecycle scripts
(`postinstall` and the like). Use `--setup` only on branches you trust.
When the worktree's copy differs, stderr says the main checkout's copy is used. Commit
both files so every clone has them. (The script still reads them only from the main checkout.)

**In a bare repository.** A bare repository has no main checkout, so the checkout you run the script
in stands in: your own checkout, a worktree you added yourself outside the harness root. A harness
worktree never stands in, because it can hold a branch nobody reviewed: in a harness worktree neither
file is read (issue #95). The copy of the script in that worktree need not keep this rule (see
[What an unreviewed branch controls](#what-an-unreviewed-branch-controls)). "Harness worktree" means one directly under the current harness root: one
made under another `HARNESS_WORKTREE_ROOT` reads as your own checkout. Run from a harness worktree:

- `create` makes the worktree, copies nothing and says why, and says the agent files were not
  compared;
- `create --setup` and `setup <slug>` exit 1: nothing is created, copied or run.

Run these commands from your own checkout instead. If you have none, add one with
`git worktree add <path> <branch>`, with `<path>` outside the harness root and a branch you trust.
That step is yours, not an agent's.

### `.agents/worktree-copy.txt`

```
# .agents/worktree-copy.txt
.env
apps/*/.env.local
```

- One repo-relative path or glob per line; `#` comments and blank lines are skipped. Globs are shell
  globs from the main checkout: `*` does not cross `/` and does not match a leading `.`, and there
  is no `**`.
- An absolute entry, an entry with a `..` component and one that names `.git` (in any letter case:
  `.GIT` is the same folder on a case-insensitive disk) stop `create` with exit 1, before anything
  is created.
- Each match is copied to the same path with `cp -p`, so an `.env` with mode `600` stays `600`.
  Only **ignored regular files** are copied. These are refused and reported:
  - a symlink or a directory;
  - a source that resolves outside the main checkout;
  - a path through a symlinked folder in the worktree (the copy never writes through a symlink);
  - a path git does not ignore in the new worktree (`git check-ignore`), because `git add -A` could
    commit the copy there.
- An existing file in the worktree is never overwritten. An identical one is fine; a different one,
  or one that is not a regular file, is `kept`. A missing source or an empty glob is only a note.

### `.agents/worktree-setup.sh`

```sh
#!/bin/sh
# .agents/worktree-setup.sh
set -e
pnpm install --frozen-lockfile
```

- It runs only on `create --setup` or `setup <slug>`. The script never asks; the flag is the
  consent. `create --setup` exits 1 before anything is created when the main checkout has no
  executable `.agents/worktree-setup.sh`.
- It runs after the copy step, in the new worktree, by its own shebang (any language), with stdin
  from `/dev/null`. Everything it prints goes to stderr, so stdout still carries one path.
- Environment: yours (with `LC_ALL` and `GIT_OPTIONAL_LOCKS` as you had them), without git's
  repository variables (see [Subcommands](#subcommands)), so a git command in it answers for the new
  worktree. Added: `HARNESS_WORKTREE_MAIN` (the main checkout), `HARNESS_WORKTREE_PATH` (the new
  worktree) and `HARNESS_WORKTREE_BRANCH` (its branch; empty when detached).
- A non-zero exit is reported as `setup: .agents/worktree-setup.sh exited <code>`.

Without a setup script, run the project's own install in the new worktree, e.g. `pnpm install`.
pnpm hard-links packages from its store when the store and `~/.harness-worktrees` are on the same
volume, so this is fast. npm and yarn classic do a full install. Without a copy list, bring over any
`.env` by hand.

### When a step fails

The worktree exists either way. A refused or failed copy, or a failing setup script, makes `create`
and `setup` exit **4**: stdout still prints the path, and stderr names what failed. Fix the cause
and run `setup <slug>`, which runs both steps again in the existing worktree. A re-run of `create`
prints the path and changes nothing; it never runs either step.

### In an agent session

`/monorepo-harness-worktree` passes `--setup`, or runs `setup <slug>`, only when you typed it in
that turn; otherwise it shows you the command. A long install can hit the agent's command timeout or
its sandbox (Codex blocks writes outside the workspace by default), so a terminal is the better
place: `bash .agents/monorepo-agents-harness/core/scripts/worktree.sh setup <slug>`.

### Move work into the worktree

To work in the worktree, move there. The harness writes no adapter setting that would open the
worktree to a session elsewhere (no extra directory, writable root or external directory). The move
is your decision (issues #99 and #125). On Codex and OpenCode you also perform it: the agent shows the
command and never runs it. Claude Code [may move itself](#one-yes-on-claude-code) after you say yes.

| Agent | What you do | Session |
| --- | --- | --- |
| Claude Code | Type `/cd <path>` | the conversation continues |
| Codex | Exit, run `codex resume --all -C "<path>"`, pick the session | the conversation continues |
| OpenCode | Run `opencode "<path>"` | a new session |

- `<path>` is the path `create` printed, also `worktree.sh path <slug>`. A new session started in it
  works on every adapter too.
- Claude Code: `/cd` needs Claude Code 2.1.246 or later to apply the new folder's configuration at
  once. After the move the stop gate blocks for the worktree's unfinished task.
- Codex: `-C` sets the folder the session works in. Without `--all` the picker lists only the
  sessions of that folder, so the one you started in another checkout is missing.
- Unattended runs: with no developer to type the command or approve the move, the agent stops after
  `create`, hands off the path and the command, and runs no stage from the main checkout. The stop gate
  only warns about another checkout, so a run that goes on there would edit the worktree without the
  block.
- A moved session runs the branch's configuration. Review the branch first (see
  [What an unreviewed branch controls](#what-an-unreviewed-branch-controls)).
- A moved session also takes the conversation with it. The branch's instructions act on it, and the
  branch's hooks get the path of the session record. A new session starts without it, so prefer one
  when the conversation holds something the branch should not get.
- Claude Code: after `/cd` the harness hooks still run the scripts of the checkout the session started
  in (`CLAUDE_PROJECT_DIR` does not change), on the worktree's task folders. A branch that changes
  those scripts is not checked by its own copy. Start a new session in the worktree for that.

#### One yes on Claude Code

When a stage command needs a worktree, the agent first runs `create ... --check` with a `--need` for
each of the stage's input files (below). Then it
asks one question, as a choice list, before the stage writes anything: create the worktree, move this session into it and
continue the stage? After a yes it runs `create`,
calls `EnterWorktree` with the printed path, and starts the stage again from its first step. Nothing is
written in the main checkout, and you do not run the command a second time. The yes covers that one
stage; each stage still stops where it did.

- **Input files are checked before anything is created.** A worktree holds what is committed at the
  ref it starts from: the branch when it exists, else `--base`, else the default branch, not the branch
  you are on. When an intent, spec or plan the stage reads is missing there or differs from your copy,
  `create` exits 1, creates nothing and names the files: the ones not committed apart from the
  committed ones. Commit them on that ref, or name a ref that has them.
- **The task branch is in the main checkout.** Git cannot give it a second checkout, so `--check` exits 5
  and the agent does not offer a worktree. It asks once, as a choice list, whether to continue the stage in the main
  checkout. After a yes it stays on that branch and does not switch to the default branch.
- After a no, the agent creates and writes nothing, and asks how you want to go on.
- Claude Code shows its own permission prompt for this move, because the path is outside
  `.claude/worktrees/`. An allow rule did not skip it, and a run with nobody to answer is refused.
- The agent does not move on that first yes when the branch already existed, or `create` says agent
  files differ, or that it did not or could not compare them. It asks again after you review the
  branch. No note does not mean the branch is safe (see
  [What an unreviewed branch controls](#what-an-unreviewed-branch-controls)).
- When `create` exits 1, 2 or 3, the agent reports the reason and stops. On exit 4 it shows the path
  and the reasons and does not move.
- It shows the command above instead when the tool is missing or refuses, or the run is unattended. By
  the tool's own description, it refuses a session that is already in another worktree.
- The move keeps the conversation, and the stop gate then blocks for the worktree's unfinished task.
  As after `/cd`, the harness hooks still run the starting checkout's scripts. The instructions already
  in the context stay those of the starting checkout, so the agent reads the worktree's `AGENTS.md`
  files itself.
- Claude Code then treats the session as isolated in the worktree: it refused a git command that
  pointed at the main checkout with `git -C`.
- To go back, ask the agent to leave the worktree (`ExitWorktree` with `keep`). Remove a harness
  worktree only with `worktree.sh remove`.

Checked on Claude Code 2.1.337 (2026-12-07). The tool is Claude Code's own; the harness only names it.

### Secrets

Copied files (an `.env`, a key) live under `~/.harness-worktrees/<repo-id>/<slug>`: outside the
repository, under your user, with the source's mode. `remove` deletes an unchanged copy with the
worktree; the main checkout keeps the original (see [Removal safety](#removal-safety)).

The junk list, `.agents/worktree-junk.txt` (see [Junk list](#junk-list)), is read from the main
checkout too.

## What an unreviewed branch controls

The rules for the copy list, the setup script and the junk list choose which project files
`worktree.sh` reads, not which copy of the script runs. A bundle that is tracked in git is checked
out with the branch, and so are the agent settings, hook configuration, plugins, commands, skills and
instruction files. Inside a worktree of a branch nobody reviewed, the branch's copies are in use
(issue #102).

Read from the main checkout (in a bare repository, your own checkout), whatever the branch holds, as
long as the `worktree.sh` you run comes from a checkout you trust:

- the copy list and the setup script of `create` and `setup`;
- the junk list of `remove` and `prune`.

The pre-commit hook the installer wires also stays with the main checkout (issue #103). It is a
symlink to that checkout's `memory-gate.sh`. The gate follows the link and loads `harness-common.sh`,
`task-state.sh` and `detect-monorepo-framework.sh` from that same bundle, so the hook runs none of the
branch's bundle scripts. It reads the task folders, the workspace list and `knowledge/` from the
checkout being committed. A branch that upgrades the bundle therefore has its commits checked by the
main checkout's bundle.

That holds for the symlinked hook only. These still run the branch's code at commit time:

- a copy of `memory-gate.sh` in `.git/hooks`: it uses the committing checkout's bundle;
- a hook you wrote that calls the gate by a relative path, such as
  `bash .agents/monorepo-agents-harness/core/scripts/memory-gate.sh`. Where the repository has a main
  checkout, call that checkout's gate instead:

  ```bash
  bash "$(git rev-parse --git-common-dir)/../.agents/monorepo-agents-harness/core/scripts/memory-gate.sh"
  ```

- tracked git hooks in a `core.hooksPath` folder, and anything else your hooks run from the checkout.

Taken from the checkout you work in, so the branch controls them:

- `worktree.sh` itself. `/monorepo-harness-worktree` and the commands in these docs call
  `.agents/monorepo-agents-harness/...` in the current checkout, and that copy can drop any rule
  above;
- the other bundle scripts, the Claude Code and Codex hooks that call them there, and a CI step
  that runs them (a Claude Code session moved there with `/cd` is the exception: its hooks call the
  starting checkout's scripts);
- agent settings, hook configuration, plugins, commands, skills, MCP server configuration and
  instruction files.

Review the branch, its bundle and its agent configuration before you run a command, a commit or an
agent session in its worktree, and before moving a session into it (see
[Move work into the worktree](#move-work-into-the-worktree)). Review from a checkout you trust, for
example with `git diff main...<branch>` in the main checkout. Do not count on a trust prompt: Claude
Code and Codex store folder trust under the main repository (see
[Per-adapter notes](#per-adapter-notes)).

### The note on `create`

`create` ends with one stderr line, `your session stays where it is`: it says to move the session into
the printed path, run the task's stages there, and look in "Move work into the worktree" for the
commands. It is printed for a new worktree and on a re-run. stdout is still the path alone.

`create` compares what is committed (`HEAD`) in the main checkout and in the worktree. When some
agent files differ, stderr says `agent files differ` and lists them. It does so for a new worktree
and on a re-run, and ignores letter case. The paths:

- `.agents/monorepo-agents-harness`, `.agents/skills` and `.agents/rules`, and `.agents` itself when
  it is a file, a symlink or a submodule;
- `.codex`, `.opencode`, `.mcp.json`, `opencode.json` and `opencode.jsonc` at the repository root;
- `AGENTS.md`, `AGENTS.override.md`, `CLAUDE.md`, `CLAUDE.local.md` and `.claude` at any depth;
- any other differing path with a character a disk may read as ASCII or ignore: `ß`, `ſ`, the Kelvin
  sign, a ligature such as `ﬆ`, or an invisible character. A branch can add such a name beside a
  listed file and have the checkout write over it. git prints these names with escapes (`\305\277`
  is `ſ`).

At most 20 paths are listed, then how many more and a `git diff` command that shows every differing
file. It says `could not compare` when git cannot answer (for example, the main checkout is on a
branch with no commit), and `not compared` in a harness worktree of a bare repository. stdout and the
exit code do not change: the note is advice, and `create` never refuses because of a difference. A
branch behind a harness upgrade lists many bundle files, because its older copy is what runs there.

No note does not mean the branch is safe:

- only the paths above are compared: package scripts and their lifecycle hooks, tracked git hooks and
  `core.hooksPath` folders, build and tool configuration, and nested `.codex`, `.opencode` or
  `.agents/skills` folders are not;
- files that the listed ones call or import are not compared: a script that a hook or an MCP server
  runs, a file that `AGENTS.md` or `CLAUDE.md` imports, the instruction files `opencode.json` names;
- with `--setup`, the setup script has already run the branch's code when the note appears;
- a symlink is compared as a link, not by what it points to;
- files that are not committed, in either checkout, are not compared;
- the note comes from the script you run, and a branch's own copy can drop it. It means something
  only when you run `create` from a checkout you trust.

## Per-workspace state

Each workspace keeps three agent files in its `.agents/` folder (issue #90). They differ in what a
new worktree needs and what `remove` may discard:

| File | Kept in git | In a new worktree | On `remove` and `prune` |
| --- | --- | --- | --- |
| `lessons.md` | Yes. The installer adds `**/.agents/lessons.md merge=union` to `.gitattributes`, so two branches that each add a lesson merge without a conflict. | Arrives with the checkout. | Committed lessons travel with the branch. Uncommitted ones block removal, like any other change. |
| `session-log.md` | No. The installer adds an ignore line to `.gitignore`. | Copied from the main checkout by `create` and `setup`, when the worktree has none. | Junk at its `.agents/` path: discarded with the worktree. |
| `todo.md` | No. The installer adds an ignore line to `.gitignore`. | Not copied. The task writes its own plan. | Junk at its `.agents/` path: discarded with the worktree. |

Why lessons are the only tracked file: they are the one durable file, and the template makes them
append-only. The session log changes at every session. As a blocker it would make almost every
worktree refuse `remove`, and its outcomes are in the branch's commits and the task folder.

Notes:
- A session log is copied from the main checkout only when the worktree has none, and only when git
  ignores it there. Otherwise stderr names the file ("copy: not copied ... not ignored in the new
  worktree") and nothing is copied.
- A session log that git already tracks stays tracked, and `create` keeps it as it is. An ignore line
  does not untrack a file.
- An ignore line takes effect in a new worktree only once it is committed: `create` checks out the
  committed `.gitignore`. Until then the seed is refused and named on stderr.
- The installer only adds lines to `.gitignore` and `.gitattributes`. A project that ignores
  `lessons.md` keeps that rule. Remove the rule yourself, then `git add` the file.
  `audit-install.sh` warns about each ignored workspace `lessons.md` until you do; the warning is not a gap.

## Merged rule

The base is `branch.<branch>.harnessBase` (recorded by `create`; git deletes it with the branch),
else the default branch. `create` records the branch the base names: `--base HEAD` records the
branch HEAD is on, `--base origin/main` records `refs/remotes/origin/main`, and a tag or a commit
records nothing. A branch name means the branch (`refs/heads/<name>`, then `origin/<name>`), never a
same-name tag, which git itself would pick first. A recorded base that no longer exists (a stacked
branch whose base was merged and deleted) falls back to the default branch. A branch is never
measured against itself: a worktree on the default branch is its own base and reads `unknown`. A
branch is **merged** when its tip is an ancestor of `<base>` or
`origin/<base>`, or when `git cherry` finds every commit there by patch-id. That covers merge
commits, rebase-merges and one-commit squashes. A squash of several commits reads `unmerged`. A branch
with a merge commit of its own is merged only when its tip is an ancestor: `git cherry` skips merge
commits, so a change made inside a merge (a conflict resolution) would otherwise be missed. When the
script is unsure, the answer is "not merged".

The check uses local refs only. A branch merged on the host still reads `unmerged` until you run
`git fetch`.

## Removal safety

`remove` never skips these:
- The slug must name a worktree under this repository's root directory. An `external` worktree is
  never touched.
- The current directory must not be inside the worktree.
- The worktree must not be locked (`git worktree unlock` is your call).

`--force` skips these, after it prints what is lost:
- Uncommitted or untracked files.
- Ignored files outside the junk list (an `.env`, a key file). An ignored regular file that is
  **byte-identical** to the main checkout's file at the same path does not count: the main checkout
  still has it (a copied `.env`, also one copied by hand). An edited copy, a symlink, a directory
  and a copy whose main-checkout file is gone still count. `prune` uses the same rule.
- Commits not merged into the base. The branch keeps them; only a detached worktree loses them.

`--delete-branch` deletes the branch only when it is merged by the rule above. An unmerged branch is
never deleted, with or without `--force`: stderr says `kept branch <name> (unmerged)`. The script
never deletes the default branch, merged or not.

A rebase, merge, cherry-pick, revert or bisect in progress stops `remove` (`--force` skips it) and
keeps the worktree out of `prune`. A rebase stopped at `break` and a bisect leave the tree clean, and
the rebase leaves it detached, so the script reads git's state files to see them.

The checks read untracked and ignored files even when `status.showUntrackedFiles=no` is set, and a
`git status` that fails stops `remove` instead of reading as "nothing there".

`prune` also keeps a worktree whose branch has no commit since `create` (its tip is still
`branch.<branch>.harnessStart`, recorded by `create`): another agent session may still be working
there. A worktree with no create record (no `harnessStart` on its branch, or detached: adopted with
`git worktree move`, or made by hand) is kept for the same reason, since nothing shows that its
work is finished. `remove <slug>` removes either one when you mean it.

A missing worktree (directory deleted by hand) is removed by its own path. `prune` never runs a global
`git worktree prune`, because that would also drop the records of `external` worktrees. The script
reads an `external` worktree only for `list --all`, and runs every `git status` with
`GIT_OPTIONAL_LOCKS=0`, so it never takes another session's `index.lock`.

### Junk list

Ignored files that can be rebuilt, or that are per-checkout scratch (see
[Per-workspace state](#per-workspace-state)), so `remove` may lose them:

`node_modules dist build out .turbo .next .nuxt .svelte-kit .output .vercel .cache .parcel-cache
coverage .nyc_output target __pycache__ .pytest_cache .mypy_cache .ruff_cache .venv .gradle
.eslintcache .DS_Store *.tsbuildinfo *.pyc *.log .index.sqlite*`

`session-log.md` and `todo.md` are junk only at `.agents/session-log.md` and `.agents/todo.md`, in a
workspace's own `.agents/` folder or at the root. A project's own file with either name, such as
`docs/todo.md`, is never junk: `remove` keeps the worktree and names it.

An entry matches the name of the ignored file or folder itself; `*`, `?` and `[` work as globs. A
folder above it never counts: an ignored `build/signing.p12` inside a tracked `build/` folder stops
`remove`. When `.gitignore` ignores only the files inside a folder (`dist/*`), git reports each file,
so ignore the folder itself (`dist/`) to make it junk. `.index.sqlite*` is the harness's own
knowledge-base cache. A project adds entries in `.agents/worktree-junk.txt` (one name or glob per
line, `#` comments). The file can only add entries, and the harness never writes it.

```
# .agents/worktree-junk.txt
.terraform
*.pem.cache
```

`remove` and `prune` read it from the main checkout, like the copy list and the setup script. A
worktree's own copy is never used: a branch that adds `.env` to its copy does not make `remove`, run
from a checkout you trust, delete an `.env` without `--force`. When you run the script from a
worktree whose own copy differs, stderr says the main checkout's list is used. To change the list,
edit the main checkout's file. (What a branch's own copy of the script can do:
[What an unreviewed branch controls](#what-an-unreviewed-branch-controls).)

A bare repository has no main checkout, so the current checkout stands in, except in a harness
worktree, where only the default list applies: that is where `create --branch` puts a branch you
may not have reviewed. stderr says so. Run `remove` and `prune` from your own checkout to use the
project's list.

## Adopting a worktree made elsewhere

A worktree an agent made with `git worktree add` (inside the repository, in a temp directory, next
to the clone) is `external`: `prune` never sees it, and the harness never moves it. To bring one
under the root, move it yourself in a terminal. Close every agent session working in it first: the
move changes its path.

```bash
wt=.agents/monorepo-agents-harness/core/scripts/worktree.sh
bash "$wt" list --all       # find the external worktrees
dest="$(bash "$wt" path <slug>)"; mkdir -p "${dest%/*}"
git worktree move <old-path> "$dest"
bash "$wt" setup <slug>     # the copy list and setup script: only on a branch you trust
```

- `path` writes nothing, so create the parent folder first: without it `git worktree move` fails
  with "No such file or directory".
- Pick the slug the way the root `AGENTS.md` rule does: the task's tracker key, else the task slug.
  The branch stays as it is. From then on `list` shows the worktree as `harness`.
- The move keeps everything in the folder: uncommitted changes, untracked and ignored files (an
  edited `.env`, `node_modules`). `setup <slug>` never overwrites a file that is already there. It
  runs the project's setup script (an install) in that branch, so run it only on a branch you trust:
  an agent may have made the worktree for a branch nobody reviewed.
- An adopted worktree has no create record, so `prune` keeps it ("no create record"), even when it
  is clean and merged. Remove it with `remove <slug> [--delete-branch]`; all of `remove`'s checks
  apply. To clean up a finished external worktree with those checks, adopt it, then remove it.
- Git refuses to move a locked worktree (`git worktree unlock <old-path>` is your call) and one that
  contains submodules.
- Git moves the folder with a rename, so a move to another disk can fail. In that case, and for a
  worktree with submodules, re-create the worktree instead:
  1. In the old worktree, commit the work, or stash it with `git stash -u` (a plain `git stash`
     leaves untracked files behind).
  2. Copy any ignored file you still need: `git worktree remove` deletes an ignored `.env` without a
     warning.
  3. Run `git worktree remove <old-path>`. Git refuses that for a worktree with submodules too; use
     `git worktree remove --force <old-path>`, which also deletes uncommitted and untracked files,
     so run `git status` there first.
  4. Run `bash "$wt" create <slug> --branch <branch>`. If you stashed, run `git stash pop` in the
     new worktree: the stash is shared by every worktree of the repository.
- A worktree whose folder is gone (a cleaned temp directory) is only a record and cannot be moved:
  `list --all` shows it as `missing`. `git worktree prune` drops it, together with every other
  record whose folder is gone (`git worktree prune -n -v` shows them first). Its branch stays.

## Gates and other checkouts

Each gate blocks for one checkout only. The stop gate blocks for the checkout of the session's working
directory. The commit gate blocks for the checkout being committed, wherever the session is. A session
can still edit another checkout of the same repository (Claude Code `--add-dir` or `/add-dir`, Codex
`--add-dir`). Then (issue #91):

- **Arming.** Claude Code's write hook arms the plan in the checkout that holds the file, when that is a
  checkout of the same repository (`git worktree list`). An unrelated repository or a submodule counts as
  before. The other arming rules do not change: only today's or yesterday's plan, one build per
  workspace.
- **Another checkout is a warning.** The stop gate and the commit gate name each build-stage task in
  another checkout that is missing `3_memory.md` or a required `4_verify.md`. The warning never blocks,
  because another session may own that checkout. A task your checkout has already recorded is not
  repeated. The stop hook shows the warning as a `systemMessage`; the retry after a block
  (`stop_hook_active`) stays silent. `git commit` and CI print it on stderr.
- **The block stays with the work.** `git commit` in that worktree blocks as usual (the shared
  pre-commit hook runs there), and so does the stop gate of a Claude Code session whose working
  directory is that worktree.

So run the spec, plan and build stages from a session inside the worktree (see
[Move work into the worktree](#move-work-into-the-worktree)). A main-checkout session with
`--add-dir` can edit the worktree and still end with only a warning.

Codex and OpenCode have no write hook, so the build is armed by `task-state.sh mark-build` there.
OpenCode has no stop hook, so only the commit gate speaks. Codex's `Stop` hook shows the warning only
when its command in your `.codex/hooks.json` passes `systemMessage` through: compare it with the bundle's
`.agents/monorepo-agents-harness/adapters/codex/.codex/hooks.json` (an upgrade never rewrites your file).

## Per-adapter notes

Checked on Claude Code 2.1.332, Codex 0.149.0 and OpenCode 2.1.4 (2026-11-26). Later versions may
change these rules. On 2026-11-28 the moves were run on Claude Code and Codex. OpenCode was not run:
its move comes from `--help`, and its permission rule from the OpenCode documentation.

- **A new session started in the worktree needs no setup** on any adapter. Claude Code and Codex
  store trust under the main repository, so after you trust it once, no worktree asks again.
- **Claude Code**: the trust prompt defaults to "No, exit" when the folder declares hooks; choose
  "Yes". To edit a worktree while the session stays in the main checkout, name that one worktree, not
  the whole root: `claude --add-dir <path>`, `/add-dir`, or `permissions.additionalDirectories` in
  your own `.claude/settings.local.json`. Such a session only gets a warning for the worktree's
  unfinished task (see [Gates and other checkouts](#gates-and-other-checkouts)).
- **Codex**: the default sandbox blocks writes to `.git` in every checkout, the main one too, so
  `git commit` needs `--add-dir "$(git rev-parse --git-common-dir)"` or an approved escalation. The
  harness hooks need one review ("Trust all") in the main checkout; after that they run in every
  worktree. To edit a worktree while the session stays in the main checkout, add
  `--add-dir <path>`, or list that path in `sandbox_workspace_write.writable_roots`.
- **OpenCode**: no trust step. OpenCode 2 allows external directories by default, so nothing needs to
  be added. If your configuration denies them, allow the one worktree with a rule in `permissions`:
  `{ "action": "external_directory", "resource": "<path>/*", "effect": "allow" }` (older OpenCode:
  the `permission.external_directory` key). OpenCode takes the last matching rule, so put it after
  the rule that denies.
- Git hooks live in the shared git directory, so a commit in any worktree starts the main checkout's
  `memory-gate.sh` through the pre-commit hook. That script loads its helper scripts from the main
  checkout's bundle too (see
  [What an unreviewed branch controls](#what-an-unreviewed-branch-controls)).
- The bundle reaches a worktree only through git. When `.agents/monorepo-agents-harness/` is not
  tracked, `create` warns: hooks and `/monorepo-harness-*` commands cannot run in that worktree until
  the bundle is committed or installed there.
- Cross-adapter use works: a worktree committed to with one adapter opens and commits with another.

The harness never changes these settings, and moving a session needs none of them (see
[Move work into the worktree](#move-work-into-the-worktree)).

## Why not inside the repository

A root such as `<repo>/.worktrees` was tested and rejected:

- OpenCode reads `AGENTS.md` from every parent directory, so a session in the worktree would also
  load the **main checkout's** `AGENTS.md`, possibly from another branch.
- Upward lookups by other tools reach the main checkout. Node, for example, would resolve a missing
  package from `<repo>/node_modules`, so a worktree without its own install could run against the
  main checkout's dependencies.
- It needs a `.gitignore` line in every project. Without it, `git add -A` records the worktree as an
  embedded repository.
- Tools that do not read `.gitignore` (some linters, Docker build contexts, IDE indexers, watchers)
  would see one more copy of the repository per worktree.
- The worktrees would be deleted with the clone, and by `git clean -ffdx`.

That is why the script exits 3 for any root inside the repository.
