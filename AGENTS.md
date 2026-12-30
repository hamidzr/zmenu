# Repository Guidelines

## Project Overview & Requirements

- zmenu is a native macOS AppKit menu selector replacing Go gmenu. It reads items from stdin or IPC and prints the accepted selection to stdout.
- Requires macOS, Zig 0.17.0, and Xcode Command Line Tools for Apple SDK headers.
- Objective-C bindings come from the pinned `loftafi/zig-objc` fork revision in `build.zig.zon` (Zig 0.17 support pending upstream `mitchellh/zig-objc#36`); AppKit and Foundation are system frameworks. Fetched packages live in gitignored `zig-pkg/`.
- Primary consumer is combo-switcher, which drives zmenu over IPC (`--ipc-only`) and maps selections by item `id`.

## Project Structure & Module Organization

- `src/main.zig` parses configuration and dispatches to GUI or terminal mode; `src/zmenuctl.zig` is the IPC client entry point.
- `src/app.zig` orchestrates AppKit setup. `src/app/` separates state, Objective-C classes/callbacks, views, filtering/selection logic, helpers, and streamed updates.
- `src/terminal.zig` provides interactive terminal mode: `decodeKey` turns tty bytes into keys (escape sequences, bare Esc after a 100 ms wait, UTF-8 sequences as one code point; backspace removes a whole code point) and `Session` drives a `menu.Model` with the configured search options, so ranking, selection and accept match the GUI. It draws on the alternate screen; `restoreTty` undoes screen and tty modes from both defers and the HUP/INT/QUIT/TERM handler, so anything printed for the user goes after it.
- `src/cli.zig` and `src/cli/` handle arguments, environment variables, config files, and path resolution; `src/config.zig` defines settings and defaults.
- `src/accept.zig` decides what accepting prints (selection, first match, custom query, IPC payload) as plain testable Zig.
- `src/menu.zig` owns menu items and the model; `src/search.zig` and `src/search/` implement matching and scoring.
- Protocol v3 (see `IPC_PROTOCOL.md`) lives in plain modules: `menu.zig` (rows, docs, scopes, template expansion), `calc.zig`, `template.zig` (`{q}` / `{result}`, prefix remainder), `scope.zig`, `row_text.zig` (label plus subtitle attributed-string mapping), `layout.zig` (window, detail width, header with counter and spinner), `display.zig` (list/loading/empty states, counter text). Model rows (`Row{item, expanded}`) are what the list shows, selects, numbers and accepts; template rows are expanded per refilter into `row_arena`. Each item gets a folded `Doc` (label, subtitle, keywords) once on arrival, so keystrokes do not allocate per label. Highlight ranges are computed on label and subtitle separately.
- `src/ipc.zig` defines IPC messages and socket paths; `src/app/updates.zig` queues stdin/IPC updates for the GUI thread using `std.Io.Mutex`; a push wakes the main queue (`dispatch_async_f`, coalesced by an atomic flag) which drains in `callbacks.drainUpdates`, so there is no polling timer. `updates.applyDrained` applies a drain to the model exactly as if each message ran in queue order (a set drops everything queued before it; prepends stack) and is unit tested.
- `src/cache.zig` persists query/selection state; `src/pid.zig` enforces a single instance per menu ID with an flock held on the pid file for the process lifetime (contents are informational). Remove the IPC socket before releasing the lock; the next instance may bind as soon as the pid file is gone.
- `src/exit_codes.zig`: 0 accept, 1 error (including empty stdin), 2 user cancel (Esc, focus loss). Older docs saying Esc exits 1 are stale.
- `src/io_compat.zig` and `src/time_compat.zig` centralize I/O and clock helpers.
- `build.zig` and `build.zig.zon` define the Zig build configuration and dependencies.
- `justfile` provides shorthand commands for common workflows.
- `ops/lb-app-manifest.yaml` owns the latentbyte.com product page copy (title, description, status, audiences, tagline). Check with `lb app validate` and the read-only `lb app plan`; `lb app apply` is a production write that needs operator approval. Omitting `description` or `status` clears or unpublishes on apply.
- Build artifacts land in `zig-out/` with cache data in `.zig-cache/`.
- `README.md` documents runtime behavior and CLI options; `IPC_PROTOCOL.md` defines framing and item schema; `docs/KEYBINDINGS.md` lists key handling.
- `TODO.md` is the live gmenu-parity backlog. `PLAN.md`, `GMENU_V1_PLAN.md`, and `docs/ZMENU_IPC_ONLY_REQUIREMENTS.md` are historical planning/parity inventories; verify against code before trusting them. `tasks/lessons.md` holds project lessons.
- `docs/adr/` records architecture decisions (0001: stay on AppKit, no GPUI or cross-platform port).

