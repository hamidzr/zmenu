const std = @import("std");
const appconfig = @import("config.zig");
const build_options = @import("build_options");
const args = @import("cli/args.zig");
const config_file = @import("cli/config_file.zig");
const env = @import("cli/env.zig");
const help = @import("cli/help.zig");
const io_compat = @import("io_compat.zig");
const ipc = @import("ipc.zig");
const parse_mod = @import("cli/parse.zig");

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
    // not one flag's fault: clear the last arg's diag so the message stands alone
    diag.set("", null);
    try parse_mod.resolveModes(allocator, &config, diag, .{
        .terminal = args.hasFlag(argv, "--terminal"),
        .streaming = args.hasFlag(argv, "--follow-stdin") or args.hasFlag(argv, "--ipc-only"),
    });

    return config;
}

fn printHelp() void {
    io_compat.stdoutPrint("{s}", .{help.text}) catch {};
}
