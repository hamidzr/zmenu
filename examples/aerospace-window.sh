#!/bin/sh
# jump to any window on any AeroSpace workspace
# usage: aerospace-window.sh [zmenu flags]
# needs AeroSpace: https://github.com/nikitabobko/AeroSpace
set -eu
# hotkey tools often start scripts without the Homebrew path
PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"

# the window id sits at the end of each row, so two windows with one title stay apart
row=$(aerospace list-windows --all \
  --format '%{workspace}  %{app-name}  %{window-title}  #%{window-id}' |
  zmenu --prompt "Go to window" --no-custom-selection "$@")

aerospace focus --window-id "${row##*#}"
