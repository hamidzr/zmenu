#!/bin/sh
# open an installed app
# usage: open-app.sh [zmenu flags]
set -eu
# hotkey tools often start scripts without the Homebrew path
PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"

app=$(find /Applications /System/Applications "$HOME/Applications" \
  -maxdepth 2 -name '*.app' ! -name '.*' -prune 2>/dev/null |
  sed 's|.*/||; s|\.app$||' | LC_ALL=C sort -fu |
  zmenu --prompt "Open app" --no-custom-selection "$@")

open -a "$app"
