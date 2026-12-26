# AeroSpace Goodies page

- **Where:** a pull request to `docs/goodies.adoc` in <https://github.com/nikitabobko/AeroSpace/blob/main/docs/goodies.adoc> (press the pencil). It appears on <https://nikitabobko.github.io/AeroSpace/goodies>.
- **When:** Saturday, January 2, 2027 or later. 10 minutes.
- **Rules, read 2026-12-26:** the page says "Do you have a cool automatization, AeroSpace integration, or workflow? Feel free to open an issue or pull request to add it to this list!" [CONTRIBUTING](https://github.com/nikitabobko/AeroSpace/blob/main/CONTRIBUTING.md) says "read the room!" and that contributions become MIT licensed. No AI rule found.
- **Chance:** uncertain. A similar entry, Spacelist, was merged in a day in January 2026. But five Goodies or docs requests from July to December are still open, and the maintainer has written that "sometimes people submit PRs to add apps that I don't want to endorse". That is why this entry is a working tip, not an ad.
- Don't announce zmenu in their Discussions. There is no category for it.

Add this just before the `[#popular-apps-ids]` line:

```adoc
[#fuzzy-search-windows]
== Jump to any window by typing part of its name

link:https://github.com/hamidzr/zmenu[zmenu] is a dmenu-like menu for macOS (`brew install latentbyte/tap/zmenu`).
This binding lists the windows of all workspaces and focuses the one you pick.

.~/.aerospace.toml
[source,toml]
----
[mode.main.binding]
    alt-p = '''exec-and-forget row=$(aerospace list-windows --all --format '%{workspace}  %{app-name}  %{window-title}  #%{window-id}' | zmenu --prompt 'Go to window' --no-custom-selection) && aerospace focus --window-id "${row##*#}"'''
----
```

Pull request title:

```text
Goodies: add fuzzy window search with zmenu
```

Pull request text:

```text
Adds a binding that lists the windows of all workspaces in a searchable menu and focuses the picked one.

I'm the author of zmenu. It's free and MIT licensed, and not notarized by Apple. AI tools helped write this snippet and text.
```

**Try it before you send it.** The command was tested with a stand-in for the focus step, and on real `list-windows` output with AeroSpace 0.23.0. Nobody has pressed the hotkey, because that would have taken over your screen.
