const std = @import("std");
const builtin = @import("builtin");
const io_compat = @import("io_compat.zig");
const test_env = @import("test_env.zig");

pub const State = struct {
    last_query: []const u8,
    last_selection: []const u8,
    last_selection_time: i64,
};

pub fn load(allocator: std.mem.Allocator, menu_id: []const u8) !?State {
    const path = try cacheFilePath(allocator, menu_id);
    const file = io_compat.openFileAbsolute(path, .{}) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
    defer io_compat.closeFile(file);

    const contents = try io_compat.readAllFile(allocator, file, 64 * 1024);
    var last_query: []const u8 = "";
    var last_selection: []const u8 = "";
    var last_selection_time: i64 = 0;

    var iter = std.mem.splitScalar(u8, contents, '\n');
    while (iter.next()) |line| {
        const trimmed = std.mem.trim(u8, line, " \t\r");
        if (fieldValue(trimmed, "last_query:")) |value| {
            last_query = unquote(allocator, value);
        } else if (fieldValue(trimmed, "last_selection:")) |value| {
            last_selection = unquote(allocator, value);
        } else if (fieldValue(trimmed, "last_selection_time:") orelse fieldValue(trimmed, "last_entry_time:")) |value| {
            // last_entry_time is the legacy gmenu name
            last_selection_time = std.fmt.parseInt(i64, value, 10) catch 0;
        }
    }

    if (last_query.len == 0 and last_selection.len == 0) return null;

    return .{
        .last_query = last_query,
        .last_selection = last_selection,
        .last_selection_time = last_selection_time,
    };
}

test "values with invalid UTF-8 save and load back sanitized, without stray quotes" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const scratch = try test_env.Scratch.init(allocator, "cache-utf8");
    defer scratch.deinit();
    const guard = try test_env.Guard.init(allocator, &.{"XDG_CACHE_HOME"});
    defer guard.restore();
    test_env.set("XDG_CACHE_HOME", scratch.root);

    // the leading space forces the quoted form, where raw invalid bytes
    // would make the JSON string unparseable on load
    try save(allocator, "work", .{ .last_query = " \xff", .last_selection = "a\n\xfe", .last_selection_time = 1 });
    const loaded = (try load(allocator, "work")).?;
    try std.testing.expectEqualStrings(" \u{FFFD}", loaded.last_query);
    try std.testing.expectEqualStrings("a\n\u{FFFD}", loaded.last_selection);
}

pub const StartQuery = struct {
    query: []const u8,
    /// came from the cache rather than the user; never auto-accept on it
    restored: bool,
};

/// an explicit initial query wins; otherwise, with a menu id and restore on,
/// the cached last query. A cache that cannot be read starts empty.
pub fn startQuery(allocator: std.mem.Allocator, initial_query: []const u8, menu_id: []const u8, restore: bool) StartQuery {
    if (initial_query.len > 0 or menu_id.len == 0 or !restore) return .{ .query = initial_query, .restored = false };
    const cached = (load(allocator, menu_id) catch null) orelse return .{ .query = "", .restored = false };
    return .{ .query = cached.last_query, .restored = cached.last_query.len > 0 };
}

fn fieldValue(line: []const u8, key: []const u8) ?[]const u8 {
    if (!std.mem.startsWith(u8, line, key)) return null;
    return std.mem.trim(u8, line[key.len..], " \t");
}

/// a double-quoted value is a JSON string (also a YAML double-quoted scalar);
/// anything else, or a quote that does not parse, is taken as written
fn unquote(allocator: std.mem.Allocator, value: []const u8) []const u8 {
    if (value.len < 2 or value[0] != '"' or value[value.len - 1] != '"') return value;
    return std.json.parseFromSliceLeaky([]const u8, allocator, value, .{ .allocate = .alloc_always }) catch value;
}

