const std = @import("std");
const builtin = @import("builtin");
const io_compat = @import("io_compat.zig");
const test_env = @import("test_env.zig");

/// IPC protocol version this build implements; `zmenu --version` reports it so a
/// client (combo-switcher doctor) can check compatibility
pub const protocol_version: u32 = 3;

/// A search scope: "<prefix> <text>" narrows the list to items of `kind`
pub const Scope = struct {
    prefix: []const u8,
    kind: []const u8,
    label: []const u8 = "",
    /// items of `kind` are searched only under this prefix, never by a plain query
    exclusive: bool = false,
};

/// an alternate action of an item; parsed and kept, not acted on yet
pub const Action = struct {
    mods: []const u8 = "",
    label: []const u8 = "",
    /// a prompt string, or `true` for the default prompt
    confirm: ?std.json.Value = null,
};

/// One item as clients send it. Only the fields zmenu reads are typed; the
/// stored payload (what accepting prints) keeps every field, typed or not.
pub const Item = struct {
    id: []const u8 = "",
    label: []const u8,
    icon: ?[]const u8 = null,
    /// dim text after the label; searched and highlighted
    subtitle: ?[]const u8 = null,
    /// short right-aligned dim text; not searched
    detail: ?[]const u8 = null,
    /// searched, never shown
    keywords: ?[]const u8 = null,
    /// category, matched by scopes
    kind: ?[]const u8 = null,
    /// label of the plain-Enter action
    action: ?[]const u8 = null,
    actions: ?[]const Action = null,
    /// a prompt string, or `true`
    confirm: ?std.json.Value = null,
    /// template item shown while the query starts with this prefix
    prefix: ?[]const u8 = null,
    /// template item shown when nothing else matches
    fallback: ?bool = null,
    /// template item shown when the query is an arithmetic expression
    calc: ?bool = null,
};

/// What zmenuctl sends. Absent optionals are left out of the JSON.
pub const Message = struct {
    v: u32 = 2,
    cmd: []const u8,
    items: ?[]const Item = null,
    loading: ?bool = null,
    scopes: ?[]const Scope = null,
};

/// What zmenu reads. Items stay raw JSON values so unknown fields survive into
/// the payload printed on accept; each is parsed into an `Item` separately.
pub const Incoming = struct {
    v: u32 = 2,
    cmd: []const u8,
    items: ?[]const std.json.Value = null,
    loading: ?bool = null,
    scopes: ?[]const Scope = null,
};

pub const Command = enum { set, append, prepend };

/// commands match case-insensitively
pub fn parseCommand(cmd: []const u8) ?Command {
    for ([_]Command{ .set, .append, .prepend }) |command| {
        if (std.ascii.eqlIgnoreCase(cmd, @tagName(command))) return command;
    }
    return null;
}

/// Deepest `{`/`[` nesting a message may have, envelope included (so an item gets
/// two fewer). std.json's Stringify panics past 256 and the parser has no limit.
pub const max_depth: usize = 64;

/// Rejects a payload nested deeper than `max_depth` with one allocation-free,
/// non-recursive pass; run it before any JSON parse or re-serialize.
pub fn checkDepth(payload: []const u8) error{TooDeep}!void {
    var depth: usize = 0;
    var in_string = false;
    var escaped = false;
    for (payload) |byte| {
        if (in_string) {
            if (escaped) {
                escaped = false;
            } else if (byte == '\\') {
                escaped = true;
            } else if (byte == '"') {
                in_string = false;
            }
            continue;
        }
        switch (byte) {
            '"' => in_string = true,
            '{', '[' => {
                depth += 1;
                if (depth > max_depth) return error.TooDeep;
            },
            '}', ']' => depth -|= 1,
            else => {},
        }
    }
}

/// Checks a raw message the way the server reads it: a JSON object with a known `cmd`.
pub fn validateRaw(allocator: std.mem.Allocator, payload: []const u8) !void {
    try checkDepth(payload);
    const parsed = try std.json.parseFromSlice(Incoming, allocator, payload, .{ .ignore_unknown_fields = true });
    defer parsed.deinit();
    if (parseCommand(parsed.value.cmd) == null) return error.UnknownCommand;
}

/// the socket path for `menu_id`, rejected with error.SocketPathTooLong when
/// bind/connect could not take it
pub fn socketPath(allocator: std.mem.Allocator, menu_id: []const u8) ![]const u8 {
    const path = try socketPathUnchecked(allocator, menu_id);
    try checkSocketPath(path);
    return path;
}

