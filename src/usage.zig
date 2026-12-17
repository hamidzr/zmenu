//! opt-in anonymous usage counts, docs/adr/0001-native-usage-event.md in the analytics repo.
//! two events, no ids: app-active (at most once per UTC day) and item-selected (every completed
//! selection). what leaves the machine is the payload below and nothing else; the server sets the
//! hostname and user agent. surface is `cli`: zmenu is a command-line tool (stdin/IPC in, stdout
//! out) shipped by Homebrew, not an App Store app, so the ADR's cli rules apply: a config switch,
//! never when DO_NOT_TRACK or CI is set, a README paragraph instead of a store form.
//! sending is fire and forget: a detached curl with a short timeout, never retried, failures dropped.
const std = @import("std");
const builtin = @import("builtin");
const cache = @import("cache.zig");
const io_compat = @import("io_compat.zig");
const time_compat = @import("time_compat.zig");

pub const url = "https://growth.lbyte.app/public/native-event-v1";
pub const slug = "zmenu";
pub const surface = "cli";
pub const event_app_active = "app-active";
pub const event_item_selected = "item-selected";

/// posts one JSON body and ignores the answer; must not block, throw or retry
pub const Transport = *const fn (body: []const u8) void;

pub const Options = struct {
    enabled: bool,
    version: []const u8,
    debug: bool,
    transport: Transport = curlTransport,
};

/// DO_NOT_TRACK or CI set at all (any value) means never send; CI runs are not usage
pub fn blockedByEnv() bool {
    return std.c.getenv("DO_NOT_TRACK") != null or std.c.getenv("CI") != null;
}

/// the request body, or null when the version would be rejected (never send a malformed one)
pub fn payload(allocator: std.mem.Allocator, event: []const u8, version: []const u8, debug: bool) std.mem.Allocator.Error!?[]u8 {
    if (!validVersion(version)) return null;
    return try std.fmt.allocPrint(
        allocator,
        "{{\"slug\":\"{s}\",\"surface\":\"{s}\",\"event\":\"{s}\",\"version\":\"{s}\"{s}}}",
        .{ slug, surface, event, version, if (debug) ",\"debug\":true" else "" },
    );
}

/// up to 32 characters of [0-9A-Za-z.+-], the growth route's rule
fn validVersion(version: []const u8) bool {
    if (version.len == 0 or version.len > 32) return false;
    for (version) |c| {
        if (!std.ascii.isAlphanumeric(c) and c != '.' and c != '+' and c != '-') return false;
    }
    return true;
}

fn permitted(options: Options) bool {
    return options.enabled and !blockedByEnv();
}

/// one completed selection; repeats count
pub fn itemSelected(allocator: std.mem.Allocator, options: Options) void {
    if (!permitted(options)) return;
    send(allocator, options, event_item_selected);
}

/// zmenu was used; counts once per UTC day while opted in. The day is stamped before the
/// send, and when it cannot be stamped nothing is sent, so a failure never turns into a retry
pub fn appActive(allocator: std.mem.Allocator, options: Options, unix_seconds: i64) void {
    if (!permitted(options)) return;
    var day_buf: [10]u8 = undefined;
    const day = utcDay(&day_buf, unix_seconds);
    const path = dayFilePath(allocator) catch return;
    if (lastDay(allocator, path)) |last| {
        if (std.mem.eql(u8, last, day)) return;
    }
    stampDay(path, day) catch return;
    send(allocator, options, event_app_active);
}

fn send(allocator: std.mem.Allocator, options: Options, event: []const u8) void {
    const body = (payload(allocator, event, options.version, options.debug) catch return) orelse return;
    options.transport(body);
}

fn utcDay(buf: *[10]u8, unix_seconds: i64) []const u8 {
    const secs: u64 = if (unix_seconds < 0) 0 else @intCast(unix_seconds);
    const epoch_day = (std.time.epoch.EpochSeconds{ .secs = secs }).getEpochDay();
    const year_day = epoch_day.calculateYearDay();
    const month_day = year_day.calculateMonthDay();
    return std.fmt.bufPrint(buf, "{d:0>4}-{d:0>2}-{d:0>2}", .{
        year_day.year,
        month_day.month.numeric(),
        month_day.day_index + 1,
    }) catch unreachable;
}

fn dayFilePath(allocator: std.mem.Allocator) ![]const u8 {
    const dir = try cache.baseDir(allocator);
    return std.fs.path.join(allocator, &.{ dir, "usage-last-active" });
}

fn lastDay(allocator: std.mem.Allocator, path: []const u8) ?[]const u8 {
    const file = io_compat.openFileAbsolute(path, .{}) catch return null;
    defer io_compat.closeFile(file);
    const contents = io_compat.readAllFile(allocator, file, 64) catch return null;
    return std.mem.trim(u8, contents, " \t\r\n");
}

fn stampDay(path: []const u8, day: []const u8) !void {
    const dir = std.fs.path.dirname(path) orelse return error.InvalidPath;
    _ = try std.Io.Dir.cwd().createDirPathStatus(io_compat.globalIo(), dir, std.Io.File.Permissions.fromMode(0o700));
    const file = try io_compat.createFileAbsolute(path, .{ .truncate = true, .permissions = std.Io.File.Permissions.fromMode(0o600) });
    defer io_compat.closeFile(file);
    try io_compat.filePrint(file, "{s}\n", .{day});
}

/// detached curl: it outlives the process, so a send right before exit still goes out.
/// stdio is discarded, the timeout is short, and nothing waits for the child
fn curlTransport(body: []const u8) void {
    const argv = [_][]const u8{
        "/usr/bin/curl", "--silent", "--output", "/dev/null",                      "--max-time", "3",
        "--request",     "POST",     "--header", "content-type: application/json", "--data",     body,
        url,
    };
    _ = std.process.spawn(io_compat.globalIo(), .{
        .argv = &argv,
        .stdin = .ignore,
        .stdout = .ignore,
        .stderr = .ignore,
    }) catch {};
}

