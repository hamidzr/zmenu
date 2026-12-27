//! --help text and the product links the binary points at (printed only on --help or a
//! nothing-piped hint, never during a normal pick)
const std = @import("std");

pub const product_url = "https://latentbyte.com/products/zmenu?utm_source=zmenu&utm_medium=cli&utm_campaign=website";
pub const combo_switcher_url = "https://latentbyte.com/products/combo-switcher?utm_source=zmenu&utm_medium=cli&utm_campaign=crosslink";
pub const support_url = "https://latentbyte.com/support-us?app=zmenu&utm_source=zmenu&utm_medium=cli&utm_campaign=support";

pub const text =
    \\zmenu: a fast native fuzzy menu for macOS. Pipe lines in, pick one in a
    \\search window, and the choice is printed to stdout.
    \\
    \\Usage:
    \\  printf 'alpha\nbravo\n' | zmenu [flags]
    \\  git branch --format='%(refname:short)' | zmenu | xargs git switch
    \\  zmenu --menu-id demo --ipc-only     items arrive over IPC; prints the JSON item
    \\  zmenuctl --menu-id demo append alpha bravo   (from another shell)
    \\
    \\Exit codes: 0 accepted, 1 error (such as empty stdin), 2 cancelled (Esc, click away)
    \\Settings also come from GMENU_* env vars and ~/.config/gmenu/config.yaml
    \\(a menu's own ~/.config/gmenu/<menu-id>/config.yaml replaces it); --init-config writes one.
    \\
    \\Keys:
    \\  Enter                       Accept the selected row, or the typed text if nothing matches
    \\  Up/Down, Tab, Ctrl+N/P      Move the selection
    \\  Cmd+1..9                    Accept that row (--terminal: digits 1..9, up to 9 matches)
    \\  Cmd+K                       Actions for the selected item (IPC items that declare them)
    \\  Ctrl+L                      Clear the query
    \\  Esc                         Clear the query, then cancel (--terminal: cancel at once)
    \\
    \\Flags:
    \\  -h, --help                  Show this help text
    \\  -V, --version               Show the version and IPC protocol version
    \\  -m, --menu-id <id>           Menu ID namespace
    \\  -q, --initial-query <text>   Pre-filled search query
    \\      --restore-query          Start from the cached last query (default, with --menu-id)
    \\      --no-restore-query       Start empty instead of the last query (with --menu-id)
    \\  -t, --title <text>           Window title
    \\  -p, --prompt <text>          Prompt text
    \\  -s, --search-method <name>   direct|fuzzy|fuzzy1|fuzzy3|default
    \\  -o, --preserve-order         Preserve match order
    \\      --limit <n>              Max matching rows (default 0, no limit)
    \\      --levenshtein-fallback   Enable edit-distance fallback (default)
    \\      --no-levenshtein-fallback Disable Levenshtein fallback
    \\      --auto-accept            Auto accept when final single match
    \\      --accept-custom-selection Enter with no match accepts the typed query (default)
    \\      --no-custom-selection    Enter with no match accepts nothing
    \\      --terminal               Terminal mode
    \\      --follow-stdin           Keep running and append stdin
    \\      --ipc-only               Ignore stdin and wait for IPC updates
    \\  -u, --unique                 Drop duplicate rows by label
    \\      --no-unique              Allow duplicates (default)
    \\      --numeric-selection-mode <mode> off|on|auto
    \\      --no-numeric-selection   Disable numeric shortcuts
    \\      --show-icons             Show icon hint column
    \\      --min-width <px>         Minimum window width
    \\      --min-height <px>        Minimum window height
    \\      --max-width <px>         Maximum window width
    \\      --max-height <px>        Maximum window height
    \\      --row-height <px>        Table row height
    \\      --field-height <px>      Search field height
    \\      --padding <px>           Window padding
    \\      --numeric-column-width <px> Numeric column width
    \\      --icon-column-width <px> Icon column width
    \\      --alternate-rows         Zebra striping
    \\      --corner-radius <px>     Window corner radius
    \\      --no-vibrancy            Solid background instead of translucent
    \\      --vibrancy=<bool>        Translucent background on/off
    \\      --background-color <hex> Window background (#RRGGBB or #RRGGBBAA)
    \\      --list-background-color <hex> List background
    \\      --field-background-color <hex> Input background
    \\      --text-color <hex>        Primary text color
    \\      --secondary-text-color <hex> Secondary text color
    \\      --selection-color <hex>   Selected row highlight
    \\      --init-config            Write default config and exit
    \\      --startup-profile        Log startup stages to stderr
    \\      --share-usage            Send anonymous usage counts (off by default; see below)
    \\      --no-share-usage         Turn them off for this run
    \\
    \\Usage counts: off unless you turn them on with --share-usage, GMENU_SHARE_USAGE=1 or
    \\share_usage: true in config.yaml. When on, zmenu tells us once a day that it was used and
    \\counts each completed selection. Each request carries no ids and its body holds only
    \\{slug, surface, event, version}; no queries or items are sent. DO_NOT_TRACK or CI set means
    \\never send.
    \\
++ "\n" ++
    "zmenu is free. If it saves you time, tips help: " ++ support_url ++ "\n" ++
    "Docs, tips and updates: " ++ product_url ++ "\n" ++
    "Want a full app, window and tab switcher built on zmenu? Combo Switcher: " ++ combo_switcher_url ++ "\n";

test "help lists every user-facing flag the parser accepts" {
    // --render-bench is a dev-only flag and stays out on purpose
    for ([_][]const u8{
        "--restore-query",          "--no-restore-query",     "--accept-custom-selection",
        "--no-custom-selection",    "--levenshtein-fallback", "--no-levenshtein-fallback",
        "--vibrancy=",              "--no-vibrancy",          "--auto-accept",
        "--limit",                  "--unique",               "--no-unique",
        "--numeric-selection-mode", "--terminal",             "--follow-stdin",
        "--ipc-only",               "--init-config",          "--share-usage",
        "--no-share-usage",
    }) |flag| {
        try std.testing.expect(std.mem.indexOf(u8, text, flag) != null);
    }
}

test "help names the keys and the config file" {
    for ([_][]const u8{ "Keys:", "Esc", "Cmd+1..9", "~/.config/gmenu/config.yaml" }) |needle| {
        try std.testing.expect(std.mem.indexOf(u8, text, needle) != null);
    }
}

test "help ends with the product page and Combo Switcher links" {
    var lines = std.mem.splitBackwardsScalar(u8, std.mem.trimEnd(u8, text, "\n"), '\n');
    const last = lines.next().?;
    const before = lines.next().?;
    try std.testing.expect(std.mem.indexOf(u8, last, "latentbyte.com/products/combo-switcher") != null);
    try std.testing.expect(std.mem.indexOf(u8, before, "latentbyte.com/products/zmenu") != null);
}
