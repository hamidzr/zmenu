# r/commandline and Show HN: facts only

**Write both yourself.** Both ban text written by AI, and Hacker News also bans AI-edited text. Use this page only to check your own words.

## r/commandline

- **Where:** <https://www.reddit.com/r/commandline/submit>
- **When:** Wednesday, February 17, 2027 or later. 20 minutes, then comments.
- The Combo Switcher kit has an optional post here on the same day and calls it its weakest fit. Give the slot to zmenu and drop that one.
- **Rules:** [live page](https://www.reddit.com/r/commandline/about/rules), read from a [copy dated 2026-12-24](https://rankhog.com/subreddits/commandline):
  - "Post text or titles generated with AI are strictly prohibited."
  - "Largely (low quality or un-reviewed) AI-generated projects are strictly prohibited." If more than a small part is AI-generated, add their note: "This software's code is partially AI-generated". Only you know the share. If most of it is, skip this place.
  - "No GUI-only tools or apps", but tools with both are fine. zmenu has `--terminal`. Lead with stdin, stdout and that mode.
  - "No new projects newer than 30 days". Ours is from March 2026.
  - List similar tools and say how yours differs. The account must be 30 days old.

## Show HN

- **Where:** <https://news.ycombinator.com/submit>
- **When:** Wednesday, February 24, 2027 or later. 20 minutes, then comments. Your kits already plan three Show HNs, on January 6 and 7 and February 3.
- **A better idea:** give zmenu the February 3 slot and drop Combo Switcher's. zmenu is free, open source and needs no account, so more people there can try it.
- **Link to:** <https://github.com/hamidzr/zmenu>. The [Show HN rules](https://news.ycombinator.com/showhn.html) want something people can try, not a landing page.
- [Guidelines](https://news.ycombinator.com/newsguidelines.html): "Please don't put generated text in HN posts." For comments: "Don't post generated text or AI-edited text. HN is for conversation between humans." Also "Please don't use HN primarily for promotion."

## What only you can write

- Why you replaced your Go version, gmenu, with Zig
- What was hard about AppKit from Zig
- How much of the code AI tools wrote, and how you check it

## Facts

- Began in 2023 as gmenu, in Go. The Zig version's first commit is from March 18, 2026. First public release November 12, 2026. Current release 0.1.1, December 7, 2026.
- Zig with AppKit through a fork of zig-objc. No web view.
- Reads stdin, prints the pick to stdout. Exit 0 pick, 2 cancel, 1 error.
- Fuzzy search ignores case and accents; prefixes and acronyms rank first (`vsc` finds Visual Studio Code); typos get suggestions.
- `--terminal` runs in the terminal. Only the pick goes to stdout.
- `zmenuctl` sets, appends or prepends items while the window is open, over a local Unix socket. Start zmenu with `--follow-stdin` or `--ipc-only` for this. It does not work in `--terminal` mode.
- `brew install latentbyte/tap/zmenu`. macOS 13 or later, Apple silicon and Intel; tested on macOS 27 with Apple silicon only. It conflicts with the Combo Switcher formula, which already includes zmenu.
- Free, MIT. Not notarized by Apple.
- Goes online for one thing only: optional usage counts, off by default. They came after 0.1.1, so today's release has none.
- `-p` works as in dmenu. `-l` and `-fn` don't exist.
- **Versus [choose](https://github.com/chipsenkbeil/choose):** same basic job, older, in Homebrew's main repository. It doesn't list live updates in its README.
- **Versus [dmenu-mac](https://github.com/oNaiPs/dmenu-mac):** an app launcher with its own hotkey that also reads stdin. Signed and notarized.
- **Versus fzf:** fzf needs a terminal. zmenu opens its own window, so it works from a hotkey.
- **Versus dmenu and rofi:** on a Mac both need an X11 server such as XQuartz.
