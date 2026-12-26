# Example scripts

Small scripts built on zmenu. Copy one, make it executable with `chmod +x`, and bind it to a hotkey.

| Script | What it does | Also needs |
| --- | --- | --- |
| [git-branch.sh](git-branch.sh) | Switch git branch, newest commit first | git |
| [open-app.sh](open-app.sh) | Open an installed app | |
| [aerospace-window.sh](aerospace-window.sh) | Jump to a window on any workspace | [AeroSpace](https://github.com/nikitabobko/AeroSpace) |
| [ssh-host.sh](ssh-host.sh) | Pick a host from `~/.ssh/config` and connect | |
| [tmux-session.sh](tmux-session.sh) | Switch tmux session, or type a new name to create one | tmux |
| [snippet.sh](snippet.sh) | Copy a line from `~/.snippets` to the clipboard | |

`git-branch.sh` runs in a terminal, inside a repository. `tmux-session.sh` runs inside tmux. The others also work from a hotkey tool.

In `tmux-session.sh`, a new name whose letters appear in order in an existing one picks the existing session: with `api-main` open, `api` or `am` goes there. `ssh-host.sh` reads one config file and does not follow `Include` lines.

Flags you add go to zmenu, so `git-branch.sh --terminal` shows the menu in the terminal instead of a window. If you cancel, the script stops with exit code 2 and changes nothing.

## Bind one to a hotkey

AeroSpace, in `~/.aerospace.toml`:

```toml
[mode.main.binding]
alt-p = 'exec-and-forget ~/bin/aerospace-window.sh'
```

skhd, in `~/.config/skhd/skhdrc`:

```
alt - p : ~/bin/open-app.sh
```
