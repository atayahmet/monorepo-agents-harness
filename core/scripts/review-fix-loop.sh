#!/usr/bin/env bash
# review-fix-loop — the deterministic checks behind `--auto-fix` on `/monorepo-harness-review`
# (issue #77) and `/monorepo-harness-security-review` (issue #124). Agent-agnostic.
#
# The review-fix loop itself (review → fix findings → verify → commit locally → review again) is
# described once in core/skills/pr-review/review-fix-loop.md. The decisions that must not depend on
# the model live here, so every adapter reaches the same answer and a test can assert it — the same
# split as build-review-tier.sh (issue #41).
#
# Subcommands (run from inside the project's git work tree):
#   preflight [--max-rounds <n>]  — refuse to start on a dirty working tree (tracked changes, staged
#                                   changes or untracked files). <n> is an integer from 1 to 5
#                                   (default 2). On success prints `base: <sha>` and `max-rounds: <n>`.
#   check-fix <base-ref>          — run before each fix commit. Lists the files added since
#                                   <base-ref> (committed, staged or untracked) and refuses when one of
#                                   them is not a test file: a new non-test file means "stop and ask".
#                                   Test files: *.test.*, *.spec.*, *_test.*, test_*, or any path
#                                   under tests/, test/ or __tests__/.
#   security-due <from-ref>       — line 1 is exactly `yes` or `no`: whether <from-ref>..HEAD touched a
#                                   security-sensitive path, so the security pass must run on the
#                                   next review even if it is not the closing pass. The rest explains.
#   decision-due <round-start>    — run after each fix of a security finding. Refuses when a change
#                                   since <round-start> (committed, staged, unstaged, untracked,
#                                   deleted or renamed) touches a lockfile, a dependency manifest, a
#                                   migration or schema file, an env file, or a deployment or CI file.
#                                   Such a fix needs the developer's decision. Test files do not
#                                   count, except env and deployment files used by a test setup.
#
# The script never commits, pushes or edits anything.
#
# Exit codes: 0 = pass / decided, 1 = refused (preflight, check-fix, decision-due), 2 = usage error.
set -uo pipefail

DEFAULT_ROUNDS=2
MAX_ROUNDS_CAP=5

usage() { sed -n '2,/^set -uo/p' "$0" | sed '$d'; }
die_usage() { echo "review-fix-loop: $*" >&2; exit 2; }

in_work_tree() {
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    || die_usage "not inside a git work tree"
}

# resolve_ref <ref> - print the commit sha, or fail as a usage error.
resolve_ref() {
  [ -n "${1:-}" ] || die_usage "$CMD needs a git ref (usage: review-fix-loop.sh $CMD <ref>)"
  git rev-parse --verify -q "$1^{commit}" 2>/dev/null \
    || die_usage "not a commit: $1"
}

# is_test_file <path> - true for the common test-file layouts.
is_test_file() {
  local p="$1" b
  b="${p##*/}"
  case "/$p" in */tests/*|*/test/*|*/__tests__/*) return 0 ;; esac
  case "$b" in *.test.*|*.spec.*|*_test.*|test_*) return 0 ;; esac
  return 1
}

# sensitive_reason <path> - print why a path is security-sensitive, or nothing.
sensitive_reason() {
  local p="$1" b lower
  b="${p##*/}"
  case "$b" in
    .env|.env.*) echo "env file"; return ;;
    package-lock.json|npm-shrinkwrap.json|pnpm-lock.yaml|yarn.lock|bun.lockb|bun.lock)
      echo "lockfile"; return ;;
  esac
  lower="$(printf '%s' "$p" | tr '[:upper:]' '[:lower:]')"
  if printf '%s' "$lower" \
    | grep -Eq '(auth|security|secret|crypto|token|session|permission|acl|oauth|jwt|password|credential|webhook)'; then
    echo "security keyword in path"
  fi
}

