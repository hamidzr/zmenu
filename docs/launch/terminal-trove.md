# Terminal Trove

- **Where:** <https://terminaltrove.com/submit/>
- **When:** Sunday, January 17, 2027 or later. 10 minutes.
- **Rules:** I could not open the form (it blocks scripts). A search summary from 2026-12-26 says it needs a PNG, GIF or MP4 of the tool, a tool that isn't listed yet, and packages that are already live. It prefers tools that run on several systems, which counts against us. Read the page before you fill it in, also for an AI rule.
- **Image:** the site is about terminal tools, so a picture of `zmenu --terminal` would fit better than the window. We don't have one. Until then use `images/git-branch-light.png`.

URL: `latentbyte.com/products/zmenu`. Repository: `github.com/hamidzr/zmenu`. Language: Zig. Install: `brew install latentbyte/tap/zmenu` (macOS).

Tagline (about 100 characters):

```text
A dmenu-style menu for macOS: pipe in a list, pick one in a popup, get it back on stdout.
```

Description (100 to 400):

```text
zmenu reads lines from stdin, shows them in a searchable native window over any app, and prints your pick to stdout. Exit codes tell a script whether you picked something or cancelled. Add --terminal to use the menu inside the terminal instead. Free and MIT licensed, for macOS 13 or later. Tested on macOS 27 with Apple silicon only.
```

Standout features (60 to 400):

```text
Fuzzy search with suggestions for typos. In streaming mode, the included zmenuctl can add or replace items while the window is open. Each menu can remember its last search.
```

What makes it different (50 to 500):

```text
It is a real macOS window written in Zig with AppKit, so it works from a hotkey with no terminal open. The same command also has a terminal mode.
```

Who it is for (60 to 300):

```text
People who write shell scripts on a Mac and want a quick way to choose a git branch, window, SSH host or file, especially if they used dmenu or rofi on Linux.
```
