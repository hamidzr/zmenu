# zmenu

zmenu is a fast, native dmenu alternative for macOS: a fuzzy menu in the spirit of dmenu, rofi and choose. Pipe a list into it, pick an item in a popup search window, and the choice comes back on stdout. It is written in Zig against AppKit, starts in tens of milliseconds, and also takes live item updates over a local socket. The same menu powers [Combo Switcher](https://latentbyte.com/products/combo-switcher?utm_source=zmenu&utm_medium=github&utm_campaign=crosslink), a keyboard-first window switcher and app launcher for macOS.

![zmenu window with fuzzy-matched rows, icons, subtitles and an action footer](docs/images/zmenu.png)

Product page: [zmenu on Latent Byte](https://latentbyte.com/products/zmenu?utm_source=zmenu&utm_medium=github&utm_campaign=website). zmenu replaces [gmenu](https://github.com/hamidzr/gmenu), the earlier Go version, and reads the same `GMENU_*` settings and config files.

## Install

With Homebrew (prebuilt for Apple silicon and Intel, macOS 13 or later, no Zig or Xcode tools needed):

```bash
brew install latentbyte/tap/zmenu
```

Installed [Combo Switcher](https://latentbyte.com/products/combo-switcher?utm_source=zmenu&utm_medium=github&utm_campaign=crosslink) with Homebrew? Its formula already includes zmenu, so skip this step. Homebrew won't install both, because each one ships a `zmenu` binary.

zmenu is not notarized by Apple, but a Homebrew install starts without a macOS security warning, so there is nothing to approve on first run.

From a checkout, with [Zig](https://ziglang.org/download/) 0.17 and [just](https://github.com/casey/just):

```bash
git clone https://github.com/hamidzr/zmenu
cd zmenu
just install                    # optimized build of zmenu and zmenuctl into ~/.local/bin
```

Make sure `~/.local/bin` is on your `PATH`. Without `just`, run `zig build -Doptimize=ReleaseFast --prefix ~/.local`.

## Quick start

```bash
printf "alpha\nbravo\ncharlie\n" | zmenu                         # prints the picked line
git branch --format='%(refname:short)' | zmenu | xargs git switch  # branch switcher
app=$(ls /Applications | sed 's/\.app$//' | zmenu) && open -a "$app"  # app launcher
```

Exit codes tell a script what happened: 0 when an item was accepted, 2 when the user pressed Esc or clicked away, 1 on errors such as empty stdin. Bind any of these to a hotkey (skhd, Hammerspoon, Raycast script, BetterTouchTool) for a keyboard launcher. More ready-made scripts are in [examples](examples).

## Settings

Flags cover one run (`zmenu --help` lists them and the keys). To keep a setting, put it in `~/.config/gmenu/config.yaml`, or in `~/.config/gmenu/<menu-id>/config.yaml` for menus started with `--menu-id <menu-id>`. A menu's own file is used instead of the base file, not on top of it. The folder is named after gmenu, zmenu's predecessor. `zmenu --init-config` writes the file with every default. It will not overwrite an existing one. A few lines are enough:

```yaml
prompt: Go to
search_method: fuzzy
selection_color: "#3b82f6"
```

Input piped in without `--follow-stdin` can be up to 16 MiB; larger input stops with `zmenu: stdin is larger than 16 MiB`.

## What it does
- Reads menu items from stdin (one per line). If stdin is empty, it exits with a non-zero code.
- Opens a native window with a search field and a list of items.
- Typing filters the list with a tokenized, case- and accent-insensitive fuzzy match (`cafe` finds Café; every match is listed unless you set `--limit`). Ranking prefers an exact label, then a label prefix, then word-start matches and acronyms (`vsc` finds Visual Studio Code), then scattered letters; ties keep the order the client sent. A window row (IPC `kind: "window"`) whose app name is exactly the query ranks above longer labels that start with it; status and warning rows (`kind: "status"`) are listed after the other matches. If there are no matches, it falls back to Levenshtein distance suggestions unless disabled.
- Enter prints the selected (default top) item to stdout and exits 0; Esc clears a non-empty query; Esc on an empty query cancels with a non-zero exit code. Enter with no matches prints the typed text; with nothing typed, in `--ipc-only`, or with custom selection off it beeps and keeps the menu open.
- While a streaming source (`--ipc-only`, `--follow-stdin`) has sent nothing yet the list shows a dim "Loading..." line; a query with no matches shows "No results". Neither is a row, so nothing is selectable, counted or acceptable.
- Matched characters in each row are drawn bold and accent-tinted (bold only on the selected row); matching text is found with the same rules as ranking.
- Up/Down/Tab/Shift+Tab, Ctrl+N/P and Ctrl+J/K move the selection (wrapping). PageUp/PageDown move a page; Cmd+Up/Cmd+Down jump to the first/last item; Home/End do the same while the query is empty.
- Clicking a row accepts that item; the search field keeps keyboard focus.
- Cmd+1 to Cmd+9 accept the corresponding item; the first nine rows show a dim command-key hint (the command symbol plus the digit). `numeric_selection_mode: off` turns them off and removes the column.
- Ctrl+L clears the query.
- IPC items can declare `action` (plain Enter label), `actions` (alternates with `mods`, such as Cmd+Enter) and `confirm`. Cmd/Alt/Shift/Ctrl+Enter accepts only when the selected item has an action with exactly those modifiers (otherwise a beep) and the output gains `mods`. A footer bar lists the Enter action, up to two alternates and `Cmd+K Actions`. Cmd+K opens an action panel for the selected item (Enter runs the chosen row, Esc or Cmd+K goes back). `confirm` needs a second Enter within 4 seconds, with the prompt shown in the row.
- A pid file in the temp dir, flock-held for the process lifetime, prevents multiple instances per menu id; a crash releases it.
- When `menu_id` is set, the last query + selection are stored under `~/Library/Caches/gmenu/<menu_id>/cache.yaml` (or `$XDG_CACHE_HOME/gmenu/` when that is set). Cache dir is created 0700 and cache.yaml / pid files 0600.
- With a `menu_id` and no initial query, the menu opens with the last query already typed. `--no-restore-query` (`restore_query: false`, `GMENU_RESTORE_QUERY=false`) starts empty instead. `--auto-accept` never fires on a restored query; it waits until you edit it.

## Run from a checkout
Provide stdin, then launch the app:

```bash
printf "alpha\nbravo\ncharlie\n" | zig build run
```

If you run without stdin, zmenu exits with an error.

### Config + CLI
Supported flags: `--help/-h`, `--version/-V`, `--menu-id/-m`, `--initial-query/-q`, `--restore-query`, `--no-restore-query`, `--search-method/-s`, `--preserve-order/-o`, `--limit`, `--levenshtein-fallback`, `--no-levenshtein-fallback`, `--auto-accept`, `--accept-custom-selection`, `--no-custom-selection`, `--unique/-u`, `--no-unique`, `--terminal`, `--follow-stdin`, `--ipc-only`, `--numeric-selection-mode`, `--no-numeric-selection`, `--show-icons`, `--title/-t`, `--prompt/-p`, `--min-width`, `--min-height`, `--max-width`, `--max-height`, `--row-height`, `--field-height`, `--padding`, `--numeric-column-width`, `--icon-column-width`, `--alternate-rows`, `--background-color`, `--list-background-color`, `--field-background-color`, `--text-color`, `--secondary-text-color`, `--selection-color`, `--corner-radius`, `--no-vibrancy`, `--vibrancy=`, `--share-usage`, `--no-share-usage`, `--init-config`, `--render-bench`, `--startup-profile`.
Environment overrides are listed under [Environment variables](#environment-variables).
Rounded corners (14pt) and a translucent adaptive (`popover`) vibrancy material are on by default; disable
with `--no-vibrancy` or set `corner_radius`/`vibrancy` in the config file.
Theme colors accept hex strings like `#RRGGBB` or `#RRGGBBAA`. Empty/`none`/`default` (the default for every color) uses dynamic system colors: the selection follows the accent color, text follows Light/Dark mode, and the window switches with the system appearance. Size tuning is available via `field_height`, `padding`, and the column width settings.
`--auto-accept` fires immediately in classic mode, waits for stdin EOF in `--follow-stdin`, and stays disabled in `--ipc-only` because that stream never naturally closes. It never fires on a query restored from the cache until you edit it, nor on a typo suggestion: a lone guess waits for Enter.
A bad setting stops startup with exit 1 and one stderr line naming its source, such as `zmenu: --padding: needs a value` or `zmenu: <path> line 3: alternateRows: expected true or false ..., got "maybe"`. Unknown flags (for example `--folow-stdin`) only print a `zmenu: ignoring unknown flag` warning, so callers can pass flags a given build does not know. Config files and `GMENU_*` variables written for older releases keep working too: a size outside 0 to 100000 is pulled to the nearest limit, and a known key without its colon or a bad `GMENU_LIMIT` or `GMENU_SHARE_USAGE` is ignored, and terminal mode set alongside a streaming mode only stops startup when both are flags. Each prints a warning line.


### Environment variables
Settings precedence is CLI flags > `GMENU_*` env > config file > defaults. Read in
`src/cli/env.zig`; defaults come from `src/config.zig`. Invalid values abort startup with a message naming the variable, except sizes out of range and a bad `GMENU_LIMIT` or `GMENU_SHARE_USAGE`, which only warn.
Booleans accept `true/false`, `1/0`, `yes/no`, `on/off` (case-insensitive). Colors accept
`#RRGGBB` or `#RRGGBBAA`; empty, `none`, or `default` clears the color to the system default.
Sizes are floating-point points.

| Variable | Meaning | Default |
| --- | --- | --- |
| `GMENU_TITLE` | Window title | `gmenu` |
| `GMENU_PROMPT` | Search field placeholder (terminal mode prompt) | `Search` |
| `GMENU_MENU_ID` | Menu ID (letters, digits, `-`, `_`, `.`; max 64; no leading dot) for cache, PID lock, and IPC socket names. Applied after config load, so only `--menu-id` selects the scoped config file | empty |
| `GMENU_INITIAL_QUERY` | Prefilled query | empty (cached last query when a menu ID is set) |
| `GMENU_RESTORE_QUERY` | Start from the cached last query when a menu ID is set and no initial query is given; auto-accept never fires on it | `true` |
| `GMENU_TERMINAL_MODE` | Use terminal mode instead of the GUI | `false` |
| `GMENU_FOLLOW_STDIN` | Keep reading stdin and stream new items | `false` |
| `GMENU_IPC_ONLY` | Ignore stdin; take items over IPC and print the JSON item on accept | `false` |
| `GMENU_UNIQUE` | Drop items with duplicate labels (stdin and IPC updates) | `false` |
| `GMENU_MIN_WIDTH` | Initial window width, capped by max width | `800` |
| `GMENU_MIN_HEIGHT` | Initial window height, capped by max height and snapped to whole rows | `450` |
| `GMENU_MAX_WIDTH` | Max window width (`0` disables the cap) | `1920` |
| `GMENU_MAX_HEIGHT` | Max window height (`0` disables the cap) | `1080` |
| `GMENU_ROW_HEIGHT` | Result row height | `34` |
| `GMENU_FIELD_HEIGHT` | Search field height | `44` |
| `GMENU_PADDING` | Window padding | `14` |
| `GMENU_NUMERIC_COLUMN_WIDTH` | Numeric shortcut column width | `40` |
| `GMENU_ICON_COLUMN_WIDTH` | Icon column width | `46` |
| `GMENU_ALTERNATE_ROWS` | Alternating row backgrounds | `false` |
| `GMENU_CORNER_RADIUS` | Window corner radius | `14` |
| `GMENU_VIBRANCY` | Translucent `popover` vibrancy background | `true` |
| `GMENU_BACKGROUND_COLOR` | Window background color | system (follows Light/Dark) |
| `GMENU_LIST_BACKGROUND_COLOR` | Result list background color | system (follows Light/Dark) |
| `GMENU_FIELD_BACKGROUND_COLOR` | Search field background color | system (follows Light/Dark) |
| `GMENU_TEXT_COLOR` | Primary text color | system (follows Light/Dark) |
| `GMENU_SECONDARY_TEXT_COLOR` | Secondary text color | system (follows Light/Dark) |
| `GMENU_SELECTION_COLOR` | Selected row highlight | system accent color |
| `GMENU_SEARCH_METHOD` | `direct`, `fuzzy`, `fuzzy1`, `fuzzy3`, or `default` (= `fuzzy`) | `fuzzy` |
| `GMENU_PRESERVE_ORDER` | Keep input order instead of sorting matches by score; typo suggestions still come after real matches, in input order too | `false` |
| `GMENU_LEVENSHTEIN_FALLBACK` | Add edit-distance matches when fewer than 3 results match | `true` |
| `GMENU_AUTO_ACCEPT` | Accept a single item automatically (see `--auto-accept` notes above); never a typo suggestion | `false` |
| `GMENU_ACCEPT_CUSTOM_SELECTION` | Enter with no matches prints the typed query (not in `--ipc-only`) | `true` |
| `GMENU_NUMERIC_SELECTION_MODE` | `on`, `off`, or `auto` (shortcuts only when at most 9 items match) | `auto` |
| `GMENU_NO_NUMERIC_SELECTION` | Legacy alias: true sets mode `off`, false sets `on`; `GMENU_NUMERIC_SELECTION_MODE` wins if both are set | unset |
| `GMENU_SHOW_ICONS` | Show the item icon column | `false` |
| `GMENU_LIMIT` | Max matching rows (`0` = no limit) | `0` |
| `GMENU_SHARE_USAGE` | Anonymous usage counts, see [Usage counts](#usage-counts-opt-in) | `false` |

### IPC + dynamic items
Started with `--follow-stdin` or `--ipc-only`, the zmenu window listens on a local Unix socket for dynamic item updates. Without one of these flags, or in `--terminal` mode, there is no socket and `zmenuctl` can't reach it. Protocol v2 accepts an optional
absolute file or app bundle path in `icon`; `--show-icons` enables its workspace icon column.
Use `zmenuctl` to send `set`, `append`, or `prepend` commands to a running instance, here one started with `zmenu --menu-id demo --ipc-only`:

```bash
printf "alpha\nbravo\n" | zmenuctl --menu-id demo set --stdin
zmenuctl --menu-id demo append "charlie"
echo '{"v":3,"cmd":"set","items":[{"id":"a","label":"A"}]}' | zmenuctl --menu-id demo --json
```

`--json` reads one raw protocol message from stdin, checks that it parses, and sends it unchanged.

`zmenu --version` prints `zmenu <version>` (for example `zmenu 0.1.0`, from `build.zig.zon`; a git checkout that is not exactly at the clean `v<version>` tag adds build metadata such as `0.1.0+19.g5afd330` or `.dirty`) and a line `ipc-protocol 3`, the IPC protocol version this build speaks (a client such as combo-switcher doctor can check compatibility). It exits before any AppKit setup.

Protocol v3 adds optional subtitle, detail and keywords text, kinds with search scopes, calc, prefix and fallback template rows, and a loading flag; see `IPC_PROTOCOL.md`.

IPC-only selection mode ignores stdin and prints the full JSON item on accept:

```bash
zmenu --menu-id demo --ipc-only
```

Example stdout:

```json
{"id":"window:123","label":"Safari — Docs","icon":"/Applications/Safari.app"}
```

### Compatibility notes
- Search methods supported: `direct`, `fuzzy`, `fuzzy1`, `fuzzy3`, `default` (`default` matches `fuzzy`). Regex or `exact` modes are not implemented.
- The config filename is `config.yaml` in the standard gmenu config locations; `gmenu.yaml` is not read.
- Default window bounds are `800x450` with max `1920x1080` (override via config/env/flags).
- Default row height is `34`, field height `44`, icon column `46`, numeric column `40`; tune via
  `row_height`, `field_height`, `icon_column_width`, and `numeric_column_width`.
- Every color defaults to a system color: the selection highlight follows the macOS accent color
  and the rest follow Light/Dark mode. Set a hex value to pin one.

### Migration from Go gmenu
- Copy your existing `config.yaml` into the same gmenu config locations; ensure `search_method` is one of the supported values above.
- If you previously used `exact` or `regex`, switch to `direct` or `fuzzy` since zmenu does not implement regex search.
- Numeric selection defaults to `numeric_selection_mode: auto`. In the GUI it always shows Cmd+1..9 hints on the first nine rows; in terminal mode (plain digits) it enables them only when results are `<= 9` and the query does not end in a digit.
- Set `numeric_selection_mode: on` to always enable numeric shortcuts, or `off` to always disable them.
- `no_numeric_selection` and `GMENU_NO_NUMERIC_SELECTION` are still supported as legacy on/off aliases.
- Terminal mode (`--terminal`) draws on the terminal's alternate screen and puts your screen back when it closes (also on Ctrl-C or a kill signal, though not `kill -9`); only the pick goes to stdout. It filters and ranks like the GUI (`--search-method`). Up/Down, Tab/Shift-Tab and Ctrl-N/P move the selection, Home/End and PageUp/PageDown jump (clamped), Enter accepts it, digits pick a hinted row, Ctrl+L clears the query, and Esc or Ctrl-C cancels (exit 2). It also honors the query cache (restores the last query with a menu id, saves query and selection on accept) and `--auto-accept` on a singleton, never on a typo suggestion or on a restored query until you edit it.

## Development

`just check` runs formatting checks and tests, `just snapshot` renders the UI offscreen to `zig-out/snapshots/` without taking focus.

### Visual regression
`just visual` captures a snapshot of the UI using `scripts/visual_test.sh`. The first run writes
`samples/visual_baseline.png`; set `UPDATE_SNAPSHOT=1` to refresh the baseline. The script relies
on macOS Accessibility + Screen Recording permissions to capture the window.

### Spawn benchmark
`just bench` (or `scripts/bench_spawn.sh`) measures cold spawn-to-accept latency with hyperfine.
It feeds a single item so `--auto-accept` fires without user interaction. Note this exits before
`app.run()`, so it is a process-init/filter floor, not paint-to-visible.

### Render benchmark
`just render-bench` (or `scripts/render_bench.sh`, `COUNT=2000` by default) measures table
reload + paint cost. It runs `zmenu --render-bench`, which shows the window, types the first
item's label one character at a time (filter + reload + paint per keystroke), accepts the item,
and exits. It prints per-keystroke stats plus spawn-to-window time, and times the whole flow
with hyperfine when available. The table is view-based (`tableView:viewForTableColumn:row:` and
a custom `NSTableRowView`), so `selection_color` draws the row highlight.

### Startup keyboard benchmark
`just startup-bench` (or `scripts/startup_bench.sh`) sends real keyboard events at fixed offsets
from process launch and checks the complete query. An owned test window catches early keys.
Requires existing macOS Accessibility and event-posting permissions.
Use `--binary "$(command -v zmenu)" --ready --accept --profile` to test the installed executable,
or `--mode ipc --ipc-items` to include dynamic item delivery through `zmenuctl`.
`zmenu --startup-profile` logs timestamp-only startup stages to stderr, including the first
accepted text change. See [startup measurements and limits](docs/STARTUP_PERFORMANCE.md).

## Usage counts (opt-in)

Off by default. To turn them on, set `share_usage: true` in `config.yaml`, set `GMENU_SHARE_USAGE=1`, or pass `--share-usage` (`--no-share-usage` turns them off for one run).

When on, zmenu tells us once a day that it was used and counts each completed selection. Each report is a single request to `growth.lbyte.app` that is never retried. The body holds only `{slug, surface, event, version}`: the product, the platform (`cli`), the event name and the zmenu version. Requests carry no ids, and nothing from your menus (queries, items or output) is sent. Debug builds mark their events as test events.

If `DO_NOT_TRACK` or `CI` is set in the environment, zmenu never sends, even when turned on. The only thing it keeps on disk is the date of the last daily report, in `<cache dir>/gmenu/usage-last-active`. Sending runs through `/usr/bin/curl`.

## Support

zmenu is free. If it saves you time, you can [support us](https://latentbyte.com/support-us?app=zmenu&utm_source=zmenu&utm_medium=github&utm_campaign=support) with a tip.

## License

[MIT](LICENSE)
