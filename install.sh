#!/usr/bin/env bash
# Install or update Trikooo's Omarchy Control Center plugin (+ optional LocalSend daemon).
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/Trikooo/omarchy-control-center/main/install.sh | bash
# Or from a local clone:
#   ./install.sh
set -euo pipefail

REPO="Trikooo/omarchy-control-center"
PLUGIN_ID="trikoo.control-center"
PLUGIN_DIR="$HOME/.config/omarchy/plugins/$PLUGIN_ID"
LS_DIR="$HOME/.local/share/localsend-drop"
UNIT_DIR="$HOME/.config/systemd/user"

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

# 1. Clone or update plugin directory
if [[ -d "$PLUGIN_DIR/.git" ]]; then
  log "Updating $PLUGIN_DIR"
  git -C "$PLUGIN_DIR" pull --ff-only -q
elif [[ -f "$(dirname "${BASH_SOURCE[0]:-$0}")/manifest.json" && "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)" == "$PLUGIN_DIR" ]]; then
  log "Using local checkout at $PLUGIN_DIR"
else
  log "Cloning $REPO into $PLUGIN_DIR"
  mkdir -p "$(dirname "$PLUGIN_DIR")"
  git clone -q "https://github.com/$REPO.git" "$PLUGIN_DIR"
fi

# 2. Install LocalSend Drop helper + systemd user unit (skip with SKIP_LOCALSEND=1)
if [[ "${SKIP_LOCALSEND:-0}" != "1" && -f "$PLUGIN_DIR/scripts/localsend_drop.py" ]]; then
  log "Installing LocalSend Drop daemon helper"
  mkdir -p "$LS_DIR" "$UNIT_DIR"
  install -Dm755 "$PLUGIN_DIR/scripts/localsend_drop.py" "$LS_DIR/localsend_drop.py"
  [[ -f "$PLUGIN_DIR/localsend-symbolic.svg" ]] && install -Dm644 "$PLUGIN_DIR/localsend-symbolic.svg" "$LS_DIR/localsend-drop-symbolic.svg"
  install -Dm644 "$PLUGIN_DIR/systemd/localsend-drop.service" "$UNIT_DIR/localsend-drop.service"
  systemctl --user daemon-reload
  if systemctl --user is-active --quiet localsend-drop.service; then
    systemctl --user restart localsend-drop.service
  fi
fi

# 3. Validate & restart Omarchy shell
if command -v omarchy >/dev/null 2>&1; then
  log "Validating plugin"
  omarchy plugin validate "$PLUGIN_DIR"
  log "Restarting Omarchy shell"
  omarchy restart shell || true
fi

log "Installed $PLUGIN_ID. Add {\"id\": \"$PLUGIN_ID\"} to bar.layout.right in ~/.config/omarchy/shell.json if not already present."
