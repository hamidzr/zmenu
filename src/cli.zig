const std = @import("std");
const appconfig = @import("config.zig");
const build_options = @import("build_options");
const args = @import("cli/args.zig");
const config_file = @import("cli/config_file.zig");
const env = @import("cli/env.zig");
const io_compat = @import("io_compat.zig");
const ipc = @import("ipc.zig");

pub const Diag = @import("cli/parse.zig").Diag;
pub const formatError = @import("cli/parse.zig").formatError;
pub const formatUnknownFlag = @import("cli/parse.zig").formatUnknownFlag;

/// on error diag says which flag, env var or config key failed; unknown flags
/// land in diag.unknown_flags without failing
pub fn parse(allocator: std.mem.Allocator, proc_args: std.process.Args, diag: *Diag) !appconfig.Config {
    var config = appconfig.defaults();
    const argv = try proc_args.toSlice(allocator);

    if (args.hasFlag(argv, "--help") or args.hasFlag(argv, "-h")) {
        printHelp();
        std.process.exit(0);
    }

    if (args.hasFlag(argv, "--version") or args.hasFlag(argv, "-V")) {
        io_compat.stdoutPrint("zmenu {s}\nipc-protocol {d}\n", .{ build_options.version, ipc.protocol_version }) catch {};
        std.process.exit(0);
    }

    const cli_menu_id = try args.resolveMenuIDFromArgs(allocator, argv, diag);
    const config_menu_id: [:0]const u8 = cli_menu_id orelse "";

    if (args.hasFlag(argv, "--init-config")) {
        diag.set("", null);
        const path = try config_file.writeDefaultConfig(allocator, config_menu_id, diag);
        io_compat.stdoutPrint("zmenu: wrote config to {s}\n", .{path}) catch {};
        std.process.exit(0);
    }

    try config_file.loadConfigFile(allocator, config_menu_id, &config, diag);
    try env.applyEnv(allocator, &config, diag);
    try args.applyArgs(allocator, argv, &config, diag);

    return config;
}

fn printHelp() void {
    io_compat.stdoutPrint(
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
        \\Settings also come from GMENU_* env vars and config.yaml; see --init-config.
        \\
        \\Flags:
        \\  -h, --help                  Show this help text
        \\  -V, --version               Show the version and IPC protocol version
        \\  -m, --menu-id <id>           Menu ID namespace
        \\  -q, --initial-query <text>   Pre-filled search query
        \\      --no-restore-query       Start empty instead of the last query (with --menu-id)
        \\  -t, --title <text>           Window title
        \\  -p, --prompt <text>          Prompt text
        \\  -s, --search-method <name>   direct|fuzzy|fuzzy1|fuzzy3|default
        \\  -o, --preserve-order         Preserve match order
        \\      --limit <n>              Max matching rows (default 0, no limit)
        \\      --no-levenshtein-fallback Disable Levenshtein fallback
        \\      --auto-accept            Auto accept when final single match
        \\      --no-custom-selection    Enter with no match accepts nothing (default prints the typed query)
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
        \\      --background-color <hex> Window background (#RRGGBB or #RRGGBBAA)
        \\      --list-background-color <hex> List background
        \\      --field-background-color <hex> Input background
        \\      --text-color <hex>        Primary text color
        \\      --secondary-text-color <hex> Secondary text color
        \\      --selection-color <hex>   Selected row highlight
        \\      --init-config            Write default config and exit
        \\      --startup-profile        Log startup stages to stderr
        \\
        \\Support us: https://latentbyte.com/support-us?app=zmenu&utm_source=zmenu&utm_medium=cli&utm_campaign=support
        \\
    , .{}) catch {};
}
