#!/bin/sh
# pick a host from ~/.ssh/config and connect in a new Terminal window
# usage: ssh-host.sh [zmenu flags]
set -eu
# hotkey tools often start scripts without the Homebrew path
PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"

host=$(awk 'tolower($0) ~ /^[ \t]*host[ \t=]/ { sub(/[ \t]#.*/, ""); gsub(/["=]/, " "); for (i = 2; i <= NF; i++) if ($i !~ /[*?!]/) print $i }' \
  "${SSH_CONFIG:-$HOME/.ssh/config}" | sort -u |
  zmenu --prompt "SSH to" --no-custom-selection "$@")

open "ssh://$host"
