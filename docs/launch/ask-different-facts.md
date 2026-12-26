# Ask Different: facts only

**Write this yourself.** Stack Overflow bans AI-written answers, and I could not open Ask Different's own policy (the site blocks scripts). Don't paste anything below except the commands.

- **Where:** <https://apple.stackexchange.com/questions/312016/is-there-a-gui-fuzzy-finder-like-rofi>
- **When:** Monday, December 28, 2026 or later. 10 minutes.
- **Why:** someone asks for exactly what zmenu does. On 2026-12-26 it had 9,114 views and one answer, [choose](https://github.com/chipsenkbeil/choose) (accepted, 15 votes). People still find it through search.
- **Read first:** [promotion rules](https://apple.stackexchange.com/help/promotion) and [AI policy](https://apple.stackexchange.com/help/gen-ai-policy). Say that you made zmenu. An answer that hides this can be deleted as spam.
- Answer once. Don't add the same answer to other questions.

## Facts

- The question wants a Mac tool that reads lines, lets you search them in a window, and prints the pick, with full control from a script. Its example is `ls | rofi | xargs vlc`.
- The same thing with zmenu: `ls | zmenu | tr '\n' '\0' | xargs -0 open -a VLC`. This form also handles file names with spaces.
- Install: `brew install latentbyte/tap/zmenu`. Free, MIT, macOS 13 or later, Apple silicon and Intel.
- Not notarized by Apple.
- Exit code 0 is a pick, 2 is a cancel, 1 is an error such as empty input.
- What it adds over plain picking: if you start zmenu with `--follow-stdin` or `--ipc-only`, `zmenuctl` can change the list while the window is open (not in `--terminal` mode). Also, each menu can remember its last search (`--menu-id`).
- `choose` already answers the question and is in Homebrew's main repository. Say so. [dmenu-mac](https://github.com/oNaiPs/dmenu-mac) reads lists from scripts too, and is notarized.
- Source: <https://github.com/hamidzr/zmenu>