/// written bare unless trimming on load or a line break would change it
fn needsQuotes(value: []const u8) bool {
    if (value.len == 0) return false;
    if (std.mem.indexOfAny(u8, value, "\n\r") != null) return true;
    if (value[0] == '"' or std.mem.indexOfScalar(u8, " \t", value[0]) != null) return true;
    return std.mem.indexOfScalar(u8, " \t", value[value.len - 1]) != null;
}

fn quoted(value: []const u8) std.fmt.Alt([]const u8, formatValue) {
    return .{ .data = value };
}

fn formatValue(value: []const u8, writer: *std.Io.Writer) std.Io.Writer.Error!void {
    if (!needsQuotes(value)) return writer.writeAll(value);
    try std.json.Stringify.encodeJsonString(value, .{}, writer);
}

pub fn save(allocator: std.mem.Allocator, menu_id: []const u8, state: State) !void {
    const dir = try cacheDir(allocator, menu_id);
    _ = try std.Io.Dir.cwd().createDirPathStatus(io_compat.globalIo(), dir, std.Io.File.Permissions.fromMode(0o700));
    const path = try cacheFilePath(allocator, menu_id);

    const file = try io_compat.createFileAbsolute(path, .{ .truncate = true, .permissions = std.Io.File.Permissions.fromMode(0o600) });
    defer io_compat.closeFile(file);

    // a quoted value is written as JSON, which only parses back when it is
    // valid UTF-8; stdin labels are arbitrary bytes, so clean them first
    const last_query = try io_compat.sanitizeUtf8(allocator, state.last_query);
    const last_selection = try io_compat.sanitizeUtf8(allocator, state.last_selection);
    try io_compat.filePrint(
        file,
        "last_query: {f}\nlast_selection: {f}\nlast_selection_time: {d}\n",
        .{ quoted(last_query), quoted(last_selection), state.last_selection_time },
    );
}

fn cacheFilePath(allocator: std.mem.Allocator, menu_id: []const u8) ![]const u8 {
    const dir = try cacheDir(allocator, menu_id);
    return std.fs.path.join(allocator, &.{ dir, "cache.yaml" });
}

/// the gmenu cache root, shared by all menu ids
pub fn baseDir(allocator: std.mem.Allocator) ![]const u8 {
    return cacheDir(allocator, "");
}

fn cacheDir(allocator: std.mem.Allocator, menu_id: []const u8) ![]const u8 {
    const root = try cacheRoot(allocator);
    const base = try std.fs.path.join(allocator, &.{ root, "gmenu" });
    if (menu_id.len == 0) return base;
    return std.fs.path.join(allocator, &.{ base, menu_id });
}

fn cacheRoot(allocator: std.mem.Allocator) ![]const u8 {
    if (try io_compat.getEnvAbsolutePathOwned(allocator, "XDG_CACHE_HOME")) |dir| return dir;

    const home = try io_compat.getEnvAbsolutePathOwned(allocator, "HOME") orelse return error.EnvironmentVariableNotFound;
    if (builtin.os.tag == .macos) {
        return std.fs.path.join(allocator, &.{ home, "Library", "Caches" });
    }
    return std.fs.path.join(allocator, &.{ home, ".cache" });
}

test "save then load round-trips, legacy keys still parse" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const scratch = try test_env.Scratch.init(allocator, "cache");
    defer scratch.deinit();
    const root = scratch.root;
    const guard = try test_env.Guard.init(allocator, &.{"XDG_CACHE_HOME"});
    defer guard.restore();
    test_env.set("XDG_CACHE_HOME", root);

    try std.testing.expect(try load(allocator, "work") == null);

    try save(allocator, "work", .{ .last_query = "fire", .last_selection = "Firefox", .last_selection_time = 42 });
    const loaded = (try load(allocator, "work")).?;
    try std.testing.expectEqualStrings("fire", loaded.last_query);
    try std.testing.expectEqualStrings("Firefox", loaded.last_selection);
    try std.testing.expectEqual(@as(i64, 42), loaded.last_selection_time);

    const legacy = try io_compat.createFileAbsolute(try scratch.path("/gmenu/work/cache.yaml"), .{ .truncate = true });
    try io_compat.filePrint(legacy, "  last_query:  q  \r\nlast_entry_time: 7\nunknown: x\n", .{});
    io_compat.closeFile(legacy);
    const old = (try load(allocator, "work")).?;
    try std.testing.expectEqualStrings("q", old.last_query);
    try std.testing.expectEqualStrings("", old.last_selection);
    try std.testing.expectEqual(@as(i64, 7), old.last_selection_time);
}

