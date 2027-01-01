# Improvement rounds

Newest first. Each round ranks evidence-backed findings, fixes the top items one commit each with an
independent review, and leaves the rest below the cutline with a recommended action.

## 2027-01-02: ranking round (macOS, headless)

Focus: the row the user means is on top. Each problem was reproduced with a
failing test or a probe over invented items. No window was shown.

1. **A window of the typed app ranked under a title that merely starts with the
   name** (search). For `slack`, a tab titled "Slack status page" came first and
   the Slack windows, which name the app only in their subtitle, came after.
   `google chrome` and `terminal` did the same. On a `kind: "window"` item a
   query that is exactly the subtitle now ranks above labels that start with it;
   a label that is the whole query stays first, also for several words. Only
   windows, so a folder or site name in another subtitle changes nothing. A
   label that is a query of several words now ranks above longer labels that
   start with it, on any item, as one word already did. Done in `e6391a4` and a
   review follow-up.
2. **A status row ranked above real items** (search). For `ta`, a "Tabs missing"
   warning came first and took Enter. While a query is typed, `kind: "status"`
   rows are now listed after the other matches, unless the query is their whole
   label. Done in `79abbf2` and a review follow-up.

A keystroke over 200k items (ReleaseFast; nine queries; median of 7
alternating runs against the base) changes by -22% to +7%. Status rows were
laid out five ways: none, 3 spread out, the first 50,000, every 4th item, and a
random 25%.

Checked, no change:

- A long query in the window: the search field scrolls to the caret while typing
  (probed offscreen with the same field settings) and the list stays. A restored
  long query shows its start, selected, so typing replaces it.
- The first-run messages listed under earlier cutlines (settings errors, unknown
  flags, Enter with no match, install line) are fixed already.

Below the cutline:

3. **Part of an app name is not enough** (`slac` still lists the longer title
   first). Recommended: leave it; a partial subtitle is a weak signal.
4. **A window whose app name has more words than were typed** (`chrome` for
   "Google Chrome") ranks as before. Recommended: leave unless it comes up.
5. **The other search methods** (`direct`, `fuzzy1`, `fuzzy3`) have no app-name
   rule. Recommended: leave; `fuzzy` is the default.

## 2026-12-27: app round (macOS, headless)

Focus: startup, large-input filtering, first use after install. Terminal mode
was driven in a detached tmux and a pty; no window was shown.

