#!/bin/sh
# copy a line from a text file to the clipboard
# usage: snippet.sh [zmenu flags]   (one snippet per line in ~/.snippets)
set -eu
# hotkey tools often start scripts without the Homebrew path
PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"

line=$(zmenu --prompt "Copy snippet" --no-custom-selection "$@" \
  < "${SNIPPETS:-$HOME/.snippets}")

# without a UTF-8 locale pbcopy garbles accents and emoji
printf '%s' "$line" | LC_CTYPE=UTF-8 pbcopy
