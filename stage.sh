#!/bin/sh
# Installed to ~/Library/Application Support/isaac-glshim/ and run by the LaunchAgent whenever the
# game folder changes (Steam update, verify, reinstall) and at login. Puts the proxy back when it
# is missing or differs, and keeps opengl32=n,b in Bridgeplay's per-game conf.
set -eu
support="$HOME/Library/Application Support/isaac-glshim"
conf_dir="$HOME/Library/Application Support/bridgeplay/gamefixes"
conf="$conf_dir/250900.conf"
log="$support/stage.log"

note() { printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$log"; }

game=$(cat "$support/game-dir" 2>/dev/null || true)
# An uninstalled game stays uninstalled: never recreate its folder.
if [ -n "$game" ] && [ -f "$game/isaac-ng.exe" ] && ! cmp -s "$support/opengl32.dll" "$game/opengl32.dll"; then
  cp "$support/opengl32.dll" "$game/opengl32.dll.isaac-glshim"
  mv -f "$game/opengl32.dll.isaac-glshim" "$game/opengl32.dll"
  note "restored opengl32.dll in $game"
fi

[ -d "$conf_dir" ] || exit 0
if [ ! -f "$conf" ]; then
  cat > "$conf" <<'EOF'
# The Binding of Isaac: Repentance+ (250900)
# Loads the opengl32.dll proxy from the game folder (~/Documents/code/isaac-glshim): WineCX reports
# no GL extensions on legacy contexts and Isaac's libepoxy abort()s without glGenFramebuffers.
DLLOVERRIDES=opengl32=n,b
EOF
  note "wrote $conf"
elif ! grep -q '^DLLOVERRIDES=' "$conf"; then
  printf 'DLLOVERRIDES=opengl32=n,b\n' >> "$conf"
  note "added DLLOVERRIDES to $conf"
elif ! grep -q '^DLLOVERRIDES=.*opengl32=n,b' "$conf"; then
  sed -i '' 's/^\(DLLOVERRIDES=.*\)$/\1;opengl32=n,b/' "$conf"
  note "added opengl32=n,b to DLLOVERRIDES in $conf"
fi
