#!/usr/bin/env bash
set -euo pipefail

export WINEPREFIX="${WINEPREFIX:-$HOME/.wine}"
export WINEDEBUG="${WINEDEBUG:--all}"
export WINEPATH="C:\\tools\\nuget;C:\\tools\\flutter\\bin\\mingit\\cmd;C:\\tools\\flutter\\bin"

# Clean Linux-created symlinks that Wine's Directory.deleteSync cannot remove
rm -rf linux/flutter/ephemeral windows/flutter/ephemeral

ARGS=""
for arg in "$@"; do
  ARGS+=" \"$arg\""
done

wine cmd /c "C:\\tools\\flutter\\bin\\flutter.bat$ARGS"

# If building Windows, sync CMake INSTALL output into build/windows/x64/runner/<Config>/
if [ "${1:-}" = "build" ] && [ "${2:-}" = "windows" ] && [ -f "build/windows/x64/CMakeCache.txt" ]; then
  PREFIX=$(grep -m1 '^CMAKE_INSTALL_PREFIX:PATH=' build/windows/x64/CMakeCache.txt | cut -d= -f2- | tr -d '\r')
  if [[ "$PREFIX" == C:/Program\ Files/* ]] || [[ "$PREFIX" == C:\\Program\ Files\\* ]]; then
    SUB="${PREFIX#C:/Program Files/}"
    SUB="${SUB#C:\\Program Files\\}"
    SRC="$WINEPREFIX/drive_c/Program Files/$SUB"
    CFG="Release"
    for arg in "$@"; do
      case "$arg" in
        --debug) CFG="Debug" ;;
        --profile) CFG="Profile" ;;
      esac
    done
    DEST="build/windows/x64/runner/$CFG"
    if [ -d "$SRC" ] && [ -d "$DEST" ]; then
      cp -a "$SRC/"* "$DEST/"
      echo "==> Synced full Windows bundle from $SRC -> $DEST"
    fi
  fi
fi
