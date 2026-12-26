#!/bin/sh
# switch git branch, most recently used first
# usage: git-branch.sh [zmenu flags]   (run it inside a repository)
set -eu

branch=$(git for-each-ref --sort=-committerdate --format='%(refname:short)' refs/heads |
  zmenu --prompt "Switch to branch" --no-custom-selection "$@")

git switch "$branch"