// process-wide setup: main configures it once, the accept paths report through it

var configured: ?Options = null;

pub fn configure(options: Options) void {
    configured = options;
}

/// the build's own options: debug builds say so, release builds do not
pub fn forBuild(enabled: bool, version: []const u8) Options {
    return .{ .enabled = enabled, .version = version, .debug = builtin.mode == .debug };
}

pub fn reportAppActive() void {
    const options = configured orelse return;
    if (!options.enabled) return;
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    appActive(arena.allocator(), options, time_compat.unixTimestamp());
}

pub fn reportItemSelected() void {
    const options = configured orelse return;
    if (!options.enabled) return;
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    itemSelected(arena.allocator(), options);
}

// tests

const test_env = @import("test_env.zig");

var recorded = std.ArrayList(u8).empty;

fn record(body: []const u8) void {
    recorded.appendSlice(std.heap.page_allocator, body) catch return;
    recorded.append(std.heap.page_allocator, '\n') catch return;
}

fn resetRecorded() void {
    recorded.clearRetainingCapacity();
}

const Env = struct {
    guard: test_env.Guard,
    scratch: test_env.Scratch,

    fn init(allocator: std.mem.Allocator, comptime name: []const u8) !Env {
        const scratch = try test_env.Scratch.init(allocator, name);
        const guard = try test_env.Guard.init(allocator, &.{ "XDG_CACHE_HOME", "DO_NOT_TRACK", "CI" });
        test_env.set("XDG_CACHE_HOME", scratch.root);
        test_env.unset("DO_NOT_TRACK");
        test_env.unset("CI");
        resetRecorded();
        return .{ .guard = guard, .scratch = scratch };
    }

    fn deinit(self: Env) void {
        self.guard.restore();
        self.scratch.deinit();
    }
};

fn testOptions(enabled: bool) Options {
    return .{ .enabled = enabled, .version = "0.1.1+3.gabc1234", .debug = false, .transport = record };
}

test "off sends nothing and writes no state" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const env = try Env.init(allocator, "usage-off");
    defer env.deinit();

    appActive(allocator, testOptions(false), 1_800_000_000);
    itemSelected(allocator, testOptions(false));
    try std.testing.expectEqualStrings("", recorded.items);
    try std.testing.expectError(error.FileNotFound, io_compat.openFileAbsolute(try env.scratch.path("/gmenu/usage-last-active"), .{}));
}

test "opt-in sends the right payloads, app-active once per UTC day" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const env = try Env.init(allocator, "usage-on");
    defer env.deinit();

    const day1: i64 = 1_800_000_000; // 2027-01-15 08:00:00 UTC
    appActive(allocator, testOptions(true), day1);
    appActive(allocator, testOptions(true), day1 + 3600);
    itemSelected(allocator, testOptions(true));
    itemSelected(allocator, testOptions(true));
    try std.testing.expectEqualStrings(
        \\{"slug":"zmenu","surface":"cli","event":"app-active","version":"0.1.1+3.gabc1234"}
        \\{"slug":"zmenu","surface":"cli","event":"item-selected","version":"0.1.1+3.gabc1234"}
        \\{"slug":"zmenu","surface":"cli","event":"item-selected","version":"0.1.1+3.gabc1234"}
        \\
    , recorded.items);

    // the next UTC day counts again
    resetRecorded();
    appActive(allocator, testOptions(true), day1 + 86_400);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, recorded.items, "app-active"));

    // debug builds say so
    resetRecorded();
    var debug_options = testOptions(true);
    debug_options.debug = true;
    itemSelected(allocator, debug_options);
    try std.testing.expectEqualStrings(
        \\{"slug":"zmenu","surface":"cli","event":"item-selected","version":"0.1.1+3.gabc1234","debug":true}
        \\
    , recorded.items);
}

test "DO_NOT_TRACK and CI block sending, even opted in" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const env = try Env.init(allocator, "usage-blocked");
    defer env.deinit();

    for ([_][:0]const u8{ "DO_NOT_TRACK", "CI" }) |name| {
        test_env.set(name, "1");
        appActive(allocator, testOptions(true), 1_800_000_000);
        itemSelected(allocator, testOptions(true));
        try std.testing.expectEqualStrings("", recorded.items);
        test_env.unset(name);
    }
    // a blocked launch did not stamp the day: once unblocked, today's app-active still goes out
    appActive(allocator, testOptions(true), 1_800_000_000);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, recorded.items, "app-active"));
}

test "a version the route would reject is never sent" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const env = try Env.init(allocator, "usage-version");
    defer env.deinit();

    var options = testOptions(true);
    options.version = "has space";
    itemSelected(allocator, options);
    options.version = "";
    itemSelected(allocator, options);
    options.version = "0123456789012345678901234567890123";
    itemSelected(allocator, options);
    try std.testing.expectEqualStrings("", recorded.items);
}

test "utcDay formats epoch seconds" {
    var buf: [10]u8 = undefined;
    try std.testing.expectEqualStrings("1970-01-01", utcDay(&buf, 0));
    try std.testing.expectEqualStrings("2027-01-15", utcDay(&buf, 1_800_000_000));
}

test "forBuild marks only debug builds and keeps the switch" {
    const on = forBuild(true, "0.1.1");
    try std.testing.expect(on.enabled);
    try std.testing.expectEqual(builtin.mode == .debug, on.debug);
    try std.testing.expect(!forBuild(false, "0.1.1").enabled);
}