1. **Long lines pushed the query off screen in `--terminal`** (bug). Rows wrap
   but the list counts one line each: in 40x12, five long paths hid the search
   line and rows 1 to 3. Autowrap is now off while rows are drawn, and a long
   query or prompt (which still wraps, so typing stays visible) takes rows from
   the list. Impact high,
   effort small, risk low (the last column shows the line's last character).
   Done in `5ed9ef6`, `5ffdabd`, plus the review follow-up.
2. **Cancel printed `SearchInput cancelled`** (`src/terminal.zig`, prompt glued to
   the message). Done in `06ec8fa`.
3. **`--help` listed no keys and no config path.** Done in `dabadbd`.
4. **README never gave the config path or the 16 MiB stdin limit**, and the app
   launcher one-liner ran `open -a ""` after Esc. Done in `e0ef6df`.

Speed, ReleaseFast, 200k path-like lines: read 19 ms, model 10 ms, a keystroke
1 to 35 ms (terminal mode 26 to 41 ms including drawing). Offscreen start to
model ready: 66 ms for 3 lines, 100 ms for 200k; about 42 ms is AppKit's app
init. GUI peak memory at 200k lines (7 MB input): 330 MB. No change made.

Below the cutline:

5. **Homebrew still ships 0.1.1**, without the fixes made since. Recommended:
   release 0.1.2 after this round lands.
6. **`just search-bench` can fail** (251 ms against 250 ms on one case in this
   round, 172 ms at worst in review): it times
   `filterIndices`, which the app does not call, over one page per label. The
   same input takes 4 ms through `menu.Model`. Recommended: point the benchmark
   at the model.
7. **`--terminal` clears the visible screen** and leaves it cleared. Recommended:
   draw on the alternate screen so the terminal comes back as it was.

## 2026-12-23: improve round (macOS, headless)

Focus: search and ranking, then choosing the wrong item, then settings that do
not stick. Each bug was reproduced with a failing test before its fix. Three
independent review passes; their findings are folded in as follow-up commits.
No window was shown, so AppKit behavior needs the live check in item 8.

1. **Non-Latin and decomposed text was missed** (search). Folding covered only
   Latin-1 and Latin Extended-A: lowercase Cyrillic or Greek missed capitalized
   labels, `ha noi` missed its Vietnamese spelling, `cafes` missed a label with
   a separate accent mark. Table printed by `scripts/fold_pairs.py`. Done in
   `7246a56`, `2761c9f`.
2. **Typo suggestions could outrank a real match** (search). With `fuzzy1` a
   long label's real match scores below -1, so `raport` came first for
   `report`. Done in `9337a95`.
3. **An update moved the selection between same-named items** (wrong accept).
   Id-less items were found again by label alone, so Enter returned another
   item's payload. The anchor follows the item index; after a `set` it uses the
   position among same-named rows. Done in `b47b114`, `af57b53`, `c2292b0`.
4. **An unreachable exclusive scope hid its items for good** (search, in
   `21e2617`). Done in `2e0df5a`.
5. **A typo in a longer query found nothing** (search). `chorme` suggested
   Google Chrome, `google chorme` did not. In such queries numbers are never treated as typos.
   Done in `bf81cd3`, `4a56f08`, `049ae42`.
   Such suggestions show only when Enter has no use for the typed text: no fallback
   rows, and custom selection off or `--ipc-only`.
6. **Unquoted hex colors and `C#` were cut in the config file** (settings).
   `text_color: #112233` was silently ignored. Done in `000d254`, `aae21d9`,
   `d9ef70a`.
7. **The calculator showed float noise** (wrong result). `0.1+0.2-0.3` gave
   5.55e-17. Values carry an error bound. Done in `9e8eedd`, `09ff1f3`,
   `c00615f`, `bc96368`. 40,000 random sums against exact fractions: 17,796 wrong
   before, 1,798 after, none newly wrong in that sample. The cost: a real
   difference below about 1e-6 can now show 0, such as `1000000+2^-33-1000000`.

Load time and memory: 200k items load into the model in 6.5 ms, a keystroke
filters them in 9 to 20 ms, peak 117 MB. Nothing worth fixing found.

Below the cutline:

8. **Live check**. Highlighting and the selected row while items stream in were
   checked offscreen on the real table, with updates pushed from another thread:
   same-named items, a burst of 200 appends and prepends, a shrinking and an
   empty `set`, accented labels. No problem found. Still open: a look at a
   focused menu while typing.
9. **A typo suggestion hides fallback rows and custom selection**, since both
   need zero matches. Recommended: keep fallback rows visible under suggestions.
   Product call.
10. **`--auto-accept` can take a lone typo suggestion** (from reading the code).
    Fixed after the round: a lone suggestion stays listed and waits for Enter.
11. **Accepting a label over 64 KiB loses the restored query**: `cache.load`
    fails with StreamTooLong. Rare; recommended: do not store such a selection.
12. **Malformed unquoted colors (`text_color: #abc`) are ignored silently**,
    while the flag reports an error. Recommended: report them; it would stop
    configs that load today.
13. **Not folded**: capitals of other scripts such as Armenian; decomposed
    letters outside Latin, Greek, Cyrillic, Korean and Japanese, such as Arabic
    with a separate hamza.

## 2026-12-16: Ember improve round 3 (Linux host, plain-Zig modules)

Focus: bugs and broken functionality after round 2, each reproduced with a
failing test or scratch probe before the fix. Plain suite ran in the same
scratch copy with the macOS-only stat code in `ipc.zig`/`pid.zig` stubbed;
both test roots pass (68 search, 306 other), `zig fmt --check src/` clean on
the real worktree. Above the cutline, in rank order:

1. **A moved selection reset to the top on meta-only updates** (ui-ux).
   `applyFilterKeepSelection` only kept the selection when an item mutation
   had captured an anchor; an IPC scope/loading message (or an update with no
   surviving items) reaches it with `moved` set and no anchor, so the chosen
   row jumped to 0. It now captures the anchor before refiltering. Evidence:
   probe selecting row 2, setting scopes and calling
   `applyFilterKeepSelection` left selected at 0 though the item was still
   present; regression test in `src/menu.zig`. Done in `ec40bad`.
2. **Confirm keys aliased duplicate rows and NUL-separated ids** (safety).
   `confirm.keyOf` hashed id plus an optional NUL+arg concat, so an item id
   `ab\u0000c` without an arg and a template row with id `ab` and arg `c`
   had the same key; panel rows and id-less list rows with the same label
   also shared a key, letting a pending confirmation carry to a different row
   and accepting it on one Enter. `keyOfRow` now frames lengths and takes a
   row ordinal; `state.rowKey` passes the item index for id-less rows
   (including action panel rows). Evidence: key equality probe and new tests
   in `src/confirm.zig`. Evidence: the old hash input for both colliding
   rows is the same bytes (`ab` + NUL + `c`). Done in `135b377`.
3. **`--limit` showed the uncapped match count in the header counter**
   (reliability). With 30 items and `--limit 5` the list showed 5 rows while
   the counter read `30 / 30`: `Model.match_count` recorded all matches
   instead of the limited `regular` rows. It now reports the shown rows.
   Evidence: probe printed `rows=5 match_count=30 total=30`; regression test
   in `src/menu.zig` includes a scoped case. Done in `78e3b22`.
4. **A NUL in a scope label truncated the counter** (reliability). Scope
   labels come from IPC JSON and go to AppKit as a C string; `counterText`
   copied them raw, so `a\u0000b` ended the label early and hid the counts.
   NUL now becomes U+FFFD inside the 40-byte label budget. Evidence: probe of
   `display.counterText("a\0b", 3, 4)` returned bytes containing 0; test and
   long-label budget check in `src/display.zig`. Done in `6608d6f`.
5. **Terminal auto-accept cleared the tty even though no menu was drawn**
   (ui-ux). `session` skipped `render` for an auto-accepted singleton but
   still wrote `ESC[2J ESC[H` to `/dev/tty`, wiping the caller's terminal.
   The clear now runs only for an interactive menu. Evidence: pty probe under
   `script` with `--auto-accept` and one item emitted the clear before the
   pick; after the fix it emits only the pick, while interactive accept still
   clears after drawing. Done in `af75d34`.

Probes that found nothing: `rank.tokenPositions`/`tokenScore` invariant over
64 random labels x 200 random tokens and `score.sahilmPositions`/
`sahilmScore` invariant over 2,000 random pairs (0 mismatches both).
Terminal changes also passed the pty scratch-binary checks described above.
macOS remains the place to re-verify the Objective-C build and AppKit layer
with `just check` and `just snapshot`.

Below the cutline:

6. **Action-only items cannot open the Cmd+K panel** (`src/action_panel.zig`).
   `Panel.create` rejects items with no `actions` list while
   `actions.isActionable` and IPC_PROTOCOL describe the panel as primary
   action plus one row per action. Product call whether a primary-only item
   should open it; no AppKit test root on this host.
7. **`calc.evaluate` trims only space and tab, not CR/LF** (`src/calc.zig`).
   A trailing newline in an argv/config initial query skips calculation;
   normally typed input cannot contain one, so left as a small cleanup.
8. **Over-long CSI sequences leave their final byte as a typed key**
   (`src/terminal.zig`). `decodeCsi` stops at 16 bytes and returns `.none`
   without consuming the terminating byte, which can then be typed as a
   character; malformed keyboard input only.

## 2026-12-13: Ember improve round 2 (Linux host, plain-Zig modules)

Focus: new evidence-backed bugs after the 2026-12-12 round, each reproduced
with a failing test (or a scratch-built binary probe for zmenuctl) before
the fix. Plain suite ran in a scratch copy with the macOS-only stat code in
`ipc.zig`/`pid.zig` stubbed (283 -> 298 tests); `zig fmt --check src/` clean;
search-bench under budget on this host. Above the cutline, in rank order:

1. **Terminal mode dropped documented keys** (ui-ux). Ctrl+L, Home/End and
   PageUp/PageDown all decoded to `.none` while the GUI documents them, so
   a long terminal query could only be erased one char at a time. Evidence:
   `decodeKey` in `src/terminal.zig` had no byte-12 or CSI `5~`/`6~`/`H`/`F`
   handling. Done in `0c11611` (plus follow-up `0e0a1e5`: CSI parameter
   overflow past the kept bytes panicked slicing the buffer).
2. **Config line with a known key but no colon was silently ignored**
   (reliability). `title Menu` did nothing (round 1 below-cutline #10).
   Now only lines starting with a known key (snake or camel) error with
   `expected 'key: value'` and the line named; stray text stays forgiving.
   Done in `e435760`.
3. **`GMENU_LIMIT` was never read** (reliability). `--limit` and the `limit` config
   key existed but the env layer skipped it, breaking the documented
   CLI > env > config precedence for that one setting. Done in `83775f7`.
4. **`--init-config` omitted the `limit` key** (dx). Every other accepted
   key was written with its default. Done in `ba1588e`.
5. **`--help` omitted accepted flags** (dx). `--restore-query`,
   `--accept-custom-selection`, `--levenshtein-fallback` and `--vibrancy=`
   were parsed but only their `--no-` forms were listed (round 1 #12).
   A test now pins the documented set. Done in `b0fa790`.
6. **Calc nesting budget was half its documented value** (reliability).
   `max_depth = 48` but each parenthesis level spends two units (expr +
   unary), so 24 nested parens already failed. Budget is now 96 frames.
   Evidence: probe evaluating 23 vs 24 nested parens. Done in `289ab6b`.
7. **zmenuctl rejected `--menu-id=`/`--socket=` and silently dropped argv items
   mixed with `--stdin`** (dx). The `=` forms work in zmenu but were read
   as the command here (`unknown command '--menu-id=demo'`); items next to
   `--stdin` vanished. Verified end-to-end against a scratch socket server
   (zmenuctl has no unit-test root; it needs the build_options module).
   Done in `5fcb809`.
8. **`--terminal` with `--follow-stdin`/`--ipc-only` silently ignored the
   streaming flags** (reliability). Terminal mode won dispatch in `main.zig`
   and then read classic stdin, so `--ipc-only --terminal` produced the
   unpiped-stdin error. The combination now fails at config parse with one
   line naming both modes. Done in `f32372e` (message-prefix nit in `d678ae3`).
9. **Terminal mode ignored the query cache and `--auto-accept`** (reliability).
   `Session` used only the flag initial query, never restored or saved the
   cache, and had no auto-accept. Restore/save now mirror the GUI, including
   never auto-accepting on a restored query until it is edited. Done in `ee6165c`.
10. **Embedded NUL bytes ended drawn text early at several producers**
    (reliability). `row_text.compose` substituted U+FFFD but template
    expansion, confirm prompts, IPC subtitle/detail, footer labels and
    stdin/IPC labels did not, so a `\u0000` in client text truncated rows,
    prompts and hints at the NUL when AppKit read them as C strings.
    Found by a randomized expand fuzz; fixed per producer. Done in
    `c222edc`, `677eb0e`, `7c69ae4`, `76a2001`, `3078d62`.
11. **IPC protocol doc paraphrased the default confirm prompt** (docs).
    Fixed to describe the glyph text actually shown. Done in `ccb01f0`.

Probes that found nothing: 3,000 randomized Model operations with invariant
checks, 2,800 mutated IPC payloads through `handleIpcPayload`/`applyDrained`,
300 random-byte cache round-trips, 2,000x5 search invariant iterations,
highlight range validity over curated labels/queries, fold table verified
against Unicode data, and the search bench (all cases under the 250 ms
budget on this host). Terminal changes also passed a 9-case pty end-to-end
run (Debug scratch binary): Enter/End/Home/PageDown/Ctrl+L picks,
auto-accept singleton and restored-query behavior, cache restore+save.
The same binary built ReleaseSafe panics in `tcgetattr` on this Linux host
- the pre-round code does too, so it is a zig 0.17.1/Linux artifact, not a
regression; macOS remains the place to re-verify with `just check`.

Below the cutline:

12. **`--` is a no-op separator, not a terminator** (`src/cli/args.zig`).
    Flags after `--` still parse; an existing test encodes this on purpose,
    so changing it needs a product call, not a drive-by.
13. **Pre-existing `mods`/`arg`/`result` fields survive a plain Enter**
    (`src/accept.zig`). Unchanged from round 1 #11: deleting client fields
    conflicts with the preserve-unknown-fields rule.
14. **Unknown flags only warn** (2026-12-05 item 2). Unchanged product call
    on gmenu compatibility.
15. **zmenuctl has no unit tests** (dx). Its argument parsing is only
    reachable through `main` with the `build_options` module. Recommended:
    wire a test root in `build.zig` providing that module if parsing grows.
16. **GUI/AppKit layer not exercised on this host** (coverage). `src/app/`
    was skimmed only; run `just check` and `just snapshot` on macOS before
    merging this branch to cover the Objective-C build.

## 2026-12-12: Ember improve round (Linux host, plain-Zig modules)

Focus: bugs reachable from plain-Zig modules, each reproduced with a failing
probe test before the fix on this Linux host (the AppKit build cannot run
here; the full plain suite ran in a scratch copy with the macOS-only `lstat`
check in `ipc.zig` stubbed). Above the cutline, in rank order:

1. **Flag values are scanned as flags** (reliability). `args.hasFlag` and
   `findArgValue` walk every argument, so `--title --help` prints help,
   `--title --init-config` writes a config file, and `--title --menu-id x`
   loads config for menu `x` while `applyArgs` sets the title to `--menu-id`.
   Evidence: `src/cli/args.zig` `hasFlag`/`findArgValue`, called from
   `src/cli.zig` for `--help`/`--version`/`--init-config`/menu-id resolution.
   Impact medium, effort s, risk low. Done in `a8210ee` (plus `38719b6`).
2. **`direct`/`fuzzy1`/`fuzzy3` match the untrimmed query** (reliability).
   Blank checks, the fuzzy token search and the Levenshtein fallback use the
   trimmed query, but the other methods search with raw edge spaces, so a
   scope rest like `" gmail"` (or any padded query) matches nothing under
   `direct`. Evidence: `src/search.zig` `matchTexts` passes `query` to those
   methods and `trimmed` to the rest. Impact medium, effort s, risk low.
   Done in `f50366d`.
3. **Confirm expiry boundary disagrees with confirm acceptance**
   (reliability). `request` accepts a second Enter at exactly the deadline
   (`now <= deadline`) while `expire` clears the pending state at the same
   instant (`now >= deadline`), so the timer and the key path disagree on
   the boundary millisecond. Evidence: `src/confirm.zig` `request`/`expire`.
   Impact low, effort s, risk low. Done in `da2cd11`.
4. **Moving down from no selection skips the first row** (ui-ux).
   `moveSelection` clamps the base with `@max(selected, 0)`, so from the
   no-selection state (-1, reachable after a click outside the rows) Down
   lands on row 1 instead of row 0, while Up wraps to the last row.
   Evidence: `src/menu.zig` `moveSelection`. Impact low, effort s, risk low.
   Done in `106b8f2`.
5. **Footer key spans could run past the truncated text** (reliability).
   `actions.render` computed span lengths from the full key glyphs even when
   the buffer cut them off, and an empty buffer panicked on `buf.len - 1`.
   A long IPC action label could push a span past the footer string, which
   AppKit rejects. Evidence: probe over `src/actions.zig` `render` with
   small buffers and a 600-byte label. Impact medium, effort s, risk low.
   Done in `00e0a80`.
6. **Non-UTF-8 text stringified to JSON as a byte array** (reliability).
   std.json emits invalid UTF-8 strings as number arrays, so a non-UTF-8
   query (argv/env initial query) produced `"query":[255,...]` on accept,
   and zmenuctl sent labels from stdin/argv the server then could not parse
   back as strings. Evidence: probe output `{"query":[169,1,195,...]}` from
   `accept.spliceFields`; e2e socket capture after the fix shows a string
   with U+FFFD. New shared `io_compat.sanitizeUtf8`. Impact medium, effort
   s, risk low. Done in `8e34c26` (ownership correction in `76b156f`).
7. **Cache values with invalid UTF-8 loaded back with stray quotes**
   (reliability). A value needing the quoted (JSON) form was written with
   raw invalid bytes, failed to parse on load, and came back including the
   quotes and escapes. Evidence: randomized save/load probe over
   `src/cache.zig`. Impact low, effort s, risk low. Done in `e33d723`.
8. **`fuzzy1`/`fuzzy3` loose matches were never highlighted** (ui-ux).
   Highlight only knew the substring case for those methods, so a row found
   by subsequence search (the common case) drew no matched characters,
   against the README claim that highlighting follows ranking. Evidence:
   probe: 7/7 fuzzy1 and 5/5 fuzzy3 matches unhighlighted on curated cases.
   `score.sahilmPositions` exposes the scored alignment; fuzzy3 mirrors
   `fuzzyContainsConsec`. Impact medium, effort m, risk low (highlight
   only; matchers unchanged). Done in `d90a140`.

Review nits from independent review of the above: done in `76b156f`
(zmenuctl stdin items must own their bytes after sanitizing, a zero delta
from no selection stays put, phantom zero-length footer spans dropped,
test gaps for the doc-haystack padded query and mods/result sanitizing)
and `487a9aa` (fuzzy1 highlight is exactly the scored alignment with no
substring shortcut, a no-op move does not set `moved`, zmenuctl does not
abandon a duplicate when sanitizing).

9. **Stale scope state after an items update** (reliability). `reindex`
   rebuilt candidates/templates but left `scoped`/`active_scope` pointing
   at the old items, so `counterTotal()` could exceed the new item count
   until the next filter (the GUI refilters first, so this was latent).
   Evidence: randomized Model probe asserting `counterTotal() <= items.len`
   after every operation. Impact low, effort s, risk low. Done in `14d7f77`.

Below the cutline:

10. **Config lines without a colon are silently ignored**
   (`src/cli/config_file.zig` `applyConfigContents`). A typo like
   `title Menu` does nothing instead of naming the line. Making it an error
   could break existing files with stray text lines, so this needs a product
   call. Recommended: error on a non-empty, non-comment line with no colon
   that starts with a known key word.
11. **Pre-existing `mods`/`arg`/`result` fields in an IPC payload survive a
   plain Enter** (`src/accept.zig` `spliceFields`). Already recorded
   2026-12-07; `IPC_PROTOCOL.md` says `mods` is absent for plain Enter, but
   deleting client fields conflicts with the preserve-unknown-fields rule.
   Recommended: leave unless a client trips on it.
12. **`--help` omits a few accepted flags** (`--restore-query`,
   `--accept-custom-selection`, `--levenshtein-fallback`, `--vibrancy=`).
   Copy-only; listed for a docs pass.

## 2026-12-07: bug-only round (terminal mode, settings, cache, highlight)

Focus (operator batch): bugs only, after the drain-order and terminal UTF-8 tasks. Ran on macOS
(arm64): unit tests, pseudo-terminal runs of the built binary (`--terminal` with piped items, keys
written to the pty master; no windows), and headless CLI probes. A read-only subagent swept the
plain modules (`accept`, `template`, `calc`, `confirm`, `row_text`, `actions`, `scope`, `display`,
`cli/`, `cache`, `search/`), fuzzing `matchRanges` and `calc` without finding crashes.

### Done

1. **Bare Esc never cancelled `--terminal` on macOS** (reliability). Done in `220cb5a`. Evidence:
   a pty run sending only Esc hung until killed, with both the installed build and HEAD; macOS
   `poll()` on a `/dev/tty` fd returns POLLNVAL at once (checked in a pty child: poll answered
   revents 32 in 0 ms, select waited the full 100 ms), so `byteWithin` fell into a blocking read.
   The timed read now uses VMIN=0/VTIME. After: Esc exits 2, arrows (CSI and SS3) still move.
2. **C1 controls in labels reached the tty** (security, terminal). Done in `c9759e3`. Evidence:
   `printable()` replaced only C0 and DEL, so a stdin label with U+009B (CSI) or U+009D (OSC) was
   written raw; the prompt line echoed the query unfiltered. Now C1, non-UTF-8 bytes and the
   prompt line all go through the filter; tests in `terminal.zig`, pty run shows `bad?31mred`.
3. **`--init-config` wrote `alternate_rows: true`** while the default is false (reliability).
   Done in `2365bd5`. Every value in the template now comes from `config.defaults()`, and a test
   loads the generated text back and expects exactly the defaults.
4. **Direct-mode highlight ignored smart case** (ui-ux). Done in `afd4eb7`. Query `Alpha` on
   `alpha Alpha` matched the second word but highlighted the first.
5. **Restored query lost edge spaces** (reliability). Done in `142c032`. The cache trimmed values
   on load, so a saved scope prefix `g ` came back as `g`; a selection with a line break split
   into extra cache lines. Such values are now written as JSON strings and unquoted on load.
6. **`nan`/`inf` sizes and signed hex colors were accepted** (reliability). Done in `0c61f0c`.
   `--padding nan`, `GMENU_PADDING=inf` and `--text-color '#+f+f+f'` passed validation; a shared
   `parse.parseNumber` and a hex-digit check now reject them with the usual one-line error.

### Below the cutline

7. **`mods` already in an item payload survives a plain Enter** (`accept.spliceFields`). Only a
   client that puts its own top-level `mods` field in an item sees it. Recommended: leave as is
   unless a client trips on it.
8. **No repeatable pty check in the repo.** The terminal checks above used a throwaway Python pty
   harness. Recommended: add a `scripts/terminal_pty_check` with the Esc, arrow, UTF-8 and C1
   cases if `--terminal` keeps getting fixes.

## 2026-12-05: first run and install, env edge cases

Focus (operator batch): first-run and install path. Ran on macOS (arm64): headless CLI probes with
a scratch `HOME`, `just snapshot`, and a clean-tap `brew install` (see 2026-12-02 items 10-11).

### Done

1. **Empty or relative `XDG_CONFIG_HOME` crashed every launch** (reliability, first run). Done in
   `426c1d1`. Evidence: `XDG_CONFIG_HOME= zmenu` panicked in debug builds (`accessAbsolute` assert
   via `src/cli/paths.zig` `findConfigPath`, exit 134), and the release build read
   `./gmenu/config.yaml` from the cwd instead (a cwd file with a bad key made it exit
   `InvalidConfigKey`). The same applied to `XDG_CACHE_HOME` and `HOME` for the cache and config
   dirs. Now `io_compat.getEnvAbsolutePathOwned` treats empty or relative values as unset, as the
   XDG spec says; tests in `paths.zig` and `cache.zig`. Impact medium, effort s.

### Below the cutline

2. **Unknown flags only warn, then the menu opens** (`zmenu --bogus` prints
   `ignoring unknown flag` and runs). A typo such as `--ipc-onyl` silently changes behavior.
   Recommended: keep the warning for gmenu-era flags but exit 1 for flags no version ever had;
   needs a product call on gmenu compatibility.
3. **Relative `TMPDIR` reaches the pid and socket code unchecked** (`src/ipc.zig` `tempDir`).
   Left as is because Combo Switcher's `pkg/usertmp` must compute the same path; fix both together
   if it ever shows up in practice.
4. **Homebrew 0.1.0 still predates the 12-02 and 12-04 fixes** (bare `--version`, `stdin is empty`
   with no pipe hint). Covered by the release task `wi_6t4c9z50`.

## 2026-12-04: install to first use

Focus (operator): install-to-value. Ran on macOS (arm64); headless probes only, no GUI launches.
Same-day batch work outside this round: help/hint product links (`878a34d`), macOS 13 deployment
target (`6b787b8`), prebuilt tarballs + no-Zig formula generator (`5cc61d6`).

### Done

1. **Pid-file failures always say "another instance is running"** (reliability, first use). Done in
   `d9433db`. Evidence: `src/app.zig` and `src/terminal.zig` caught every `pid.create` error with the
   same line and no next step; a live `$TMPDIR/zmenu.pid` repro printed it with nothing to act on.
   Now `menu 'x' is already open; pick or Esc it first` (no menu id: also suggests `--menu-id`), and
   other failures print the real error. Shared helper `pid.createErrorMessage` with a test.
   Impact medium, effort s.
2. **`zmenuctl --version` was an unknown command; usage pointed at a repo-only file** (dx, support).
   Done in `435d22c`. Evidence: `zmenuctl --version` exited 1 with usage; the `--json` example read
   `samples/snapshot_v3_actions.json`, absent from brew installs. Now prints
   `zmenuctl <ver>` + `ipc-protocol N`, and the example is an inline message (checked against
   `validateRaw`) plus a start-the-menu line and protocol link. Impact low-medium, effort s.

### Below the cutline

3. **Second hotkey press while a menu is open fails silently** (ui-ux). From a hotkey daemon stderr is
   invisible, so the user sees nothing. Recommended: have the second launch focus the existing
   window over IPC instead of exiting 1. Effort m, needs GUI verification.
4. **README install line still warns about Xcode tools** (onboarding copy). Correct until the
   prebuilt formula ships; update with the publish follow-up `wi_xfq6ttsp`.
5. **Prebuilt binaries are ad-hoc signed** (install trust). Fine for Homebrew (no quarantine), but a
   direct-download tarball would hit Gatekeeper. Recommended: reuse Combo Switcher's release-cert
   signing in `scripts/dist.sh` if tarballs are ever linked outside the tap.

## 2026-12-02: first-run and broken user flows

Focus (operator): what ships product functionality or helps sell: first-run experience, onboarding,
install, broken user flows. Privacy, legal, compliance, and docs-only findings skipped.

Host limits: this round ran on Linux. The AppKit app cannot be built here (the zig-objc dependency
needs the Apple SDK at configure time), so `zig build`, `just check`, `just snapshot`, `just visual`
and `brew install` were not run. Verification used Zig 0.17.1 for `zig fmt --check`, the search test
root run natively, the `updates_test.zig` root and `zmenuctl` cross-compiled for aarch64-macos, and
Linux pty harnesses over scratch copies of the plain-Zig modules (with the macOS-only `lstat` check in
`ipc.zig` stubbed) to run the changed flows end to end before and after.

### Done

1. **Bare `zmenu` in a terminal hangs silently** (ui-ux, first run). Done in `4b86a7d`.
   Evidence: `src/menu.zig` `readItems` read stdin to EOF with a tty attached; a pty harness timed out
   (exit 124). Every new Homebrew user who types `zmenu` saw a frozen terminal. Now exits 1 with
   `zmenu: nothing piped in; try: printf 'a\nb\n' | zmenu  (zmenu --help for more)`. The catch-all
   "stdin is empty" also became per-error (empty, over 16 MiB, out of memory). Impact high, effort s.
2. **`--terminal` output unusable from scripts** (reliability, broken flow). Done in `389d3f1`.
   Evidence: `src/terminal.zig` wrote `ESC[2J ESC[H` to stdout before the label with no newline;
   no-match exited 0 with empty stdout; Ctrl-C and tty errors `std.process.exit`ed past
   `defer pid.remove`, leaving the pid file (pty harness confirmed all three). Now stdout is
   `label\n`, no match prints the query (custom selection on) or exits 1, and all exits restore
   termios and remove the pid file. Impact medium, effort s.
3. **`zmenuctl` misuse exits 0; send failures dump a stack trace** (reliability, dx). Done in
   `b07102c`. Evidence: `src/zmenuctl.zig` `return usage()` on missing/unknown command or a flag
   without a value printed usage to stdout and exited 0; no listener ended in `error: FileNotFound`
   plus a trace; payloads over 1 MiB were sent and silently dropped by zmenu
   (`src/app/updates.zig`). Now one stderr line and exit 1 for each. Impact medium, effort s.
4. **`--version` hides the release version** (support, listing). Done in `361ec19`.
   Evidence: `src/cli.zig` printed `zmenu` and `ipc-protocol 3` only. Now `zmenu 0.1.0` from
   `build.zig.zon` via `build_options`; the `ipc-protocol` line that combo-switcher doctor and the
   Homebrew formula test parse is unchanged. Impact medium, effort s.
5. **`--help` does not tell a new user what zmenu is or how to use it** (onboarding). Done in
   `4f33507`. Evidence: help opened with `zmenu (zig gmenu) usage: zmenu [flags]`, no example, no
   exit codes, and omitted `--limit`, `--no-custom-selection`, `--corner-radius`, `--no-vibrancy`.
   Now a description, three runnable examples, exit codes, and the settings sources. Impact medium,
   effort s.

### Below the cutline

Umbrella Mao task: `wi_rdner7kn`.

6. **Settings errors print raw Zig error names and unknown flags are silently ignored** (onboarding).
   `zmenu --padding` prints `zmenu: MissingValue`; a bad `GMENU_*` value or config key prints
   `InvalidBool` without naming the source; `zmenu --folow-stdin` is ignored. Recommended: name the
   flag, env var, or config key in the message; warn on stderr (not fail) for unknown flags, since
   consumers pass flags this build may not know. Effort m. Mao: `wi_78f2dx6h`.
7. **Enter with no matches gives no feedback in the GUI** (ui-ux). `src/accept.zig` returns `.ignore`
   under `--ipc-only` or with custom selection off and `src/app/logic.zig` does nothing. Recommended:
   `NSBeep` like the modifier mismatch path. Needs a Mac to verify. Mao: `wi_3j72pvk0`.
8. **A cached last query pre-filters every launch with `--menu-id`, with no opt-out** (ui-ux,
   product decision). `src/app.zig` restores `last_query`; with `--auto-accept` a cached query that
   matches one item can accept without input. Recommended: keep the default, add a
   `restore_query` setting (flag, env, config) and never auto-accept on a restored query.
   Mao: `wi_qad5sbpk`.
9. **`--terminal` keys**: arrow keys type `[A` into the query, Esc does not cancel, numeric hints are
   shown but dead, and matching ignores `--search-method`. Recommended: parse escape sequences
   (arrows move, bare Esc exits 2) and reuse the search module's ranking. Effort m.
   Mao: `wi_t0933p1p`.
10. **Homebrew install unverified end to end on a clean Mac** (install, conversion). The formula runs
   `zig build`, which fetches the zig-objc git dependency during the build. Recommended: on a clean
   Mac, `brew install latentbyte/tap/zmenu && brew test zmenu`; then cut 0.1.1 so brew users get
   this round's fixes (release is an operator call). Mao: `wi_4fztmzna`.
   Verified 2026-12-05 on a Mac with no tap or formula installed: `brew install
   latentbyte/tap/zmenu` built 0.1.0 from source (zig-objc fetched during `zig build`) and
   `brew test zmenu` passed. That 0.1.0 build predates this round, so its `--version` prints a bare
   `zmenu` and bare `zmenu` says `stdin is empty`; brew users get the fixes with the next release.
11. **Mac verification of this round**: run `just check`, `just build`, and `just snapshot` on macOS
   for the five commits above; none could run on the Linux host. Mao: `wi_4fztmzna`.
   Verified 2026-12-05 at `921ba36`: `just check`, `just build` and `just snapshot` pass, snapshots
   render, `zmenu --version` prints `zmenu 0.1.0+34.g921ba36`, and bare `zmenu` in a terminal
   prints the pipe hint.
12. **`--version` on a build from `main` after a release still shows the tagged version.**
   Recommended: bump `.version` right after each release, or append the git short sha at build
   time. Mao: `wi_5ds2qdyq`.