# decision_reason <path> - print why a fix to this path needs a decision, or nothing.
# The order matters: a `test` folder or name can mean the test environment, so env and deployment
# files are matched before test files are skipped.
decision_reason() {
  local p b
  p="/$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  b="${p##*/}"
  case "$b" in
    .env|.env.*|*.env|.envrc) echo "env file"; return ;;
    dockerfile|dockerfile.*|*.dockerfile|docker-compose*.yml|docker-compose*.yaml|compose.yml|\
    compose.yaml|compose.*.yml|compose.*.yaml|.gitlab-ci.yml|bitbucket-pipelines.yml|jenkinsfile|\
    azure-pipelines.yml|*.tf|*.tfvars|vercel.json|netlify.toml|wrangler.toml|fly.toml|\
    serverless.yml|procfile|render.yaml|app.yaml) echo "deployment or CI file"; return ;;
  esac
  # Inside a deployment folder only test code is free; a folder named `test` is an environment.
  case "$p" in
    */.github/workflows/*|*/.github/actions/*|*/.circleci/*|*/k8s/*|*/kubernetes/*|*/helm/*|\
    */deploy/*)
      case "$p" in */tests/*|*/__tests__/*) return ;; esac
      case "$b" in *.test.*|*.spec.*|*_test.*|test_*) return ;; esac
      echo "deployment or CI file"; return ;;
  esac
  is_test_file "$1" && return
  case "$b" in
    package-lock.json|npm-shrinkwrap.json|pnpm-lock.yaml|yarn.lock|bun.lockb|bun.lock|go.sum|\
    cargo.lock|gemfile.lock|composer.lock|poetry.lock|uv.lock|pipfile.lock|podfile.lock|\
    pubspec.lock|packages.lock.json|mix.lock) echo "lockfile"; return ;;
    package.json|pnpm-workspace.yaml|.npmrc|requirements*.txt|pyproject.toml|setup.py|setup.cfg|\
    pipfile|go.mod|cargo.toml|gemfile|*.gemspec|composer.json|pom.xml|build.gradle|\
    build.gradle.kts|settings.gradle|settings.gradle.kts|libs.versions.toml|package.swift|podfile|\
    pubspec.yaml|*.csproj|packages.config|mix.exs|deno.json) echo "dependency manifest"; return ;;
    *.sql|*.prisma|schema.rb) echo "schema or migration"; return ;;
  esac
  case "$p" in
    */requirements/*.txt) echo "dependency manifest" ;;
    */migrations/*|*/migration/*|*/migrate/*|*/alembic/versions/*) echo "schema or migration" ;;
  esac
}

CMD="${1:-}"
case "$CMD" in
  -h|--help) usage; exit 0 ;;
  "") usage >&2; exit 2 ;;
esac
shift

case "$CMD" in
  preflight)
    rounds="$DEFAULT_ROUNDS"
    while [ $# -gt 0 ]; do
      case "$1" in
        --max-rounds)
          [ $# -ge 2 ] || die_usage "--max-rounds needs a value from 1 to $MAX_ROUNDS_CAP"
          rounds="$2"; shift 2 ;;
        *) die_usage "unknown preflight option: $1" ;;
      esac
    done
    case "$rounds" in
      ''|*[!0-9]*) die_usage "--max-rounds must be an integer from 1 to $MAX_ROUNDS_CAP, got: $rounds" ;;
    esac
    if [ "$rounds" -lt 1 ] || [ "$rounds" -gt "$MAX_ROUNDS_CAP" ]; then
      die_usage "--max-rounds must be an integer from 1 to $MAX_ROUNDS_CAP, got: $rounds"
    fi
    in_work_tree
    dirty="$(git status --porcelain --untracked-files=all 2>/dev/null)"
    if [ -n "$dirty" ]; then
      echo "review-fix-loop: preflight refused — the working tree is not clean."
      echo "Commit, stash or remove these changes first; the loop only starts from a clean tree:"
      printf '%s\n' "$dirty" | sed 's/^/  /'
      exit 1
    fi
    base="$(git rev-parse --verify -q HEAD 2>/dev/null)" \
      || die_usage "no commit yet (HEAD does not resolve)"
    echo "review-fix-loop: preflight passed — clean working tree."
    echo "base: $base"
    echo "max-rounds: $rounds"
    ;;

  check-fix)
    in_work_tree
    base="$(resolve_ref "${1:-}")" || exit 2
    added="$( { git diff --name-only --diff-filter=A "$base" 2>/dev/null
                git ls-files --others --exclude-standard 2>/dev/null; } | sort -u )"
    offenders=""
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      is_test_file "$f" || offenders="${offenders}${f}"$'\n'
    done <<< "$added"
    if [ -n "$offenders" ]; then
      echo "review-fix-loop: check-fix refused — the fix adds a new non-test file."
      echo "A new file or module is a scope change: stop and ask the user before committing."
      printf '%s' "$offenders" | sed 's/^/  /'
      exit 1
    fi
    if [ -n "$added" ]; then
      echo "review-fix-loop: check-fix passed — only new test files since ${base:0:12}:"
      printf '%s\n' "$added" | sed 's/^/  /'
    else
      echo "review-fix-loop: check-fix passed — no new files since ${base:0:12}."
    fi
    ;;

  security-due)
    in_work_tree
    from="$(resolve_ref "${1:-}")" || exit 2
    hits=""
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      reason="$(sensitive_reason "$f")"
      [ -n "$reason" ] && hits="${hits}${f} (${reason})"$'\n'
    done <<< "$(git diff --name-only "$from"..HEAD 2>/dev/null)"
    if [ -n "$hits" ]; then
      echo "yes"
      echo "Security-sensitive paths changed since ${from:0:12} — run the security pass now:"
      printf '%s' "$hits" | sed 's/^/  /'
    else
      echo "no"
      echo "No security-sensitive path changed since ${from:0:12} — the security pass waits for the closing pass."
    fi
    ;;

  decision-due)
    in_work_tree
    from="$(resolve_ref "${1:-}")" || exit 2
    # --no-renames keeps the old name of a renamed file; :/ and --full-name see the whole tree
    # from any folder.
    # Commits, the index and the disk are read apart: a staged change that was undone only on disk
    # still goes into the next commit.
    # diff.relative=false: a user setting must not limit the list to the current folder.
    q="-c core.quotePath=false -c diff.relative=false"
    changed="$( { git $q diff --no-renames --name-only "$from" HEAD 2>/dev/null
                  git $q diff --cached --no-renames --name-only "$from" 2>/dev/null
                  git $q diff --no-renames --name-only "$from" 2>/dev/null
                  git $q ls-files --others --exclude-standard --full-name :/ \
                    2>/dev/null; } | sort -u )"
    hits=""
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      reason="$(decision_reason "$f")"
      [ -n "$reason" ] && hits="${hits}${f} (${reason})"$'\n'
    done <<< "$changed"
    if [ -n "$hits" ]; then
      echo "review-fix-loop: decision-due refused — the fix needs the developer's decision."
      echo "Undo this fix and report the finding as \`needs a decision\`:"
      printf '%s' "$hits" | sed 's/^/  /'
      exit 1
    fi
    echo "review-fix-loop: decision-due passed — no decision path changed since ${from:0:12}."
    ;;

  *) usage >&2; die_usage "unknown subcommand: $CMD" ;;
esac
