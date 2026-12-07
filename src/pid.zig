const std = @import("std");
const io_compat = @import("io_compat.zig");
const ipc = @import("ipc.zig");
const test_env = @import("test_env.zig");

/// Single-instance lock: a flock held on the pid file for the process
/// lifetime. The kernel drops it when the process dies, so a crash never
/// leaves a stale lock and file contents are informational only.
pub const Lock = struct {
    path: [:0]const u8,
    fd: std.c.fd_t,

    /// unlink while still holding the lock so no one else's file is removed;
    /// anything this instance owns under the same name (its socket) must go first
    pub fn release(self: Lock) void {
        _ = std.c.unlink(self.path);
        _ = std.c.close(self.fd);
    }
};

pub fn create(allocator: std.mem.Allocator, name: []const u8) !Lock {
    const pid_name = if (name.len == 0) "zmenu" else name;
    const temp_dir = try ipc.tempDir(allocator);
    const filename = try std.mem.concat(allocator, u8, &.{ pid_name, ".pid" });
    const pid_path = try std.fs.path.joinZ(allocator, &.{ temp_dir, filename });

    while (true) {
        const fd = std.c.open(pid_path, .{ .ACCMODE = .RDWR, .CREAT = true, .CLOEXEC = true, .NOFOLLOW = true }, @as(std.c.mode_t, 0o600));
        if (fd < 0) return openError(std.c.errno(fd));
        if (std.c.flock(fd, std.c.LOCK.EX | std.c.LOCK.NB) != 0) {
            const err = std.c.errno(-1);
            _ = std.c.close(fd);
            return if (err == .AGAIN) error.AlreadyRunning else error.Unexpected;
        }
        // the previous holder may have unlinked the file between our open and
        // flock; a lock on an orphaned inode guards nothing, so start over
        if (!samePath(fd, pid_path)) {
            _ = std.c.close(fd);
            continue;
        }

        var buf: [32]u8 = undefined;
        const text = std.fmt.bufPrint(&buf, "{d}\n", .{std.c.getpid()}) catch unreachable;
        _ = std.c.ftruncate(fd, 0);
        _ = std.c.pwrite(fd, text.ptr, text.len, 0);
        return .{ .path = pid_path, .fd = fd };
    }
}

fn samePath(fd: std.c.fd_t, path: [*:0]const u8) bool {
    var held: std.c.Stat = undefined;
    var named: std.c.Stat = undefined;
    if (std.c.fstat(fd, &held) != 0) return false;
    if (std.c.stat(path, &named) != 0) return false;
    return held.dev == named.dev and held.ino == named.ino;
}

fn openError(err: std.c.E) error{ AccessDenied, SymLinkLoop, FileNotFound, NoSpaceLeft, ReadOnlyFileSystem, Unexpected } {
    return switch (err) {
        .ACCES, .PERM => error.AccessDenied,
        .LOOP => error.SymLinkLoop,
        .NOENT => error.FileNotFound,
        .NOSPC => error.NoSpaceLeft,
        .ROFS => error.ReadOnlyFileSystem,
        else => error.Unexpected,
    };
}

/// stderr line for a failed create; a running instance gets a next step, anything else the real error
pub fn createErrorMessage(buf: []u8, err: anyerror, name: []const u8) []const u8 {
    if (err == error.AlreadyRunning) {
        if (name.len == 0) return "zmenu: another zmenu is already open; pick or Esc it first, or give each menu its own --menu-id";
        return std.fmt.bufPrint(buf, "zmenu: menu '{s}' is already open; pick or Esc it first", .{name}) catch "zmenu: another instance is running";
    }
    return std.fmt.bufPrint(buf, "zmenu: cannot create the pid file: {t}", .{err}) catch "zmenu: cannot create the pid file";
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

    const lock = try create(allocator, "work");
    const path = try scratch.path("/work.pid");
    try std.testing.expectEqualStrings(path, lock.path);
    var buf: [32]u8 = undefined;
    const file = try io_compat.openFileAbsolute(path, .{ .mode = .read_only });
    const contents = try io_compat.readAllFile(allocator, file, 64);
    io_compat.closeFile(file);
    try std.testing.expectEqualStrings(try std.fmt.bufPrint(&buf, "{d}\n", .{std.c.getpid()}), contents);
    // flock conflicts across open files even within one process
    try std.testing.expectError(error.AlreadyRunning, create(allocator, "work"));
    lock.release();
    try std.testing.expectError(error.FileNotFound, io_compat.accessAbsolute(path, .{}));

    // without a held lock the contents mean nothing, even a live pid (launchd)
    const oversized: [200]u8 = @splat('9');
    for ([_][]const u8{ "", "garbage\n", "1\n", "-5\n", &oversized }) |stale| {
        const stale_file = try io_compat.createFileAbsolute(path, .{ .truncate = true });
        try io_compat.filePrint(stale_file, "{s}", .{stale});
        io_compat.closeFile(stale_file);
        (try create(allocator, "work")).release();
    }
}

