#!/usr/bin/env bash
# Installs ship for this user: ./install.sh [--claude]
#   --claude  also lets you type just "ship" in Claude Code, by adding
#             claude-rule.md to ~/.claude/CLAUDE.md
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
BIN="${SHIP_BIN:-$HOME/.local/bin}"
case "${1:-}" in ""|--claude) ;; *) echo "Unknown option: $1" >&2; exit 1 ;; esac

mkdir -p "$BIN"
if [[ -e "$BIN/ship" && ! -L "$BIN/ship" ]] && ! grep -q '^# ship: commit, pull, PR' "$BIN/ship"; then
  echo "✘ $BIN/ship is another program. Nothing was changed. Choose another folder: SHIP_BIN=<folder> ./install.sh" >&2
  exit 1
fi
rm -f "$BIN/ship"
chmod +x "$HERE/ship"
if [[ "${OSTYPE:-}" == msys* || "${OSTYPE:-}" == cygwin* ]]; then
  cp "$HERE/ship" "$BIN/ship"   # Git Bash has no real links: run this again after an update
else
  ln -s "$HERE/ship" "$BIN/ship"
fi
echo "✓ Installed $BIN/ship"

for tool in git gh ruby node curl; do
  command -v "$tool" >/dev/null || echo "  Not found: $tool (see Requirements in README.md)"
done
case ":$PATH:" in *":$BIN:"*) ;; *) echo "  Add this to your shell's startup file: export PATH=\"$BIN:\$PATH\"" ;; esac

if [[ "${1:-}" == --claude ]]; then
  rules="$HOME/.claude/CLAUDE.md"
  mkdir -p "$HOME/.claude"
  if grep -qs '^## "Ship" in chat' "$rules"; then echo "✓ Claude Code already has the rule"
  else { [[ ! -s "$rules" ]] || echo; cat "$HERE/claude-rule.md"; } >> "$rules"; echo "✓ Added the \"Ship\" rule to $rules"; fi
fi