/// the path socketPath would return, without the length check (for messages)
pub fn socketPathUnchecked(allocator: std.mem.Allocator, menu_id: []const u8) ![]const u8 {
    const dir = try tempDir(allocator);
    const name = try socketName(allocator, menu_id);
    return std.fs.path.join(allocator, &.{ dir, name });
}

/// Longest socket path bind/connect take: `sockaddr_un.path` minus its NUL.
/// darwin's is 104 bytes, but std's `UnixAddress.max_len` is 108 everywhere and
/// copies past the end of a darwin `sockaddr_un`, so check before calling it.
pub const max_socket_path_len = socketPathLimit(@sizeOf(@FieldType(std.posix.sockaddr.un, "path")));

fn socketPathLimit(sun_path_size: usize) usize {
    return @min(sun_path_size - 1, std.Io.net.UnixAddress.max_len);
}

pub fn checkSocketPath(path: []const u8) error{SocketPathTooLong}!void {
    return checkSocketPathLimit(path, max_socket_path_len);
}

fn checkSocketPathLimit(path: []const u8, limit: usize) error{SocketPathTooLong}!void {
    if (path.len > limit) return error.SocketPathTooLong;
}

/// one line for stderr explaining why a socket path cannot be used
pub fn socketPathErrorMessage(buf: []u8, err: anyerror, path: ?[]const u8) []const u8 {
    if (err == error.SocketPathTooLong) {
        if (path) |p| return std.fmt.bufPrint(buf, "socket path {s} is {d} bytes; the limit is {d} (use a shorter --menu-id or TMPDIR)", .{ p, p.len, max_socket_path_len }) catch "socket path too long";
        return std.fmt.bufPrint(buf, "socket path is over {d} bytes (use a shorter --menu-id or TMPDIR)", .{max_socket_path_len}) catch "socket path too long";
    }
    if (path) |p| return std.fmt.bufPrint(buf, "cannot use socket {s} ({s})", .{ p, @errorName(err) }) catch "cannot use socket";
    return std.fmt.bufPrint(buf, "cannot resolve socket path ({s})", .{@errorName(err)}) catch "cannot resolve socket path";
}

pub fn socketName(allocator: std.mem.Allocator, menu_id: []const u8) ![]const u8 {
    if (menu_id.len > 0) {
        return std.fmt.allocPrint(allocator, "zmenu.{s}.sock", .{menu_id});
    }
    return allocator.dupe(u8, "zmenu.sock");
}

extern "c" fn confstr(name: c_int, buf: [*]u8, len: usize) usize;
extern "c" fn lstat(path: [*:0]const u8, buf: *std.c.Stat) c_int;
const CS_DARWIN_USER_TEMP_DIR: c_int = 65537;

/// Directory for sockets and pid files. combo-switcher computes the same path
/// (pkg/usertmp); keep both in sync. TMPDIR, TMP, TEMP (when non-empty), then
/// the per-user Darwin temp dir, then $XDG_RUNTIME_DIR, then a 0700 per-user
/// dir under /tmp. Never the shared /tmp itself: another user could squat it.
pub fn tempDir(allocator: std.mem.Allocator) ![]const u8 {
    for ([_][]const u8{ "TMPDIR", "TMP", "TEMP" }) |name| {
        if (try io_compat.getEnvVarOwnedOptional(allocator, name)) |value| {
            if (value.len > 0) return value;
        }
    }
    if (darwinUserTempDir(allocator)) |dir| return dir;
    if (try io_compat.getEnvVarOwnedOptional(allocator, "XDG_RUNTIME_DIR")) |value| {
        if (std.fs.path.isAbsolute(value)) return value;
    }
    return privateTmpDir(allocator, "/tmp", @intCast(std.c.getuid()));
}

fn darwinUserTempDir(allocator: std.mem.Allocator) ?[]const u8 {
    if (builtin.os.tag != .macos) return null;
    var buf: [1024]u8 = undefined;
    const len = confstr(CS_DARWIN_USER_TEMP_DIR, &buf, buf.len);
    // len counts the NUL; 0 is failure, > buf.len is truncation
    if (len <= 1 or len > buf.len) return null;
    const dir = std.mem.trimEnd(u8, buf[0 .. len - 1], "/");
    if (dir.len == 0) return null;
    return allocator.dupe(u8, dir) catch null;
}

