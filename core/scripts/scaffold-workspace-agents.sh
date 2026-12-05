#!/usr/bin/env bash
# Scaffold per-workspace agent state.
#
# For every workspace (discovered via detect-monorepo-framework.sh), create:
#   .agents/{session-log,lessons,todo}.md   seeded from core/workspace-agents-template/
#   .agents/artifacts/index.md              task index, seeded from core/governance/artifacts/index-template.md
#   .agents/artifacts/AGENTS.md             rules pointer, seeded from core/governance/artifacts/workspace-AGENTS.md
#   .agents/intents/AGENTS.md               rules pointer, seeded from core/governance/intents/workspace-AGENTS.md
# and, for every workspace except the repo root (issue #115):
#   AGENTS.md                               only when the workspace has none: a short seed of facts a script can
#                                           read (name, package.json scripts, link to the root AGENTS.md) from
#                                           core/workspace-agents-template/AGENTS.md, marked on line 1 as a seed
#   <pointer files>                         symlinks to AGENTS.md as agents-tree.sh link makes them (the list is
#                                           .agents/pointers.txt, default CLAUDE.md); a plain file is left alone
#
# Existing files are never overwritten. Run once at install time, and re-run after adding a new
# workspace. Workspaces whose AGENTS.md is still a seed are named in a closing `next:` hint that points
# to /monorepo-harness-init (core/skills/agents-init/SKILL.md).
#
#   bash .agents/monorepo-agents-harness/core/scripts/scaffold-workspace-agents.sh   # from the target repo root
#   SEED=path/to/workspace-agents-template INDEX_TEMPLATE=path/to/index-template.md \
#   RULES_TEMPLATE=path/to/workspace-AGENTS.md INTENTS_RULES_TEMPLATE=path/to/intents/workspace-AGENTS.md \
#   bash .../scaffold-workspace-agents.sh
#
# The agent reads <target-workspace>/.agents/{session-log,lessons}.md BEFORE starting work, writes
# <target-workspace>/.agents/todo.md (see AGENTS.md "Before You Start" checklist), creates its
# per-task plan/spec/memory/verify dirs under <target-workspace>/.agents/artifacts/, and may draw on
# approved requests under <target-workspace>/.agents/intents/ (see core/governance/intents/AGENTS.md).

set -euo pipefail

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
RUNTIME_DIR="${RUNTIME_DIR:-$ROOT/.agents/monorepo-agents-harness}"
BUNDLE_DIR="${BUNDLE_DIR:-$RUNTIME_DIR}"
DETECT_SCRIPT="${DETECT_SCRIPT:-$RUNTIME_DIR/core/scripts/detect-monorepo-framework.sh}"
[ -f "$DETECT_SCRIPT" ] || DETECT_SCRIPT="$BUNDLE_DIR/core/scripts/detect-monorepo-framework.sh"

# The bundle itself lives under .agents/monorepo-agents-harness/.
SEED="${SEED:-$RUNTIME_DIR/core/workspace-agents-template}"
if [ ! -d "$SEED" ]; then
  SEED="$BUNDLE_DIR/core/workspace-agents-template"
fi
INDEX_TEMPLATE="${INDEX_TEMPLATE:-$RUNTIME_DIR/core/governance/artifacts/index-template.md}"
if [ ! -f "$INDEX_TEMPLATE" ]; then
  INDEX_TEMPLATE="$BUNDLE_DIR/core/governance/artifacts/index-template.md"
fi
RULES_TEMPLATE="${RULES_TEMPLATE:-$RUNTIME_DIR/core/governance/artifacts/workspace-AGENTS.md}"
if [ ! -f "$RULES_TEMPLATE" ]; then
  RULES_TEMPLATE="$BUNDLE_DIR/core/governance/artifacts/workspace-AGENTS.md"
fi
INTENTS_RULES_TEMPLATE="${INTENTS_RULES_TEMPLATE:-$RUNTIME_DIR/core/governance/intents/workspace-AGENTS.md}"
if [ ! -f "$INTENTS_RULES_TEMPLATE" ]; then
  INTENTS_RULES_TEMPLATE="$BUNDLE_DIR/core/governance/intents/workspace-AGENTS.md"
fi

if [ ! -d "$SEED" ]; then
  echo "seed dir not found: $SEED (set SEED=... to override)" >&2
  exit 1
fi

created=0
undocumented=""
seeded=""
HARNESS_VERSION="$(tr -d '[:space:]' <"$BUNDLE_DIR/VERSION" 2>/dev/null || true)"
[ -n "$HARNESS_VERSION" ] || HARNESS_VERSION="$(tr -d '[:space:]' <"$RUNTIME_DIR/VERSION" 2>/dev/null || true)"
AGENTS_SEED="$SEED/AGENTS.md"
AGENTS_TREE="$BUNDLE_DIR/core/scripts/agents-tree.sh"
[ -f "$AGENTS_TREE" ] || AGENTS_TREE="$RUNTIME_DIR/core/scripts/agents-tree.sh"
SEED_MARKER='monorepo-agents-harness: workspace-AGENTS.md seed'