## Build, Test, and Development Commands

- `just deps`: fetch Zig package dependencies into `zig-pkg/` (`zig build --fetch`).
- `zig build` / `just build`: build both `zmenu` and `zmenuctl` into `zig-out/bin/`.
- `zig build run` / `just run`: build and launch the GUI; supply newline-separated stdin unless using `--ipc-only`.
- `just dev`: launch with sample stdin items.
- `zig build test`: run search and streamed-update tests. `just test` also runs `scripts/terminal_screen_test.py` (headless, private pty; needs python3), which checks terminal mode restores the screen and tty modes on every exit path.
- `just fmt`: format `src/` with Zig; `just check`: `zig fmt --check src/` plus `zig build test` (tests are intentionally part of `check` here; both are fast and headless).
- `just install`: ReleaseFast build of both binaries straight into `~/.local/bin/` (`--prefix ~/.local`); `zig-out/` stays the debug dev build. Run after changes to refresh installed copies.
- `just snapshot`: dev-only offscreen render to `zig-out/snapshots/*.png` (dark and light, query, no-results, loading, IPC icons, and the v3 cases: subtitle/detail rows, calc, prefix, fallback, scope, ranking, loading spinner). It never shows or activates a window (activation policy Prohibited, no `orderFront`, no socket or pid file), so it is safe to run without stealing focus; read the PNGs to verify UI changes. Driven by `ZMENU_SNAPSHOT=<out.png>` plus optional `ZMENU_SNAPSHOT_IPC=<file>` (one IPC JSON message), `ZMENU_SNAPSHOT_SELECT=<n>`, `ZMENU_SNAPSHOT_APPEARANCE=light|dark`, `ZMENU_SNAPSHOT_ACTIONS=1` (open the Cmd+K panel), `ZMENU_SNAPSHOT_ACTIONS_SELECT=<n>`, `ZMENU_SNAPSHOT_CONFIRM=<mods|1>` (accept once to show the confirm prompt; the v3-footer, v3-panel and v3-confirm cases use `samples/snapshot_v3_actions.json`); code in `src/app/snapshot.zig`, samples in `samples/snapshot_*`, runner `scripts/snapshot.sh`. Vibrancy renders empty offscreen, so a solid approximation is painted behind the content; real blur, screen placement and clicks are not covered.
- `just visual`: capture/compare a UI snapshot; `UPDATE_SNAPSHOT=1` refreshes the baseline.
- `just bench`, `just render-bench`, and `just startup-bench`: process, rendering, and external-launch keyboard benchmarks respectively.
- `just clean`: remove `zig-out/`, `.zig-cache/`, and `bin/`.
- `just dist`: ReleaseSafe arm64 + x86_64 tarballs (`zmenu-<ver>-darwin-{arm64,amd64}.tar.gz`) and `SHA256SUMS` in `zig-out/dist/`; local only. `just release [--source] [--dry-run]` tags, builds them and writes the tap formula (prebuilt by default, `--source` for the zig-build formula); it prints the upload command and never uploads. `build.zig` pins `macos_min` (13.0); the formula's `depends_on macos:` follows it.

## Coding Style & Naming Conventions

- Use Zig standard formatting (`zig fmt src/`) and 4-space indentation; format build files when changing them.
- Prefer `camelCase` for locals and functions, `PascalCase` for types, and `SCREAMING_SNAKE_CASE` for constants.
- Keep functions small and focused; avoid large monolithic `main` blocks as features expand.
- Preserve allocator ownership across menu items and update queues. Main/GUI lifetimes use arenas; AppKit interop uses an autorelease pool and explicit retention where needed.

## Testing Guidelines

