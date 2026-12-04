const std = @import("std");
const io_compat = @import("io_compat.zig");
const ipc = @import("ipc.zig");
const test_env = @import("test_env.zig");

pub fn create(allocator: std.mem.Allocator, name: []const u8) ![]const u8 {
    const pid_name = if (name.len == 0) "zmenu" else name;
    const temp_dir = try ipc.tempDir(allocator);
    const filename = try std.mem.concat(allocator, u8, &.{ pid_name, ".pid" });
    const pid_path = try std.fs.path.join(allocator, &.{ temp_dir, filename });

    if (try existingPidIsRunning(pid_path)) {
        return error.AlreadyRunning;
    }

    const file = io_compat.createFileAbsolute(pid_path, .{ .exclusive = true, .truncate = true, .permissions = std.Io.File.Permissions.fromMode(0o600) }) catch |err| switch (err) {
        error.PathAlreadyExists => return error.AlreadyRunning,
        else => return err,
    };
    defer io_compat.closeFile(file);

    const pid: std.posix.pid_t = @intCast(std.c.getpid());
    io_compat.filePrint(file, "{d}\n", .{pid}) catch {};

    return pid_path;
}

/// stderr line for a failed create; a running instance gets a next step, anything else the real error
pub fn createErrorMessage(buf: []u8, err: anyerror, name: []const u8) []const u8 {
    if (err == error.AlreadyRunning) {
        if (name.len == 0) return "zmenu: another zmenu is already open; pick or Esc it first, or give each menu its own --menu-id";
        return std.fmt.bufPrint(buf, "zmenu: menu '{s}' is already open; pick or Esc it first", .{name}) catch "zmenu: another instance is running";
    }
    return std.fmt.bufPrint(buf, "zmenu: cannot create the pid file: {t}", .{err}) catch "zmenu: cannot create the pid file";
}

pub fn remove(path: []const u8) void {
    io_compat.deleteFileAbsolute(path) catch {};
}

fn existingPidIsRunning(pid_path: []const u8) !bool {
    const file = io_compat.openFileAbsolute(pid_path, .{ .mode = .read_only }) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return err,
    };
    defer io_compat.closeFile(file);

    // an unreadable or oversized file is garbage too
    const contents: []const u8 = io_compat.readAllFile(std.heap.page_allocator, file, 64) catch "";
    defer if (contents.len > 0) std.heap.page_allocator.free(contents);
    if (parsePid(contents)) |pid| {
        if (pidIsAlive(pid)) return true;
    }

    // empty, garbage, oversized or dead pid: clear it so this instance can claim the file
    io_compat.deleteFileAbsolute(pid_path) catch {};
    return false;
}

fn parsePid(contents: []const u8) ?std.posix.pid_t {
    const trimmed = std.mem.trim(u8, contents, " \t\r\n");
    const pid = std.fmt.parseInt(std.posix.pid_t, trimmed, 10) catch return null;
    return if (pid > 0) pid else null;
}

/// only ESRCH means gone; EPERM and friends mean someone owns it
fn pidIsAlive(pid: std.posix.pid_t) bool {
    std.posix.kill(pid, @fromBackingInt(@intCast(0))) catch |err| return err != error.ProcessNotFound;
    return true;
}

test "pid file blocks a second instance and stale files are replaced" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const scratch = try test_env.Scratch.init(allocator, "pid");
    defer scratch.deinit();
    const root = scratch.root;
    const guard = try test_env.Guard.init(allocator, &.{"TMPDIR"});
    defer guard.restore();
    test_env.set("TMPDIR", root);

    const path = try create(allocator, "work");
    try std.testing.expectEqualStrings(try scratch.path("/work.pid"), path);
    // our own pid is alive, so a second instance is refused
    try std.testing.expectError(error.AlreadyRunning, create(allocator, "work"));
    remove(path);

    const oversized: [200]u8 = @splat('9');
    for ([_][]const u8{ "", "garbage\n", "0\n", "-5\n", &oversized }) |stale| {
        const file = try io_compat.createFileAbsolute(path, .{ .truncate = true });
        try io_compat.filePrint(file, "{s}", .{stale});
        io_compat.closeFile(file);
        _ = try create(allocator, "work");
        remove(path);
    }
}

test "create error names the menu or the real failure" {
    var buf: [256]u8 = undefined;
    try std.testing.expect(std.mem.indexOf(u8, createErrorMessage(&buf, error.AlreadyRunning, ""), "--menu-id") != null);
    try std.testing.expectEqualStrings("zmenu: menu 'work' is already open; pick or Esc it first", createErrorMessage(&buf, error.AlreadyRunning, "work"));
    try std.testing.expectEqualStrings("zmenu: cannot create the pid file: AccessDenied", createErrorMessage(&buf, error.AccessDenied, "work"));
}
