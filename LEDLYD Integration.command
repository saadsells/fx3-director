#!/bin/zsh
# Double-click to open just the light controls. Reuse an open app if present.
set -e
cd "${0:A:h}"
app="$PWD/FX3 Director.app"
# An older FX3 Director would ignore --ledlyd and start the full studio.
if [[ ! -x "$app/Contents/MacOS/FX3Director" ]] ||
   ! plutil -extract NSBluetoothAlwaysUsageDescription raw "$app/Contents/Info.plist" >/dev/null 2>&1; then
    zsh ./build.sh
fi
open "$app" --args --ledlyd