- Use Zig `test` blocks. `build.zig` only has two test roots: `src/search.zig` (pulls in `src/search/`) and `src/updates_test.zig`, whose `test { _ = @import(...); }` block lists every other plain-Zig module with tests (CLI, config paths, cache, pid, IPC, menu model, accept). Tests in other files do not run unless imported from a root; add the import there (or a new root in `build.zig`). Both roots link libc.
- Tests that touch env vars or the filesystem use `src/test_env.zig`: `Guard` snapshots/restores vars, `set`/`unset` panic on failure, and `Scratch` gives a per-process `/tmp/zmenu-<name>-test-<pid>` dir (so concurrent test runs don't collide) that is deleted afterwards.
- Test roots cannot import AppKit/objc code; keep testable logic in plain Zig modules.
- Prefer small, focused tests around text input handling and event flow.
- Visual tests use `scripts/visual_test.sh`, sample input, and `samples/visual_baseline.png`; they require macOS Accessibility and Screen Recording permissions.
- Focus-changing GUI and keyboard-injection tests remain paused at the user's request. Resume only when explicitly requested; see `docs/STARTUP_PERFORMANCE.md`. Compilation, static checks, and headless tests may continue.

## Commit & Pull Request Guidelines

- Commit history uses short lowercase summaries, recently often with conventional prefixes (`fix:`, `docs:`, `ui:`); describe behavior changes plainly.
- PRs should include a brief summary, how to run/verify (`zig build run`), and any screenshots or recordings if the UI changes.

## Configuration & Runtime Tips

- Settings precedence is CLI flags > `GMENU_*` environment variables > config file > defaults.
- Config filename is `config.yaml`. Lookup prefers menu-scoped files, then base files under `~/.config/gmenu/`, `~/.gmenu/`, and the platform/XDG config directory; see `src/cli/paths.zig` for exact order.
- CLI `--menu-id` selects the config namespace before environment overrides are applied. `--init-config` writes defaults and exits.
- Config parsing (`src/cli/config_file.zig`) is a hand-rolled flat key/value YAML subset, not a full YAML library; quoted values keep `#`; unquoted, a `#` starts a comment, except a hex color as a color key's value and, in text values, a `#` with no space before it. snake_case/camelCase aliases live in `config_key_variants`.
- Adding a setting touches `src/config.zig` (default), `src/cli/args.zig`, `src/cli/env.zig` (`GMENU_*`), and `src/cli/config_file.zig`; keep aliases and precedence intact, update README.
- GUI search methods are `direct`, `fuzzy`, `fuzzy1`, `fuzzy3`, and `default` (`fuzzy`). Regex and `exact` modes are unsupported.
- Numeric selection defaults to `auto`, enabling shortcuts for at most nine filtered items; a query ending in a digit disables shortcuts. Preserve legacy `no_numeric_selection` aliases.
- Classic stdin input is limited to 16 MiB; followed stdin skips lines exceeding 64 KiB. `--auto-accept` accepts a singleton immediately in classic mode, waits for EOF in `--follow-stdin`, and stays disabled in `--ipc-only`. It takes a lone real match, never a lone typo suggestion (`menu.Model.autoAcceptable`, shared by the GUI and terminal mode).
- IPC v2/v3 uses `<length>\n<json-payload>` frames, with a 1 MiB payload limit and `set`/`append`/`prepend` commands. Sockets are `zmenu.<menu_id>.sock` (or `zmenu.sock`) under `TMPDIR`, falling back to `TMP`, `TEMP`, then `/tmp`.
- IPC sockets start only in `--follow-stdin` or `--ipc-only` mode. IPC-only acceptance prints the stored JSON item with `query` (and `arg`/`result` on template rows) spliced in by `accept.spliceFields`. Item payloads are re-serialized from `std.json.Value`, so unknown fields survive; the typed `ipc.Item` is parsed from that payload on the GUI thread. A JSON parse of a line that is freed afterwards needs `.allocate = .alloc_always`, or strings alias freed memory.
- `action`, `actions` and `confirm` are live. Plain modules: `src/mods.zig` (modifier flags, canonical `ctrl+alt+shift+cmd` form), `src/confirm.zig` (two-step accept state, 4s window), `src/actions.zig` (which actions an item declares, footer hint segments), `src/action_panel.zig` (Cmd+K panel as a second `menu.Model` of synthetic rows over a copy of the item). UI wiring is in `src/app/callbacks.zig` (modified Return in `performKeyEquivalent:` and `control:textView:doCommandBySelector:`, Cmd+K, Esc), `src/app/logic.zig` (accept, panel, confirm) and `src/app/views.zig` (footer, prompt row). Modified accept only fires when the selected item declares an action with exactly those mods; otherwise NSBeep. Output gains `mods`. `AppState.view()` is the panel model while the panel is open; IPC updates keep going to the main model.
- `src/usage.zig` is the opt-in usage event (ADR 0001 in the analytics repo): off unless `share_usage` / `GMENU_SHARE_USAGE` / `--share-usage`; never when `DO_NOT_TRACK` or `CI` is set. Events `app-active` (once per UTC day, day kept in `<cache>/gmenu/usage-last-active`) and `item-selected`, slug `zmenu`, surface `cli`, sent by a detached `/usr/bin/curl`, never retried. Debug builds send `debug: true`. Tests inject a recording transport; keep it free of AppKit/build_options.
- Icons use optional absolute file/app bundle paths and require `--show-icons`; stdin labels are plain text.
- Query/selection caches live under `XDG_CACHE_HOME/gmenu/` or, on macOS, `~/Library/Caches/gmenu/`, scoped by menu ID.
- Use a Terminal to run `zig build run` if you need to see stdout output.
