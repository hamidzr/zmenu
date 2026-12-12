const std = @import("std");

pub const EnvError = std.mem.Allocator.Error || error{EnvironmentVariableNotFound};

pub fn globalIo() std.Io {
    return std.Io.Threaded.global_single_threaded.io();
}

pub fn openFileAbsolute(path: []const u8, options: std.Io.Dir.OpenFileOptions) !std.Io.File {
    return std.Io.Dir.openFileAbsolute(globalIo(), path, options);
}

pub fn createFileAbsolute(path: []const u8, options: std.Io.Dir.CreateFileOptions) !std.Io.File {
    return std.Io.Dir.createFileAbsolute(globalIo(), path, options);
}

pub fn deleteFileAbsolute(path: []const u8) !void {
    try std.Io.Dir.deleteFileAbsolute(globalIo(), path);
}

pub fn accessAbsolute(path: []const u8, options: std.Io.Dir.AccessOptions) !void {
    try std.Io.Dir.accessAbsolute(globalIo(), path, options);
}

pub fn closeFile(file: std.Io.File) void {
    file.close(globalIo());
}

pub fn stdoutPrint(comptime fmt: []const u8, args: anytype) !void {
    try filePrint(std.Io.File.stdout(), fmt, args);
}

pub fn stderrPrint(comptime fmt: []const u8, args: anytype) !void {
    try filePrint(std.Io.File.stderr(), fmt, args);
}

pub fn filePrint(file: anytype, comptime fmt: []const u8, args: anytype) !void {
    const file_value: std.Io.File = switch (@typeInfo(@TypeOf(file))) {
        .pointer => file.*,
        else => file,
    };
    const msg = try std.fmt.allocPrint(std.heap.page_allocator, fmt, args);
    defer std.heap.page_allocator.free(msg);
    try std.Io.File.writeStreamingAll(file_value, globalIo(), msg);
}

pub fn writeAll(fd: std.posix.fd_t, bytes: []const u8) !void {
    const file: std.Io.File = .{
        .handle = fd,
        .flags = .{ .nonblocking = false },
    };
    try file.writeStreamingAll(globalIo(), bytes);
}

pub fn readAllFromFd(allocator: std.mem.Allocator, fd: std.posix.fd_t, max_bytes: usize) ![]u8 {
    var out = std.ArrayList(u8).empty;
    errdefer out.deinit(allocator);

    var buf: [4096]u8 = undefined;
    while (true) {
        const n = try std.posix.read(fd, &buf);
        if (n == 0) break;
        // out.items.len never exceeds max_bytes, so this cannot underflow even
        // when a single read returns more than max_bytes
        if (n > max_bytes - out.items.len) return error.StreamTooLong;
        try out.appendSlice(allocator, buf[0..n]);
    }

    return out.toOwnedSlice(allocator);
}

pub fn readByte(fd: std.posix.fd_t) !u8 {
    var byte: [1]u8 = undefined;
    const n = try std.posix.read(fd, &byte);
    if (n == 0) return error.EndOfStream;
    return byte[0];
}

pub fn readAllFile(allocator: std.mem.Allocator, file: std.Io.File, max_bytes: usize) ![]u8 {
    return readAllFromFd(allocator, file.handle, max_bytes);
}

/// `text` unchanged when valid UTF-8, else a copy with each invalid byte
/// replaced by U+FFFD. std.json stringifies invalid UTF-8 as a byte array,
/// so anything headed for JSON text must go through this first.
pub fn sanitizeUtf8(allocator: std.mem.Allocator, text: []const u8) std.mem.Allocator.Error![]const u8 {
    if (std.unicode.utf8ValidateSlice(text)) return text;
    var out = std.ArrayList(u8).empty;
    errdefer out.deinit(allocator);
    var i: usize = 0;
    while (i < text.len) {
        const len = std.unicode.utf8ByteSequenceLength(text[i]) catch 0;
        const sequence = text[i..@min(text.len, i + len)];
        if (len == 0 or sequence.len < len or (std.unicode.utf8Decode(sequence) catch null) == null) {
            try out.appendSlice(allocator, "\u{FFFD}");
            i += 1;
            continue;
        }
        try out.appendSlice(allocator, sequence);
        i += sequence.len;
    }
    return out.toOwnedSlice(allocator);
}

test sanitizeUtf8 {
    const allocator = std.testing.allocator;
    const plain = "caf\u{e9} \u{1F600}";
    try std.testing.expect((try sanitizeUtf8(allocator, plain)).ptr == plain.ptr);
    const replaced = try sanitizeUtf8(allocator, "a\xffb\xc3c\xe6\x9d");
    defer allocator.free(replaced);
    try std.testing.expectEqualStrings("a\u{FFFD}b\u{FFFD}c\u{FFFD}\u{FFFD}", replaced);
    try std.testing.expect(std.unicode.utf8ValidateSlice(replaced));
    const strays = try sanitizeUtf8(allocator, "\x80\xf8x");
    defer allocator.free(strays);
    try std.testing.expectEqualStrings("\u{FFFD}\u{FFFD}x", strays);
}

pub fn getEnvVarOwned(allocator: std.mem.Allocator, name: []const u8) EnvError![]const u8 {
    const name_z = try allocator.dupeSentinel(u8, name, 0);
    defer allocator.free(name_z);

    const value_ptr = std.c.getenv(name_z) orelse return error.EnvironmentVariableNotFound;
    return allocator.dupe(u8, std.mem.sliceTo(value_ptr, 0));
}

/// null when the variable is unset, empty or relative. XDG base dirs must be absolute and
/// relative ones ignored; a relative value would also resolve against the cwd and trip the
/// *Absolute file calls
pub fn getEnvAbsolutePathOwned(allocator: std.mem.Allocator, name: []const u8) std.mem.Allocator.Error!?[]const u8 {
    const value = try getEnvVarOwnedOptional(allocator, name) orelse return null;
    if (!std.fs.path.isAbsolute(value)) return null;
    return value;
}

/// null when the variable is unset
pub fn getEnvVarOwnedOptional(allocator: std.mem.Allocator, name: []const u8) std.mem.Allocator.Error!?[]const u8 {
    return getEnvVarOwned(allocator, name) catch |err| switch (err) {
        error.EnvironmentVariableNotFound => null,
        error.OutOfMemory => |e| e,
    };
}
