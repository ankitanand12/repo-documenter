#!/usr/bin/env bash
# setup.sh — Install repo-documenter for a specific AI IDE/agent (or all).
#
# Usage:
#   bash setup.sh --target <ide> [--with-git-hooks] [<repo-root>]
#
# Targets:
#   antigravity   Install .agents/plugins/repo-documenter/ only
#   claude        Install CLAUDE.md + .claude/settings.json + .claude/hooks/ only
#   copilot       Install .github/copilot-instructions.md only (VS Code Copilot)
#   cursor        Install .cursor/rules/repo-documenter.mdc only
#   windsurf      Install .windsurfrules only
#   gemini        Install GEMINI.md only
#   all           Install for all supported IDEs/agents

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TARGET=""
WITH_GIT_HOOKS=false
REPO_ARG=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target|-t)
      TARGET="${2:-}"
      shift 2
      ;;
    --with-git-hooks)
      WITH_GIT_HOOKS=true
      shift
      ;;
    -h|--help)
      sed -n '2,15p' "$0" | sed 's/^# \?//'
      exit 0
      ;;
    *)
      REPO_ARG="$1"
      shift
      ;;
  esac
done

if [[ -z "$TARGET" ]]; then
  echo "Error: Please specify --target <ide> so only the files you need are created." >&2
  echo "Targets: antigravity | claude | copilot | cursor | windsurf | gemini | all" >&2
  exit 1
fi

REPO_ROOT="${REPO_ARG:-$(git rev-parse --show-toplevel 2>/dev/null || echo "")}"
if [[ -z "$REPO_ROOT" ]]; then
  echo "Error: Not inside a Git repository and no <repo-root> argument given." >&2
  exit 1
fi

REPO_ROOT="$(cd "$REPO_ROOT" && pwd)"
echo "Installing repo-documenter (target: $TARGET) into: $REPO_ROOT"
echo ""

RULES_CONTENT="$(cat "$SCRIPT_DIR/ide-rules/AGENTS.md")"
MARKER="# >>> repo-documenter documentation policy >>>"
MARKER_END="# <<< repo-documenter documentation policy <<<"

append_rules() {
  local target="$1"
  mkdir -p "$(dirname "$target")"

  if [[ -f "$target" ]] && grep -qF "$MARKER" "$target" 2>/dev/null; then
    echo "  ✓ Already present in $target, skipping."
    return
  fi

  {
    if [[ -f "$target" ]]; then
      echo ""
      echo ""
    fi
    echo "$MARKER"
    echo ""
    echo "$RULES_CONTENT"
    echo ""
    echo "$MARKER_END"
  } >> "$target"

  echo "  ✓ Added rules to $target"
}

install_antigravity() {
  local dest="$REPO_ROOT/.agents/plugins/repo-documenter"
  mkdir -p "$dest"
  for item in plugin.json README.md hooks.json assets rules scripts skills; do
    if [[ -e "$SCRIPT_DIR/$item" ]]; then
      cp -R "$SCRIPT_DIR/$item" "$dest/"
    fi
  done
  echo "  ✓ Installed Antigravity plugin at .agents/plugins/repo-documenter/"
}

install_claude() {
  append_rules "$REPO_ROOT/CLAUDE.md"
  mkdir -p "$REPO_ROOT/.claude/hooks"
  cp "$SCRIPT_DIR/scripts/claude_stop_hook.py" "$REPO_ROOT/.claude/hooks/claude_stop_hook.py"
  chmod +x "$REPO_ROOT/.claude/hooks/claude_stop_hook.py"

  local settings_file="$REPO_ROOT/.claude/settings.json"
  python3 - "$settings_file" <<'PY'
import json, os, sys
path = sys.argv[1]
data = {}
if os.path.isfile(path):
    try:
        with open(path, "r", encoding="utf-8") as fh:
            loaded = json.load(fh)
            if isinstance(loaded, dict):
                data = loaded
    except Exception:
        data = {}

hooks = data.setdefault("hooks", {})
stop_list = hooks.setdefault("Stop", [])
cmd = "python3 .claude/hooks/claude_stop_hook.py"
already = any(
    isinstance(entry, dict)
    and any(isinstance(h, dict) and h.get("command") == cmd for h in (entry.get("hooks") or []))
    for entry in stop_list
)
if not already:
    stop_list.append({"hooks": [{"type": "command", "command": cmd}]})
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2)
        fh.write("\n")
    print("  ✓ Added Stop hook to .claude/settings.json")
else:
    print("  ✓ Stop hook already present in .claude/settings.json, skipping.")
PY
}

install_cursor() {
  local target="$REPO_ROOT/.cursor/rules/repo-documenter.mdc"
  mkdir -p "$(dirname "$target")"
  cat > "$target" <<MDCEOF
---
description: Automatically document every change and feature in CHANGELOG.md, docs/FEATURES.md, and PROJECT_CONTEXT.md.
alwaysApply: true
---

$RULES_CONTENT
MDCEOF
  echo "  ✓ Created .cursor/rules/repo-documenter.mdc"
}

case "$TARGET" in
  antigravity) install_antigravity ;;
  claude)      install_claude ;;
  copilot|vscode) append_rules "$REPO_ROOT/.github/copilot-instructions.md" ;;
  cursor)      install_cursor ;;
  windsurf)    append_rules "$REPO_ROOT/.windsurfrules" ;;
  gemini)      append_rules "$REPO_ROOT/GEMINI.md" ;;
  all)
    install_antigravity
    append_rules "$REPO_ROOT/GEMINI.md"
    install_claude
    append_rules "$REPO_ROOT/.github/copilot-instructions.md"
    install_cursor
    append_rules "$REPO_ROOT/.windsurfrules"
    ;;
  *)
    echo "Error: Unknown target '$TARGET'. Use: antigravity | claude | copilot | cursor | windsurf | gemini | all" >&2
    exit 1
    ;;
esac

if [[ "$WITH_GIT_HOOKS" == "true" ]]; then
  bash "$SCRIPT_DIR/skills/sync-repo-docs/scripts/install_git_hook.sh" "$REPO_ROOT"
fi

echo ""
echo "Done!"