test "queries with edge whitespace, line breaks or quotes round-trip" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const scratch = try test_env.Scratch.init(allocator, "cache-quote");
    defer scratch.deinit();
    const guard = try test_env.Guard.init(allocator, &.{"XDG_CACHE_HOME"});
    defer guard.restore();
    test_env.set("XDG_CACHE_HOME", scratch.root);

    // "g " is a scope prefix: dropping the space would turn the scope off
    for ([_][]const u8{ "g ", " lead", "tab\t", "a\nlast_query: x", "\"quoted\"", "plain words", "say \"hi\"" }) |query| {
        try save(allocator, "work", .{ .last_query = query, .last_selection = query, .last_selection_time = 3 });
        const loaded = (try load(allocator, "work")).?;
        try std.testing.expectEqualStrings(query, loaded.last_query);
        try std.testing.expectEqualStrings(query, loaded.last_selection);
        try std.testing.expectEqual(@as(i64, 3), loaded.last_selection_time);
    }
}

test "start query: explicit beats cache, restore can be turned off" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const scratch = try test_env.Scratch.init(allocator, "cache-start");
    defer scratch.deinit();
    const guard = try test_env.Guard.init(allocator, &.{"XDG_CACHE_HOME"});
    defer guard.restore();
    test_env.set("XDG_CACHE_HOME", scratch.root);

    const none = startQuery(allocator, "", "work", true);
    try std.testing.expectEqualStrings("", none.query);
    try std.testing.expect(!none.restored);

    try save(allocator, "work", .{ .last_query = "fire", .last_selection = "Firefox", .last_selection_time = 1 });
    const restored = startQuery(allocator, "", "work", true);
    try std.testing.expectEqualStrings("fire", restored.query);
    try std.testing.expect(restored.restored);

    const off = startQuery(allocator, "", "work", false);
    try std.testing.expectEqualStrings("", off.query);
    try std.testing.expect(!off.restored);

    const explicit = startQuery(allocator, "term", "work", true);
    try std.testing.expectEqualStrings("term", explicit.query);
    try std.testing.expect(!explicit.restored);

    const no_menu = startQuery(allocator, "", "", true);
    try std.testing.expect(!no_menu.restored);

    try save(allocator, "work", .{ .last_query = "", .last_selection = "Firefox", .last_selection_time = 2 });
    const empty = startQuery(allocator, "", "work", true);
    try std.testing.expectEqualStrings("", empty.query);
    try std.testing.expect(!empty.restored);
}

test "empty or relative XDG_CACHE_HOME falls back to HOME" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const guard = try test_env.Guard.init(allocator, &.{ "XDG_CACHE_HOME", "HOME" });
    defer guard.restore();
    test_env.set("HOME", "/h");
    const expected = if (builtin.os.tag == .macos) "/h/Library/Caches" else "/h/.cache";
    for ([_][:0]const u8{ "", "relative/cache" }) |value| {
        test_env.set("XDG_CACHE_HOME", value);
        try std.testing.expectEqualStrings(expected, try cacheRoot(allocator));
    }
    test_env.set("HOME", "relative");
    try std.testing.expectError(error.EnvironmentVariableNotFound, cacheRoot(allocator));
}