test "create error names the menu or the real failure" {
    var buf: [256]u8 = undefined;
    try std.testing.expect(std.mem.indexOf(u8, createErrorMessage(&buf, error.AlreadyRunning, ""), "--menu-id") != null);
    try std.testing.expectEqualStrings("zmenu: menu 'work' is already open; pick or Esc it first", createErrorMessage(&buf, error.AlreadyRunning, "work"));
    try std.testing.expectEqualStrings("zmenu: cannot create the pid file: AccessDenied", createErrorMessage(&buf, error.AccessDenied, "work"));
}

const racers = 8;

/// fork processes that call create at the same moment and hold whatever
/// they got until all have answered; returns how many got the lock
fn raceRound(name: []const u8) !u8 {
    var start: [2]std.c.fd_t = undefined;
    var hold: [2]std.c.fd_t = undefined;
    var result: [2]std.c.fd_t = undefined;
    for ([_]*[2]std.c.fd_t{ &start, &hold, &result }) |fds| {
        if (std.c.pipe(fds) != 0) return error.PipeFailed;
    }
    var children: [racers]std.c.pid_t = undefined;
    for (&children) |*child| {
        const forked = std.c.fork();
        if (forked < 0) return error.ForkFailed;
        if (forked == 0) {
            _ = std.c.close(start[1]);
            _ = std.c.close(hold[1]);
            _ = std.c.close(result[0]);
            var byte: [1]u8 = undefined;
            _ = std.c.read(start[0], &byte, 1);
            const got = create(std.heap.page_allocator, name);
            _ = std.c.write(result[1], if (got) |_| "y" else |_| "n", 1);
            _ = std.c.read(hold[0], &byte, 1);
            if (got) |lock| lock.release() else |_| {}
            std.c._exit(0);
        }
        child.* = forked;
    }
    _ = std.c.close(start[0]);
    _ = std.c.close(hold[0]);
    _ = std.c.close(result[1]);
    // closing the write ends releases both children at once
    _ = std.c.close(start[1]);
    var answers: [racers]u8 = undefined;
    var got_bytes: usize = 0;
    while (got_bytes < answers.len) {
        const n = std.c.read(result[0], answers[got_bytes..].ptr, answers.len - got_bytes);
        if (n <= 0) return error.ChildDied;
        got_bytes += @intCast(n);
    }
    _ = std.c.close(result[0]);
    _ = std.c.close(hold[1]);
    for (children) |child| _ = std.c.waitpid(child, null, 0);
    return @intCast(std.mem.count(u8, &answers, "y"));
}

test "processes launched together never both hold the lock" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const scratch = try test_env.Scratch.init(allocator, "pidrace");
    defer scratch.deinit();
    const guard = try test_env.Guard.init(allocator, &.{"TMPDIR"});
    defer guard.restore();
    test_env.set("TMPDIR", scratch.root);

    const path = try scratch.path("/race.pid");
    var doubles: usize = 0;
    var none: usize = 0;
    for (0..300) |round| {
        // odd rounds start from a stale file, the path every crash leaves behind
        if (round % 2 == 1) {
            const file = try io_compat.createFileAbsolute(path, .{ .truncate = true });
            try io_compat.filePrint(file, "garbage\n", .{});
            io_compat.closeFile(file);
        }
        switch (try raceRound("race")) {
            0 => none += 1,
            1 => {},
            else => doubles += 1,
        }
    }
    try std.testing.expectEqual(@as(usize, 0), doubles);
    try std.testing.expectEqual(@as(usize, 0), none);
}