/// <base>/zmenu-<uid>, created 0700 or verified as a real dir owned by uid
/// with no group/other access
fn privateTmpDir(allocator: std.mem.Allocator, base: []const u8, uid: u32) ![]const u8 {
    const dir = try std.fmt.allocPrintSentinel(allocator, "{s}/zmenu-{d}", .{ base, uid }, 0);
    const rc = std.c.mkdir(dir, 0o700);
    if (rc != 0 and std.posix.errno(rc) != .EXIST) return error.PrivateTmpDirFailed;
    var st: std.c.Stat = undefined;
    if (lstat(dir, &st) != 0) return error.PrivateTmpDirFailed;
    const is_dir = (st.mode & std.c.S.IFMT) == std.c.S.IFDIR;
    if (!is_dir or st.uid != uid or (st.mode & 0o077) != 0) return error.PrivateTmpDirUnsafe;
    return dir;
}

test parseCommand {
    try std.testing.expectEqual(Command.set, parseCommand("SET").?);
    try std.testing.expectEqual(Command.append, parseCommand("append").?);
    try std.testing.expectEqual(Command.prepend, parseCommand("Prepend").?);
    try std.testing.expect(parseCommand("clear") == null);
}

const env_names = [_][:0]const u8{ "TMPDIR", "TMP", "TEMP", "XDG_RUNTIME_DIR" };

test "tempDir prefers TMPDIR, TMP, TEMP, skipping empty values" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const guard = try test_env.Guard.init(allocator, &env_names);
    defer guard.restore();
    for (env_names) |name| test_env.unset(name);

    test_env.set("TEMP", "/c");
    try std.testing.expectEqualStrings("/c", try tempDir(allocator));
    test_env.set("TMP", "/b");
    try std.testing.expectEqualStrings("/b", try tempDir(allocator));
    test_env.set("TMPDIR", "");
    try std.testing.expectEqualStrings("/b", try tempDir(allocator));
    test_env.set("TMPDIR", "/a");
    try std.testing.expectEqualStrings("/a", try tempDir(allocator));
}

test "tempDir fallback is never the shared /tmp" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const guard = try test_env.Guard.init(allocator, &env_names);
    defer guard.restore();
    for (env_names) |name| test_env.unset(name);

    const dir = try tempDir(allocator);
    try std.testing.expect(!std.mem.eql(u8, dir, "/tmp"));
    if (builtin.os.tag == .macos) {
        try std.testing.expect(std.mem.startsWith(u8, dir, "/var/folders/") or std.mem.startsWith(u8, dir, "/private/var/folders/"));
        try std.testing.expect(!std.mem.endsWith(u8, dir, "/"));
    }
}

test "tempDir uses absolute XDG_RUNTIME_DIR off darwin" {
    if (builtin.os.tag == .macos) return error.SkipZigTest;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const guard = try test_env.Guard.init(allocator, &env_names);
    defer guard.restore();
    for (env_names) |name| test_env.unset(name);
    test_env.set("XDG_RUNTIME_DIR", "/run/user/1000");
    try std.testing.expectEqualStrings("/run/user/1000", try tempDir(allocator));
}

test privateTmpDir {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const scratch = try test_env.Scratch.init(allocator, "usertmp");
    defer scratch.deinit();
    const me: u32 = @intCast(std.c.getuid());

    const dir = try privateTmpDir(allocator, scratch.root, me);
    var st: std.c.Stat = undefined;
    try std.testing.expectEqual(@as(c_int, 0), lstat(@ptrCast(dir.ptr), &st));
    try std.testing.expectEqual(@as(u32, 0o700), @as(u32, st.mode) & 0o777);
    // reuse is fine
    _ = try privateTmpDir(allocator, scratch.root, me);
    // loose permissions are rejected
    try std.testing.expectEqual(@as(c_int, 0), std.c.chmod(@ptrCast(dir.ptr), 0o755));
    try std.testing.expectError(error.PrivateTmpDirUnsafe, privateTmpDir(allocator, scratch.root, me));
    // a dir for another uid would be created by us, so the owner check rejects it
    try std.testing.expectError(error.PrivateTmpDirUnsafe, privateTmpDir(allocator, scratch.root, me + 1));
}

