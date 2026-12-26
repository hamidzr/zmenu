# r/macapps, App Pile thread

- **Where:** <https://www.reddit.com/r/macapps/>, the pinned monthly thread called "The App Pile". Comment there; do not make a post.
- **When:** Wednesday, February 10, 2027 or later. Combo Switcher uses the January thread on January 4 and Product Hunt on January 26, so this is more than two weeks from both. 5 minutes.
- **Rules:** [live page](https://www.reddit.com/r/macapps/about/rules), read from a [copy dated 2026-12-20](https://rankhog.com/subreddits/macapps). "The App Pile: one entry per dev per month", so zmenu uses up February. Entries need the Problem, Comparison and Pricing labels. The main feed is closed to us because zmenu is not notarized.
- **Also read:** the thread's own text, which I could not open.
- **Image:** `images/aerospace-window-dark.png`, if images are allowed

```text
**zmenu** (I'm the developer)

**Problem:** Mac shell scripts have no simple way to ask "which one?" in a window, the way dmenu and rofi do on Linux.

**What it does:** Pipe a list into zmenu, type a few letters, press Enter, and your pick goes back to the script. I use it for things like switching git branches or jumping to a window:

    git branch --format='%(refname:short)' | zmenu | xargs git switch

**Comparison:**

- choose does the same basic job and is in Homebrew's main repository. zmenu also has a streaming mode where a script can change the list while the window is open, and it can remember the last search for each menu.
- dmenu-mac is a full app launcher with its own hotkey that can also read lists from scripts, and it is notarized. If you mostly want a launcher, use that one.

**Pricing:** Free and open source (MIT). Tips are optional. https://latentbyte.com/products/zmenu

**Before you install:**

- It is NOT notarized by Apple.
- It installs through Homebrew: brew install latentbyte/tap/zmenu
- Needs macOS 13 or later, Apple silicon or Intel. I've only tested it on macOS 27 with Apple silicon.
- It has no hotkey of its own. You bind your script in skhd, AeroSpace, Hammerspoon or similar.
- It's for people who write scripts. There is no settings window.

AI tools helped write the code and draft this entry.
```

Change "I use it for" and "I've only tested" if they aren't true for you.
