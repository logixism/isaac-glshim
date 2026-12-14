#!/bin/sh
# Installs the proxy for The Binding of Isaac: Repentance+ under Bridgeplay on this Mac.
# ISAAC_DIR overrides the game folder search (Steam library folders).
set -eu
cd "$(dirname "$0")"
support="$HOME/Library/Application Support/isaac-glshim"
label=local.isaac-glshim
plist="$HOME/Library/LaunchAgents/$label.plist"

find_game() {
  if [ -n "${ISAAC_DIR:-}" ]; then printf '%s\n' "$ISAAC_DIR"; return; fi
  steam="$HOME/Library/Application Support/Steam"
  { printf '%s\n' "$steam"
    sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' "$steam/steamapps/libraryfolders.vdf" 2>/dev/null
  } | while IFS= read -r lib; do
    dir="$lib/steamapps/common/The Binding of Isaac Rebirth"
    if [ -f "$dir/isaac-ng.exe" ]; then printf '%s\n' "$dir"; break; fi
  done
}

game=$(find_game)
if [ -z "$game" ] || [ ! -f "$game/isaac-ng.exe" ]; then
  echo "isaac-ng.exe not found; install the game in Steam or set ISAAC_DIR" >&2
  exit 1
fi
if [ ! -d "$HOME/Library/Application Support/bridgeplay" ]; then
  echo "Bridgeplay is not set up on this Mac (~/Library/Application Support/bridgeplay is missing)" >&2
  exit 1
fi

mkdir -p "$support" "$HOME/Library/LaunchAgents"
cp bin/opengl32.dll "$support/opengl32.dll"
cp stage.sh "$support/stage.sh"
printf '%s\n' "$game" > "$support/game-dir"

cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key>
  <array><string>/bin/sh</string><string>$support/stage.sh</string></array>
  <key>WatchPaths</key>
  <array><string>$game</string></array>
  <key>RunAtLoad</key><true/>
</dict>
</plist>
EOF

launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$plist"
/bin/sh "$support/stage.sh"
echo "installed: $game/opengl32.dll, agent $label"
