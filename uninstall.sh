#!/bin/sh
# Removes the agent, the proxy from the game folder and opengl32=n,b from Bridgeplay's conf.
set -eu
support="$HOME/Library/Application Support/isaac-glshim"
label=local.isaac-glshim
conf="$HOME/Library/Application Support/bridgeplay/gamefixes/250900.conf"

launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$label.plist"

game=$(cat "$support/game-dir" 2>/dev/null || true)
if [ -n "$game" ] && [ -f "$game/opengl32.dll" ] && cmp -s "$support/opengl32.dll" "$game/opengl32.dll"; then
  rm -f "$game/opengl32.dll"
fi

if [ -f "$conf" ]; then
  sed -i '' -e 's/;opengl32=n,b//' -e 's/^DLLOVERRIDES=opengl32=n,b;/DLLOVERRIDES=/' -e '/^DLLOVERRIDES=opengl32=n,b$/d' "$conf"
  # Drop the conf when nothing but comments is left.
  grep -qv '^[[:space:]]*\(#.*\)\{0,1\}$' "$conf" || rm -f "$conf"
fi

rm -rf "$support"
echo "uninstalled"
