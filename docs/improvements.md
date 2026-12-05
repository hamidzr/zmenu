# Improvement rounds

Newest first. Each round ranks evidence-backed findings, fixes the top items one commit each with an
independent review, and leaves the rest below the cutline with a recommended action.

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
