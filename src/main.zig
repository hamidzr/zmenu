const std = @import("std");
const app = @import("app.zig");
const build_options = @import("build_options");
const cli = @import("cli.zig");
const io_compat = @import("io_compat.zig");
const terminal = @import("terminal.zig");
const time_compat = @import("time_compat.zig");
const usage = @import("usage.zig");

pub fn main(init: std.process.Init) !void {
    time_compat.markProcessStart();
    const allocator = init.arena.allocator();
    var diag: cli.Diag = .{};
    const config = cli.parse(allocator, init.minimal.args, &diag) catch |err| {
        const msg = cli.formatError(allocator, &diag, err) catch @errorName(err);
        io_compat.stderrPrint("zmenu: {s}\n", .{msg}) catch {};
        std.process.exit(1);
    };
    for (diag.unknown_flags.items) |flag| {
        const msg = cli.formatUnknownFlag(allocator, flag) catch continue;
        io_compat.stderrPrint("zmenu: {s}\n", .{msg}) catch {};
    }
    for (diag.warnings.items) |msg| io_compat.stderrPrint("zmenu: {s}\n", .{msg}) catch {};

    time_compat.enableStartupProfile(config.startup_profile);
    time_compat.startupStage("config_parsed");

    usage.configure(usage.forBuild(config.share_usage, build_options.version));
    usage.reportAppActive();

    if (config.terminal_mode) {
        try terminal.run(config, allocator);
    } else {
        try app.run(config);
    }
}
