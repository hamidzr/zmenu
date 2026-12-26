# Launch kit: zmenu

Drafted 2026-12-26 and checked that day against release 0.1.1 and the live product page. Nothing here has been posted or sent. You post by hand, from your own accounts.

Goal: more people who script their Mac find zmenu and install it. Baseline on 2026-12-26: 16 downloads of 0.1.1 from the Homebrew tap (11 Apple silicon, 5 Intel), our own installs included, and 2 GitHub stars.

## If you do only one

Answer the [Ask Different question](ask-different-facts.md). Someone there asks for exactly this tool, 9,114 views so far, and the only answer is a competitor. You write it yourself, in about 10 minutes.

## Order

| # | Earliest day | Place | Your time | Draft |
| --- | --- | --- | --- | --- |
| 1 | Mon 2026-12-28 | Ask Different, **facts only** | 10 min, you write it | [ask-different-facts.md](ask-different-facts.md) |
| 2 | Tue 2026-12-29 | awesome-mac | 10 min | [lists.md](lists.md#1-awesome-mac) |
| 3 | Wed 2026-12-30 | open-source-mac-os-apps and awesome-zig | 10 min for both | [lists.md](lists.md#2-open-source-mac-os-apps) |
| 4 | Sat 2027-01-02 | AeroSpace Goodies page | 10 min | [aerospace-goodies.md](aerospace-goodies.md) |
| 5 | Sun 2027-01-17 | Terminal Trove | 10 min | [terminal-trove.md](terminal-trove.md) |
| 6 | Sun 2027-02-07 | AlternativeTo | 5 min | [alternativeto.md](alternativeto.md) |
| 7 | Wed 2027-02-10 | r/macapps, App Pile thread | 5 min | [reddit-macapps-app-pile.md](reddit-macapps-app-pile.md) |
| 8 | Wed 2027-02-17 | r/commandline, **facts only** | 20 min, you write it | [commandline-and-hn-facts.md](commandline-and-hn-facts.md#rcommandline) |
| 9 | Wed 2027-02-24 | Show HN, **facts only** | 20 min, you write it | [commandline-and-hn-facts.md](commandline-and-hn-facts.md#show-hn) |

zmenu is at r/macapps more than two weeks after Combo Switcher's launches there (January 4) and on Product Hunt (January 26). It does not use Product Hunt or r/dataisbeautiful.

## Settle these first

1. **Example scripts.** Six are in [examples](../../examples/README.md) on this branch. The posts work without them. Once they are on `main`, you can link <https://github.com/hamidzr/zmenu/tree/main/examples> in 1, 8 and 9.
2. **Notarization.** zmenu isn't notarized, and the product page doesn't say so. The drafts do. Homebrew doesn't quarantine formula downloads, so macOS shows no warning. A line on the page would be fairer.
3. **The AI line.** Drafts that need it say AI tools helped. The text part is true. Correct the code part if it's wrong.
4. **Combo Switcher users** already have zmenu, and Homebrew won't install both.
5. **Live updates on the product page.** The FAQ says to start zmenu with `--menu-id` and then use `zmenuctl`. In 0.1.1 that fails: it also needs `--follow-stdin` or `--ipc-only`. Fix the page before people arrive.

## Facts every draft uses

- Free, with optional tips. MIT. No account.
- `brew install latentbyte/tap/zmenu` installs prebuilt `zmenu` and `zmenuctl`. The published files match the checksums in the formula.
- macOS 13 or later, Apple silicon and Intel. I ran the Apple silicon build on macOS 27 only.
- 0.1.1 has no network code. Optional usage counts, off by default, are on `main` and will come with the next release. After that, don't write "never goes online".

## The example scripts

Each was run with the released 0.1.1 by typing a search and pressing Enter in `--terminal` mode. Git and tmux were real. Opening apps, connecting over SSH, copying and focusing a window were replaced by stand-ins, so nothing changed on your Mac. Also tested: cancelling, zmenu missing, tmux names with a dot or close to an existing one, a tag named like a branch, quoted SSH hosts, and accented or Chinese text without a locale set. Not tested: real hotkeys, and picking in the popup window itself.

## How to see what worked

```sh
gh api repos/latentbyte/homebrew-tap/releases --jq '.[].assets[] | select(.name | startswith("zmenu")) | [.name, .download_count] | @tsv'
```

Write the numbers down before each step and a week after. For visits, look at `/products/zmenu` by referrer in [Umami](https://q.latentbyte.com).

## Images

Drawn offscreen by zmenu 0.1.1 itself, with made-up entries: [windows, dark](images/aerospace-window-dark.png) and [git branches, light](images/git-branch-light.png). The one in the README is [docs/images/zmenu.png](../images/zmenu.png).

## Left out, and why

| Place | Reason | Read |
| --- | --- | --- |
| r/opensource | "All AI-generated content is low-effort and ban worthy." It also dislikes accounts that only promote | Copy, 2026-11-28 |
| r/MacOS | Saturdays only, and only "reputable, established GitHub repositories". We have 2 stars. Try again after Show HN | Copy, 2026-12-11 |
| r/macapps main feed | Needs a notarized app | Copy, 2026-12-20 |
| Ziggit (Zig forum) | "We don't want AI participation". Write it yourself if you want to show the AppKit work there | Live |
| Lobsters | Invitation needed, and no self-promotion in the first 70 days | Live |
| dev.to | AI-assisted articles should not "promote any business, program, or course (including your own)" | Live |
| Raycast script commands | Asks for few dependencies, and Raycast has its own lists | Live |
| yabai Discussions | Has a "Show and tell" section, but we have no tested yabai script | Live |
| awesome-cli-apps (agarrharr) | The repository is archived | Live |
| awesome-cli-apps-in-a-csv | Lists terminal programs and warns of long delays | Live |
| r/zig, r/unixporn | I could not read their rules | |
