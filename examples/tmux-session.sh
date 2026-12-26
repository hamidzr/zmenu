#!/bin/sh
# switch tmux session, or type a new name to create one
# usage: tmux-session.sh [zmenu flags]   (run it inside tmux)
set -eu

name=$(tmux list-sessions -F '#{session_name}' |
  zmenu --prompt "Session, or a new name" --no-levenshtein-fallback "$@")

tmux has-session -t "=$name:" 2>/dev/null ||
  name=$(tmux new-session -d -P -F "#{session_name}" -s "$name")
tmux switch-client -t "=$name:"
