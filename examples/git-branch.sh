#!/bin/sh
# switch git branch, newest commit first
# usage: git-branch.sh [zmenu flags]   (run it inside a repository)
set -eu

branch=$(git for-each-ref --sort=-committerdate --format='%(refname:lstrip=2)' refs/heads |
  zmenu --prompt "Switch to branch" --no-custom-selection "$@")

git switch "$branch"
