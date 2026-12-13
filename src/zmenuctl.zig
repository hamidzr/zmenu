const std = @import("std");
const build_options = @import("build_options");
const io_compat = @import("io_compat.zig");
const ipc = @import("ipc.zig");
const menu = @import("menu.zig");
const menu_id_check = @import("menu_id.zig");

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    const args = try init.minimal.args.toSlice(allocator);

    var menu_id: []const u8 = "";
    var socket_override: ?[]const u8 = null;
    var read_stdin = false;
    var raw_json = false;

    var cmd_index: ?usize = null;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "--menu-id") or std.mem.eql(u8, arg, "-m")) {
            i += 1;
            if (i >= args.len) usageError("--menu-id needs a value", .{});
            menu_id = args[i];
            continue;
        }
        if (std.mem.startsWith(u8, arg, "--menu-id=")) {
            menu_id = arg["--menu-id=".len..];
            continue;
        }
        if (std.mem.eql(u8, arg, "--socket")) {
            i += 1;
            if (i >= args.len) usageError("--socket needs a value", .{});
            socket_override = args[i];
            continue;
        }
        if (std.mem.startsWith(u8, arg, "--socket=")) {
            socket_override = arg["--socket=".len..];
            continue;
        }
        if (std.mem.eql(u8, arg, "--stdin")) {
            read_stdin = true;
            continue;
        }
        if (std.mem.eql(u8, arg, "--json")) {
            raw_json = true;
            continue;
        }
        if (std.mem.eql(u8, arg, "--help") or std.mem.eql(u8, arg, "-h")) {
            return usage();
        }
        if (std.mem.eql(u8, arg, "--version") or std.mem.eql(u8, arg, "-V")) {
            io_compat.stdoutPrint("zmenuctl {s}\nipc-protocol {d}\n", .{ build_options.version, ipc.protocol_version }) catch {};
            return;
        }

        cmd_index = i;
        break;
    }

    menu_id_check.validate(menu_id) catch {
        io_compat.stderrPrint("zmenuctl: invalid menu id (use letters, digits, '-', '_', '.'; max 64; no leading dot)\n", .{}) catch {};
        std.process.exit(1);
    };

    if (raw_json) {
        // the message comes from stdin as is: any protocol version, every item field
        const raw = io_compat.readAllFromFd(allocator, std.posix.STDIN_FILENO, ipc_max_payload) catch |err| switch (err) {
            error.StreamTooLong => fail("stdin is over {d} bytes; zmenu drops larger messages", .{ipc_max_payload}),
            else => return err,
        };
        const payload = std.mem.trim(u8, raw, " \t\r\n");
        ipc.validateRaw(allocator, payload) catch |err| {
            io_compat.stderrPrint("zmenuctl: stdin is not a protocol message ({s})\n", .{@errorName(err)}) catch {};
            std.process.exit(1);
        };
        return send(allocator, socket_override, menu_id, payload);
    }

    const cmd = args[cmd_index orelse usageError("missing command", .{})];
    const command = ipc.parseCommand(cmd) orelse usageError("unknown command '{s}'", .{cmd});

    const item_args = args[cmd_index.? + 1 ..];
    for (item_args) |arg| {
        if (std.mem.eql(u8, arg, "--stdin")) read_stdin = true;
    }

    var items = std.ArrayList(ipc.Item).empty;
    defer items.deinit(allocator);

    if (read_stdin) {
        // argv items alongside --stdin were silently dropped; say so instead
        for (item_args) |arg| {
            if (arg.len > 0 and !std.mem.eql(u8, arg, "--stdin")) {
                fail("items on the command line cannot be mixed with --stdin; pass items on stdin only", .{});
            }
        }
        try readItemsFromStdin(allocator, &items);
    } else {
        for (item_args) |arg| {
            if (arg.len == 0) continue;
            // JSON text must be valid UTF-8 or std.json emits a byte array
            const clean = try io_compat.sanitizeUtf8(allocator, arg);
            try items.append(allocator, .{ .id = clean, .label = clean });
        }
    }

    if (items.items.len == 0 and command != .set) {
        io_compat.stderrPrint("zmenuctl: no items provided\n", .{}) catch {};
        std.process.exit(1);
    }

    const msg = ipc.Message{
        .cmd = cmd,
        .items = items.items,
    };

    var json_out: std.Io.Writer.Allocating = .init(allocator);
    defer json_out.deinit();
    try std.json.Stringify.value(msg, .{ .emit_null_optional_fields = false }, &json_out.writer);
    return send(allocator, socket_override, menu_id, json_out.written());
}

