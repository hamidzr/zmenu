const std = @import("std");
const appconfig = @import("config.zig");
const pid = @import("pid.zig");
const menu = @import("menu.zig");
const exit_codes = @import("exit_codes.zig");
const io_compat = @import("io_compat.zig");
const containsInsensitive = @import("search/util.zig").containsInsensitive;

pub fn run(config: appconfig.Config, allocator: std.mem.Allocator) !void {
    const code = try session(config, allocator);
    if (code != exit_codes.no_error) std.process.exit(code);
}

/// owns the pid file and raw tty mode, so its defers run before run() exits
fn session(config: appconfig.Config, allocator: std.mem.Allocator) !u8 {
    const items = menu.readItems(allocator, config.unique) catch |err| {
        io_compat.stderrPrint("{s}\n", .{menu.readItemsErrorMessage(err)}) catch {};
        std.process.exit(exit_codes.unknown_error);
    };

    const pid_path = pid.create(allocator, config.menu_id) catch {
        io_compat.stderrPrint("zmenu: another instance is running\n", .{}) catch {};
        std.process.exit(exit_codes.unknown_error);
    };
    defer pid.remove(pid_path);

    var tty = io_compat.openFileAbsolute("/dev/tty", .{ .mode = .read_write }) catch {
        io_compat.stderrPrint("zmenu: unable to open tty\n", .{}) catch {};
        return exit_codes.unknown_error;
    };
    defer io_compat.closeFile(tty);

    const original_term = enableRawMode(tty.handle) catch {
        io_compat.stderrPrint("zmenu: unable to enter raw mode\n", .{}) catch {};
        return exit_codes.unknown_error;
    };
    defer std.posix.tcsetattr(tty.handle, .NOW, original_term) catch {};

    var input = std.ArrayList(u8).empty;
    defer input.deinit(allocator);
    if (config.initial_query.len > 0) {
        try input.appendSlice(allocator, config.initial_query);
    }

    try renderMatches(&tty, config.placeholder, input.items, items, config.numeric_selection_mode);

    while (true) {
        const ch = io_compat.readByte(tty.handle) catch return exit_codes.unknown_error;

        switch (ch) {
            '\r', '\n' => break,
            127, 8 => {
                if (input.items.len > 0) {
                    input.items.len -= 1;
                    try renderMatches(&tty, config.placeholder, input.items, items, config.numeric_selection_mode);
                }
            },
            3 => {
                io_compat.filePrint(tty, "\r\n{s}Input cancelled\r\n", .{config.placeholder}) catch {};
                return exit_codes.user_canceled;
            },
            else => {
                if (ch >= 32 and ch <= 126) {
                    try input.append(allocator, ch);
                    try renderMatches(&tty, config.placeholder, input.items, items, config.numeric_selection_mode);
                }
            },
        }
    }

    // the menu was drawn on the tty, so clear it there; stdout carries only the pick
    io_compat.filePrint(tty, "\x1b[2J\x1b[H", .{}) catch {};
    // cooked mode again so a newline on a terminal stdout or stderr returns the cursor
    std.posix.tcsetattr(tty.handle, .NOW, original_term) catch {};
    const picked = pick(items, input.items, config.accept_custom_selection) orelse {
        io_compat.stderrPrint("zmenu: no matches\n", .{}) catch {};
        return exit_codes.unknown_error;
    };
    io_compat.stdoutPrint("{s}\n", .{picked}) catch return exit_codes.unknown_error;
    return exit_codes.no_error;
}

/// first case-insensitive substring match, else the typed query when custom selection is on
fn pick(items: []const menu.MenuItem, query: []const u8, accept_custom_selection: bool) ?[]const u8 {
    for (items) |item| {
        if (containsInsensitive(item.label, query)) return item.label;
    }
    if (accept_custom_selection and query.len > 0) return query;
    return null;
}

fn enableRawMode(fd: std.posix.fd_t) !std.posix.termios {
    const term = try std.posix.tcgetattr(fd);
    var raw = term;

    raw.iflag.BRKINT = false;
    raw.iflag.ICRNL = false;
    raw.iflag.INPCK = false;
    raw.iflag.ISTRIP = false;
    raw.iflag.IXON = false;
    raw.iflag.INLCR = false;
    raw.iflag.IGNCR = false;
    raw.iflag.PARMRK = false;

    raw.oflag.OPOST = false;

    raw.lflag.ECHO = false;
    raw.lflag.ECHONL = false;
    raw.lflag.ICANON = false;
    raw.lflag.ISIG = false;
    raw.lflag.IEXTEN = false;

    raw.cflag.PARENB = false;
    raw.cflag.CSIZE = .CS8;

    raw.cc[@backingInt(std.posix.V.MIN)] = 1;
    raw.cc[@backingInt(std.posix.V.TIME)] = 0;

    try std.posix.tcsetattr(fd, .NOW, raw);
    return term;
}

fn renderMatches(
    tty: *std.Io.File,
    prompt: [:0]const u8,
    query: []const u8,
    items: []menu.MenuItem,
    numeric_selection_mode: appconfig.NumericSelectionMode,
) !void {
    try io_compat.filePrint(tty, "\x1b[2J\x1b[H", .{});
    try io_compat.filePrint(tty, "{s}: {s}\r\n", .{ prompt, query });
    try io_compat.filePrint(tty, "--------------------------------\r\n", .{});

    var total_matches: usize = 0;
    for (items) |item| {
        if (containsInsensitive(item.label, query)) {
            total_matches += 1;
        }
    }
    const numeric_enabled = appconfig.numericSelectionEnabledForMode(numeric_selection_mode, total_matches, query);

    var match_index: usize = 0;
    for (items) |item| {
        if (containsInsensitive(item.label, query)) {
            match_index += 1;
            if (numeric_enabled and match_index <= appconfig.numeric_shortcut_max) {
                try io_compat.filePrint(tty, "{d}. {f}\r\n", .{ match_index, printable(item.label) });
            } else {
                try io_compat.filePrint(tty, "{f}\r\n", .{printable(item.label)});
            }
        }
    }

    if (match_index == 0) {
        try io_compat.filePrint(tty, "(no matches)\r\n", .{});
    }
    try io_compat.filePrint(tty, "--------------------------------\r\n", .{});
}

/// labels come from stdin, so escape sequences in them must not reach the tty
/// as live control codes (cursor moves, title or clipboard writes)
fn printable(text: []const u8) std.fmt.Alt([]const u8, formatPrintable) {
    return .{ .data = text };
}

fn formatPrintable(text: []const u8, writer: *std.Io.Writer) std.Io.Writer.Error!void {
    for (text) |byte| {
        try writer.writeByte(if (byte < 0x20 or byte == 0x7f) '?' else byte);
    }
}

test printable {
    try std.testing.expectFmt("a?]52;c;eA==?b", "{f}", .{printable("a\x1b]52;c;eA==\x07b")});
    try std.testing.expectFmt("caf\xc3\xa9", "{f}", .{printable("caf\xc3\xa9")});
}

test pick {
    var items = [_]menu.MenuItem{
        .{ .label = "Alpha", .index = 0, .icon = null, .ipc_payload = null },
        .{ .label = "beta", .index = 1, .icon = null, .ipc_payload = null },
    };
    try std.testing.expectEqualStrings("Alpha", pick(&items, "", false).?);
    try std.testing.expectEqualStrings("beta", pick(&items, "ET", false).?);
    try std.testing.expectEqualStrings("zzz", pick(&items, "zzz", true).?);
    try std.testing.expect(pick(&items, "zzz", false) == null);
    try std.testing.expect(pick(&.{}, "", true) == null);
}