test "socket path limit on darwin sizes" {
    // darwin sockaddr_un.path is [104]u8: 103 bytes plus the NUL
    const darwin_limit = socketPathLimit(104);
    try std.testing.expectEqual(@as(usize, 103), darwin_limit);
    var buf: [108]u8 = undefined;
    @memset(&buf, 'a');
    try checkSocketPathLimit(buf[0..103], darwin_limit);
    try std.testing.expectError(error.SocketPathTooLong, checkSocketPathLimit(buf[0..104], darwin_limit));
    try std.testing.expectError(error.SocketPathTooLong, checkSocketPathLimit(buf[0..105], darwin_limit));
    try std.testing.expectError(error.SocketPathTooLong, checkSocketPathLimit(buf[0..108], darwin_limit));
    // linux sockaddr_un.path is [108]u8
    try std.testing.expectEqual(@as(usize, 107), socketPathLimit(108));
    if (builtin.os.tag == .macos) try std.testing.expectEqual(@as(usize, 103), max_socket_path_len);
}

test "socketPath rejects a menu id that overflows sockaddr_un" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const guard = try test_env.Guard.init(allocator, &env_names);
    defer guard.restore();
    for (env_names) |name| test_env.unset(name);
    // a typical macOS TMPDIR: /var/folders/xx/<30 chars>/T is 48 bytes
    const tmpdir = "/var/folders/ab/abcdefghijklmnopqrstuvwxyz0123/T";
    test_env.set("TMPDIR", tmpdir);
    // "<tmpdir>/zmenu.<id>.sock" is 60 + id bytes
    var ids: [64]u8 = undefined;
    @memset(&ids, 'a');
    const fits_len = max_socket_path_len - tmpdir.len - "/zmenu..sock".len;
    try std.testing.expectEqual(max_socket_path_len, (try socketPath(allocator, ids[0..fits_len])).len);
    try std.testing.expectError(error.SocketPathTooLong, socketPath(allocator, ids[0 .. fits_len + 1]));
    try std.testing.expectError(error.SocketPathTooLong, socketPath(allocator, &ids));

    var buf: [256]u8 = undefined;
    const msg = socketPathErrorMessage(&buf, error.SocketPathTooLong, try std.fs.path.join(allocator, &.{ tmpdir, "zmenu.x.sock" }));
    try std.testing.expect(std.mem.indexOf(u8, msg, "limit is") != null);
}

test "raw messages need a known command" {
    const allocator = std.testing.allocator;
    try validateRaw(allocator, "{\"v\":3,\"cmd\":\"set\",\"items\":[{\"label\":\"a\",\"actions\":[{\"mods\":\"cmd\",\"label\":\"b\"}]}]}");
    try validateRaw(allocator, "{\"cmd\":\"APPEND\",\"loading\":true}");
    try std.testing.expectError(error.UnknownCommand, validateRaw(allocator, "{\"cmd\":\"clear\"}"));
    try std.testing.expectError(error.MissingField, validateRaw(allocator, "{\"items\":[]}"));
    try std.testing.expectError(error.SyntaxError, validateRaw(allocator, "not json"));
}

pub fn opens(comptime n: usize) []const u8 {
    const buf: [n]u8 = comptime @splat('[');
    return &buf;
}

/// n opening then n closing brackets
pub fn nested(comptime n: usize) []const u8 {
    const buf: [2 * n]u8 = comptime blk: {
        var out: [2 * n]u8 = undefined;
        @memset(out[0..n], '[');
        @memset(out[n..], ']');
        break :blk out;
    };
    return &buf;
}

test "checkDepth allows 64 levels and rejects 65" {
    try checkDepth(comptime nested(64));
    try std.testing.expectError(error.TooDeep, checkDepth(comptime nested(65)));
}

test "checkDepth ignores brackets inside strings and escaped quotes" {
    try checkDepth("{\"a\":\"" ++ comptime opens(100) ++ "\"}");
    try checkDepth("{\"a\":\"\\\"" ++ comptime opens(100) ++ "\"}");
}

test "validateRaw rejects a deeply nested item" {
    const payload = "{\"cmd\":\"set\",\"items\":[{\"label\":\"a\",\"x\":" ++ comptime nested(256) ++ "}]}";
    try std.testing.expectError(error.TooDeep, validateRaw(std.testing.allocator, payload));
}
