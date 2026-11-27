#!/usr/bin/env bash
# setup.sh — Install repo-documenter rules (and hooks where supported) into a Git repo.
#
# Usage:
#   bash setup.sh [--with-git-hooks] [<repo-root>]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WITH_GIT_HOOKS=false
REPO_ARG=""

for arg in "$@"; do
  case "$arg" in
    --with-git-hooks)
      WITH_GIT_HOOKS=true
      ;;
    -h|--help)
      echo "Usage: bash setup.sh [--with-git-hooks] [<repo-root>]"
      exit 0
      ;;
    *)
      REPO_ARG="$arg"
      ;;
  esac
done

REPO_ROOT="${REPO_ARG:-$(git rev-parse --show-toplevel 2>/dev/null || echo "")}"
if [[ -z "$REPO_ROOT" ]]; then
  echo "Error: Not inside a Git repository and no <repo-root> argument given." >&2
  echo "Usage: bash setup.sh [--with-git-hooks] [<repo-root>]" >&2
  exit 1
fi

REPO_ROOT="$(cd "$REPO_ROOT" && pwd)"
echo "Installing repo-documenter into: $REPO_ROOT"
echo ""

RULES_CONTENT="$(cat "$SCRIPT_DIR/ide-rules/AGENTS.md")"
MARKER="# >>> repo-documenter documentation policy >>>"
MARKER_END="# <<< repo-documenter documentation policy <<<"

append_rules() {
  local target="$1"
  mkdir -p "$(dirname "$target")"

  if [[ -f "$target" ]] && grep -qF "$MARKER" "$target" 2>/dev/null; then
    echo "  ✓ Already present in $(basename "$target"), skipping."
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

  echo "  ✓ Appended rules to $(basename "$target")"
}

write_cursor_rule() {
  local target="$1"
  mkdir -p "$(dirname "$target")"

  cat > "$target" <<MDCEOF
---
description: Automatically document every change and feature in CHANGELOG.md, docs/FEATURES.md, and PROJECT_CONTEXT.md.
alwaysApply: true
---

$RULES_CONTENT
MDCEOF

  echo "  ✓ Created $(basename "$target")"
}

install_claude_hooks() {
  local settings_file="$REPO_ROOT/.claude/settings.json"
  mkdir -p "$(dirname "$settings_file")"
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
cmd = "python3 .agents/plugins/repo-documenter/scripts/claude_stop_hook.py"
already = any(
    isinstance(entry, dict)
    and any(
        isinstance(h, dict) and h.get("command") == cmd
        for h in (entry.get("hooks") or [])
    )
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

# 1. Antigravity plugin (full plugin with hooks, skills, rules, scripts)
echo "[1/7] Antigravity (Antigravity 2.0, Antigravity CLI, Antigravity IDE)..."
PLUGIN_DEST="$REPO_ROOT/.agents/plugins/repo-documenter"
mkdir -p "$PLUGIN_DEST"
for item in plugin.json README.md hooks.json assets rules scripts skills; do
  if [[ -e "$SCRIPT_DIR/$item" ]]; then
    cp -R "$SCRIPT_DIR/$item" "$PLUGIN_DEST/"
  fi
done
echo "  ✓ Synced full plugin at .agents/plugins/repo-documenter/"

# 2. Gemini CLI
echo "[2/7] Gemini CLI..."
append_rules "$REPO_ROOT/GEMINI.md"

# 3. Claude Code (rules + Stop hook)
echo "[3/7] Claude Code..."
append_rules "$REPO_ROOT/CLAUDE.md"
install_claude_hooks

# 4. GitHub Copilot (VS Code)
echo "[4/7] GitHub Copilot (VS Code)..."
append_rules "$REPO_ROOT/.github/copilot-instructions.md"

# 5. Cursor
echo "[5/7] Cursor..."
write_cursor_rule "$REPO_ROOT/.cursor/rules/repo-documenter.mdc"

# 6. Windsurf / Codeium
echo "[6/7] Windsurf / Codeium..."
append_rules "$REPO_ROOT/.windsurfrules"

# 7. Optional Git hooks
if [[ "$WITH_GIT_HOOKS" == "true" ]]; then
  echo "[7/7] Installing local Git post-commit & post-merge hooks..."
  bash "$PLUGIN_DEST/skills/sync-repo-docs/scripts/install_git_hook.sh" "$REPO_ROOT"
else
  echo "[7/7] Skipping Git hooks (pass --with-git-hooks to enable local commit tracking)."
fi

echo ""
echo "Done! Commit these files to Git so your whole team gets them automatically."