/// the server ignores messages over 1 MiB
const ipc_max_payload: usize = 1024 * 1024;

fn send(allocator: std.mem.Allocator, socket_override: ?[]const u8, menu_id: []const u8, payload: []const u8) !void {
    if (payload.len > ipc_max_payload) {
        fail("message is {d} bytes; zmenu drops messages over {d}", .{ payload.len, ipc_max_payload });
    }
    var msg_buf: [512]u8 = undefined;
    const socket_path = socket_override orelse ipc.socketPath(allocator, menu_id) catch |err| {
        fail("{s}", .{ipc.socketPathErrorMessage(&msg_buf, err, ipc.socketPathUnchecked(allocator, menu_id) catch null)});
    };
    ipc.checkSocketPath(socket_path) catch |err| {
        fail("{s}", .{ipc.socketPathErrorMessage(&msg_buf, err, socket_path)});
    };
    const address = std.Io.net.UnixAddress.init(socket_path) catch |err| {
        fail("bad socket path {s} ({s})", .{ socket_path, @errorName(err) });
    };
    const stream = address.connect(io_compat.globalIo()) catch |err| switch (err) {
        error.FileNotFound, error.ConnectionRefused => fail("no zmenu is listening on {s}; start one with --ipc-only or --follow-stdin and the same --menu-id", .{socket_path}),
        else => fail("cannot connect to {s} ({s})", .{ socket_path, @errorName(err) }),
    };
    defer stream.close(io_compat.globalIo());

    var buf: [4096]u8 = undefined;
    var writer = stream.writer(io_compat.globalIo(), &buf);
    const header = try std.fmt.allocPrint(allocator, "{d}\n", .{payload.len});
    defer allocator.free(header);
    writeFrame(&writer.interface, header, payload) catch |err| {
        fail("sending to {s} failed ({s})", .{ socket_path, @errorName(err) });
    };
}

fn writeFrame(writer: *std.Io.Writer, header: []const u8, payload: []const u8) std.Io.Writer.Error!void {
    try writer.writeAll(header);
    try writer.writeAll(payload);
    try writer.flush();
}

/// runtime failure: one line on stderr and exit 1, no error trace
fn fail(comptime fmt: []const u8, args: anytype) noreturn {
    io_compat.stderrPrint("zmenuctl: " ++ fmt ++ "\n", args) catch {};
    std.process.exit(1);
}

fn readItemsFromStdin(allocator: std.mem.Allocator, items: *std.ArrayList(ipc.Item)) !void {
    var input = try menu.readStdinLines(allocator, menu.stdin_max_bytes);
    defer input.deinit(allocator);

    for (input.lines) |line| {
        // own the bytes first: sanitize returns its input unchanged when
        // already valid, and the line buffer is freed when this returns
        const clean = if (std.unicode.utf8ValidateSlice(line))
            try allocator.dupe(u8, line)
        else
            try io_compat.sanitizeUtf8(allocator, line);
        try items.append(allocator, .{ .id = clean, .label = clean });
    }
}

/// bad invocation: say what was wrong, show usage on stderr, exit 1 so scripts notice
fn usageError(comptime fmt: []const u8, args: anytype) noreturn {
    io_compat.stderrPrint("zmenuctl: " ++ fmt ++ "\n\n", args) catch {};
    io_compat.stderrPrint("{s}", .{usage_text}) catch {};
    std.process.exit(1);
}

fn usage() void {
    io_compat.stdoutPrint("{s}", .{usage_text}) catch {};
}

const usage_text =
    \\zmenuctl usage:
    \\  zmenuctl [--menu-id <id>|--menu-id=<id>] [--socket <path>|--socket=<path>] [--stdin] <set|append|prepend> [items...]
    \\  zmenuctl [--menu-id <id>|--menu-id=<id>] [--socket <path>|--socket=<path>] --json    send one raw protocol message from stdin
    \\  zmenuctl --version
    \\
    \\Examples:
    \\  zmenuctl --menu-id demo set --stdin
    \\  zmenuctl --menu-id demo append "new item"
    \\  echo '{"v":3,"cmd":"set","items":[{"id":"mail","label":"Inbox","subtitle":"mail.google.com"}]}' | zmenuctl --menu-id demo --json
    \\
    \\Start the menu first: zmenu --menu-id demo --ipc-only
    \\Protocol: https://github.com/hamidzr/zmenu/blob/main/IPC_PROTOCOL.md
    \\
;