# seed_commands <ws> <name> - a `## Commands` block built from <ws>/package.json scripts, or nothing.
# Needs jq and a package name: without either there is nothing a script can read reliably.
seed_commands() {
  local ws="$1" name="$2" script out="" run
  [ -n "$name" ] && [ -f "$ws/package.json" ] && command -v jq >/dev/null 2>&1 || return 0
  while IFS= read -r script; do
    case "$script" in ''|*[!A-Za-z0-9:_.-]*) continue ;; esac
    if [ -f "$ROOT/pnpm-lock.yaml" ]; then run="pnpm --filter $name $script"
    elif [ -f "$ROOT/yarn.lock" ]; then run="yarn workspace $name $script"
    else run="npm run $script -w $name"; fi
    out="$out| \`$script\` | \`$run\` |"$'\n'
  done < <(jq -r '(.scripts // {}) | keys[]' "$ws/package.json" 2>/dev/null)
  [ -n "$out" ] || return 0
  printf '\n## Commands\n\nRun the narrowest one first. Read from `package.json`.\n\n| Script | Command |\n|---|---|\n%s' "$out"
}

# seed_workspace_agents <ws> - write <ws>/AGENTS.md from the seed template; never over an existing file.
seed_workspace_agents() {
  local ws="$1" rel name="" up="" cmds line i depth
  rel="${ws#"$ROOT"/}"
  if [ -f "$ws/package.json" ]; then
    if command -v jq >/dev/null 2>&1; then name="$(jq -r '.name // empty' "$ws/package.json" 2>/dev/null)"
    else name="$(sed -n 's/.*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$ws/package.json" | head -n1)"; fi
    case "$name" in *[!A-Za-z0-9@._/-]*) name="" ;; esac
  fi
  cmds="$(seed_commands "$ws" "$name")"
  depth="$(printf '%s' "$rel" | awk -F/ '{print NF}')"
  for ((i = 0; i < depth; i++)); do up="$up../"; done
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      '{{COMMANDS}}') [ -z "$cmds" ] || printf '%s\n' "$cmds"; continue ;;
    esac
    line="${line//\{\{HARNESS_VERSION\}\}/$HARNESS_VERSION}"
    line="${line//\{\{WORKSPACE_NAME\}\}/${name:-$(basename "$ws")}}"
    line="${line//\{\{WORKSPACE_PATH\}\}/$rel}"
    line="${line//\{\{ROOT_AGENTS_LINK\}\}/${up}AGENTS.md}"
    printf '%s\n' "$line"
  done < "$AGENTS_SEED" > "$ws/AGENTS.md"
}

# The workspaces: the project's .agents/workspaces.txt, else the detected framework, else apps/* and
# packages/*. Warnings about the declaration file reach the user on stderr.
workspaces=()
while IFS= read -r ws; do
  [ -n "$ws" ] && workspaces+=("$ws")
done < <(bash "$DETECT_SCRIPT" --workspace-dirs || true)

for ws in ${workspaces[@]+"${workspaces[@]}"}; do
  dest="$ws/.agents"
  mkdir -p "$dest"
  # The repo root's AGENTS.md is the project's root file and its CLAUDE.md comes from the adapter.
  if [ "$ws" != "$ROOT" ] && [ -f "$AGENTS_SEED" ]; then
    if [ ! -e "$ws/AGENTS.md" ]; then
      seed_workspace_agents "$ws" && { created=$((created + 1)); echo "  + ${ws#"$ROOT"/}/AGENTS.md (seed)"; }
    fi
    if [ -f "$ws/AGENTS.md" ] && [ -f "$AGENTS_TREE" ]; then
      bash "$AGENTS_TREE" link "$ws" | sed -e '/^linked /d'
    fi
  fi
  if [ ! -f "$ws/AGENTS.md" ]; then undocumented="$undocumented $ws"
  elif [ "$ws" != "$ROOT" ] && head -1 "$ws/AGENTS.md" | grep -qF "$SEED_MARKER"; then seeded="$seeded $ws"; fi
  for f in session-log.md lessons.md todo.md; do
    if [ ! -e "$dest/$f" ]; then
      cp "$SEED/$f" "$dest/$f"
      created=$((created + 1))
      echo "  + ${dest#"$ROOT"/}/$f"
    fi
  done
  # Task-artifact tree: seed the workspace's task index and rules pointer.
  mkdir -p "$dest/artifacts"
  for pair in "$INDEX_TEMPLATE:index.md" "$RULES_TEMPLATE:AGENTS.md"; do
    src="${pair%:*}"
    out="${pair##*:}"
    if [ -f "$src" ] && [ ! -e "$dest/artifacts/$out" ]; then
      cp "$src" "$dest/artifacts/$out"
      created=$((created + 1))
      echo "  + ${dest#"$ROOT"/}/artifacts/$out"
    fi
  done
  # Intent inbox: seed the workspace's rules pointer (no index — see core/governance/intents/AGENTS.md).
  mkdir -p "$dest/intents"
  if [ -f "$INTENTS_RULES_TEMPLATE" ] && [ ! -e "$dest/intents/AGENTS.md" ]; then
    cp "$INTENTS_RULES_TEMPLATE" "$dest/intents/AGENTS.md"
    created=$((created + 1))
    echo "  + ${dest#"$ROOT"/}/intents/AGENTS.md"
  fi
done

echo "scaffolded $created workspace-agents file(s)."
if [ "${#workspaces[@]}" -eq 0 ]; then
  echo "warning: no workspace found — list yours in .agents/workspaces.txt (one path or glob per line, e.g. crates/*, or . for a single-package repo) and re-run this script" >&2
fi
# One-line hints (issue #71, #115): workspaces with no AGENTS.md of their own, and those that only have the seed.
if [ -n "$undocumented" ]; then
  echo "next: no AGENTS.md in:${undocumented//"$ROOT"\//} — run /monorepo-harness-init <workspace> to build one"
fi
if [ -n "$seeded" ]; then
  echo "next: seed only (name, scripts, link to the root AGENTS.md) in:${seeded//"$ROOT"\//} — run /monorepo-harness-init <workspace> to extend it"
fi
