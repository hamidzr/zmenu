const std = @import("std");
const appconfig = @import("../config.zig");

/// where the setting that failed came from, filled in as each layer reads it
/// so a parse error can name its flag, env var or config key
pub const Diag = struct {
    /// flag, env var name, or config key
    source: []const u8 = "",
    /// the offending value; null when the source itself carries it or is missing one
    value: ?[]const u8 = null,
    /// config file path and 1-based line when the source is a config key
    file: ?[]const u8 = null,
    line: usize = 0,
    /// flags this build does not know; reported as warnings, never errors
    unknown_flags: std.ArrayList([]const u8) = .empty,
    /// bad settings that were worked around instead of stopping startup, one ready-to-print line each
    warnings: std.ArrayList([]const u8) = .empty,

    pub fn set(self: *Diag, source: []const u8, value: ?[]const u8) void {
        self.source = source;
        self.value = value;
    }

    /// record the current source as a warning; `outcome` says what happens instead
    pub fn warn(self: *Diag, allocator: std.mem.Allocator, err: anyerror, outcome: []const u8) !void {
        const problem = try formatError(allocator, self, err);
        defer allocator.free(problem);
        const line = try std.fmt.allocPrint(allocator, "{s} ({s})", .{ problem, outcome });
        errdefer allocator.free(line);
        try self.warnings.append(allocator, line);
    }
};

/// what was wrong with the value, in words; null for errors that are not about a setting
pub fn describe(err: anyerror) ?[]const u8 {
    return switch (err) {
        error.MissingValue => "needs a value",
        error.InvalidBool => "expected true or false (also yes/no, on/off, 1/0)",
        error.InvalidColor => "expected a hex color like #RRGGBB or #RRGGBBAA, or none",
        error.InvalidCharacter, error.Overflow => "expected a number",
        error.SizeOutOfRange => "expected a size from 0 to 100000",
        error.InvalidSearchMethod => "expected direct, fuzzy, fuzzy1, fuzzy3 or default",
        error.InvalidNumericSelectionMode => "expected off, on or auto",
        error.InvalidMenuId => "menu id allows letters, digits, '-', '_' and '.', up to 64 chars, not starting with '.'",
        error.InvalidConfigKey => "unknown config key",
        error.MissingColon => "expected 'key: value' (missing colon)",
        error.IncompatibleModes => "--terminal cannot be combined with --follow-stdin or --ipc-only (terminal mode reads a piped item list once)",
        error.ConfigKeyStyleConflict => "set with both snake_case and camelCase spellings",
        error.PathAlreadyExists => "file already exists; edit or remove it first",
        else => null,
    };
}

/// warning for a flag this build ignores; one line, no prefix or newline
pub fn formatUnknownFlag(allocator: std.mem.Allocator, flag: []const u8) ![]u8 {
    if (std.mem.startsWith(u8, flag, "--") and std.mem.indexOfScalar(u8, flag, '=') != null) {
        return std.fmt.allocPrint(allocator, "ignoring unknown flag {s} (most flags take no '=': pass a value as a separate argument); see zmenu --help", .{flag});
    }
    return std.fmt.allocPrint(allocator, "ignoring unknown flag {s}; see zmenu --help", .{flag});
}

/// one line, no "zmenu: " prefix and no newline
pub fn formatError(allocator: std.mem.Allocator, diag: *const Diag, err: anyerror) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(allocator);
    errdefer out.deinit();
    const w = &out.writer;
    if (diag.file) |file| {
        if (diag.line > 0) try w.print("{s} line {d}: ", .{ file, diag.line }) else try w.print("{s}: ", .{file});
    }
    if (diag.source.len > 0) try w.print("{s}: ", .{diag.source});
    const problem = describe(err);
    try w.writeAll(problem orelse @errorName(err));
    if (diag.value) |value| {
        if (err != error.MissingValue and err != error.InvalidConfigKey and err != error.ConfigKeyStyleConflict) {
            try w.print(", got \"{s}\"", .{value});
        }
    }
    if (problem != null) try w.writeAll("; see zmenu --help");
    return out.toOwnedSlice();
}

/// sides of the terminal/streaming conflict that were asked for on this command line
pub const ModeFlags = struct { terminal: bool, streaming: bool };

/// Two conflicting flags are an error. When a config file or env var is on one
/// side, releases up to 0.1.1 started anyway, so keep starting with a warning:
/// the flag wins, and terminal mode wins when neither side is a flag.
pub fn resolveModes(allocator: std.mem.Allocator, config: *appconfig.Config, diag: *Diag, flags: ModeFlags) !void {
    validateModes(config) catch |err| {
        if (flags.terminal and flags.streaming) return err;
        if (flags.streaming) {
            config.terminal_mode = false;
            return diag.warn(allocator, err, "ignoring terminal mode");
        }
        config.follow_stdin = false;
        config.ipc_only = false;
        try diag.warn(allocator, err, "using terminal mode");
    };
}

/// terminal mode reads stdin once and exits; streaming modes need the GUI,
/// so combining them is an error instead of silently ignoring one side
pub fn validateModes(config: *const appconfig.Config) !void {
    if (config.terminal_mode and (config.follow_stdin or config.ipc_only)) {
        return error.IncompatibleModes;
    }
}

pub fn applySearchMethod(config: *appconfig.Config, value: []const u8) !void {
    for ([_]@TypeOf(config.search.method){ .direct, .fuzzy, .fuzzy1, .fuzzy3, .default }) |method| {
        if (std.ascii.eqlIgnoreCase(value, @tagName(method))) {
            config.search.method = method;
            return;
        }
    }
    return error.InvalidSearchMethod;
}

pub fn parseBool(value: []const u8) !bool {
    if (eqlAnyIgnoreCase(value, &.{ "true", "1", "yes", "on" })) return true;
    if (eqlAnyIgnoreCase(value, &.{ "false", "0", "no", "off" })) return false;
    return error.InvalidBool;
}

/// bool words map to on/off, plus auto
pub fn parseNumericSelectionMode(value: []const u8) !appconfig.NumericSelectionMode {
    if (std.ascii.eqlIgnoreCase(value, "auto")) return .auto;
    const enabled = parseBool(value) catch return error.InvalidNumericSelectionMode;
    return if (enabled) .on else .off;
}

fn eqlAnyIgnoreCase(value: []const u8, words: []const []const u8) bool {
    for (words) |word| {
        if (std.ascii.eqlIgnoreCase(value, word)) return true;
    }
    return false;
}

pub fn parseColorOptional(value: []const u8) !?appconfig.Color {
    const trimmed = std.mem.trim(u8, value, " \t");
    if (trimmed.len == 0) return null;
    if (std.ascii.eqlIgnoreCase(trimmed, "none") or std.ascii.eqlIgnoreCase(trimmed, "default")) {
        return null;
    }
    return try parseHexColor(trimmed);
}

fn parseHexColor(value: []const u8) !appconfig.Color {
    var hex = value;
    if (hex.len > 0 and hex[0] == '#') {
        hex = hex[1..];
    }
    if (hex.len != 6 and hex.len != 8) return error.InvalidColor;

    const r = try parseHexByte(hex[0..2]);
    const g = try parseHexByte(hex[2..4]);
    const b = try parseHexByte(hex[4..6]);
    const a: u8 = if (hex.len == 8) try parseHexByte(hex[6..8]) else 255;

    return .{
        .r = @as(f64, @floatFromInt(r)) / 255.0,
        .g = @as(f64, @floatFromInt(g)) / 255.0,
        .b = @as(f64, @floatFromInt(b)) / 255.0,
        .a = @as(f64, @floatFromInt(a)) / 255.0,
    };
}

fn parseHexByte(value: []const u8) !u8 {
    for (value) |c| if (!std.ascii.isHex(c)) return error.InvalidColor;
    return std.fmt.parseInt(u8, value, 16);
}

/// a size or other numeric setting; nan and inf parse as floats but are not sizes
pub fn parseNumber(value: []const u8) !f64 {
    const number = try std.fmt.parseFloat(f64, value);
    if (!std.math.isFinite(number)) return error.InvalidCharacter;
    return number;
}

/// upper bound for any size setting; far above real screens, far below integer overflow
pub const max_size: f64 = 100_000;

/// a size setting: a finite number from 0 to `max_size`
pub fn parseSize(value: []const u8) !f64 {
    const number = try parseNumber(value);
    if (number < 0 or number > max_size) return error.SizeOutOfRange;
    return number;
}

/// a size from a config file or env var: one outside 0..max_size is pulled to the
/// nearest limit with a warning. These persist across upgrades and releases up to
/// 0.1.1 accepted them, so they must not stop the menu. diag must name the source.
pub fn parseSizeClamped(allocator: std.mem.Allocator, diag: *Diag, value: []const u8) !f64 {
    return parseSize(value) catch |err| {
        if (err != error.SizeOutOfRange) return err;
        const low = try parseNumber(value) < 0;
        try diag.warn(allocator, err, if (low) "using 0" else "using 100000");
        return if (low) 0 else max_size;
    };
}

test "sizes reject negative and huge values" {
    for ([_][]const u8{ "-1", "-1e300", "1e21", "100001" }) |value| {
        try std.testing.expectError(error.SizeOutOfRange, parseSize(value));
    }
    for ([_][]const u8{ "0", "14", "12.5", "100000" }) |value| _ = try parseSize(value);
    try std.testing.expectEqual(@as(f64, -5), try parseNumber("-5"));
    try std.testing.expectEqualStrings("expected a size from 0 to 100000", describe(error.SizeOutOfRange).?);
    try std.testing.expectError(error.InvalidCharacter, parseSize("nan"));
}

test "a mode conflict stops startup only when both sides are flags" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const cases = [_]struct { flags: ModeFlags, terminal_wins: bool }{
        .{ .flags = .{ .terminal = true, .streaming = false }, .terminal_wins = true },
        .{ .flags = .{ .terminal = false, .streaming = false }, .terminal_wins = true },
        .{ .flags = .{ .terminal = false, .streaming = true }, .terminal_wins = false },
    };
    for (cases) |case| {
        var config = appconfig.defaults();
        config.terminal_mode = true;
        config.ipc_only = true;
        config.follow_stdin = true;
        var diag: Diag = .{};
        try resolveModes(arena.allocator(), &config, &diag, case.flags);
        try std.testing.expectEqual(case.terminal_wins, config.terminal_mode);
        try std.testing.expectEqual(!case.terminal_wins, config.ipc_only);
        try std.testing.expectEqual(!case.terminal_wins, config.follow_stdin);
        try std.testing.expectEqual(@as(usize, 1), diag.warnings.items.len);
    }
    var config = appconfig.defaults();
    config.terminal_mode = true;
    config.ipc_only = true;
    var diag: Diag = .{};
    try std.testing.expectError(error.IncompatibleModes, resolveModes(arena.allocator(), &config, &diag, .{ .terminal = true, .streaming = true }));
}

test "terminal mode rejects the streaming modes, other combos pass" {
    var config = appconfig.defaults();
    try validateModes(&config);
    config.terminal_mode = true;
    try validateModes(&config);
    config.follow_stdin = true;
    try std.testing.expectError(error.IncompatibleModes, validateModes(&config));
    config.follow_stdin = false;
    config.ipc_only = true;
    try std.testing.expectError(error.IncompatibleModes, validateModes(&config));
    // the GUI streaming combo stays allowed
    config.terminal_mode = false;
    config.follow_stdin = true;
    try validateModes(&config);
    try std.testing.expectEqualStrings("--terminal cannot be combined with --follow-stdin or --ipc-only (terminal mode reads a piped item list once)", describe(error.IncompatibleModes).?);
}

test "search method names match case-insensitively" {
    var config = appconfig.defaults();
    for ([_][]const u8{ "direct", "FUZZY", "fuzzy1", "Fuzzy3", "default" }, [_]@TypeOf(config.search.method){ .direct, .fuzzy, .fuzzy1, .fuzzy3, .default }) |name, expected| {
        try applySearchMethod(&config, name);
        try std.testing.expectEqual(expected, config.search.method);
    }
    try std.testing.expectError(error.InvalidSearchMethod, applySearchMethod(&config, "regex"));
}

test "bool and numeric selection words" {
    for ([_][]const u8{ "true", "1", "YES", "on" }) |word| {
        try std.testing.expect(try parseBool(word));
        try std.testing.expectEqual(appconfig.NumericSelectionMode.on, try parseNumericSelectionMode(word));
    }
    for ([_][]const u8{ "false", "0", "No", "OFF" }) |word| {
        try std.testing.expect(!try parseBool(word));
        try std.testing.expectEqual(appconfig.NumericSelectionMode.off, try parseNumericSelectionMode(word));
    }
    try std.testing.expectEqual(appconfig.NumericSelectionMode.auto, try parseNumericSelectionMode("Auto"));
    try std.testing.expectError(error.InvalidBool, parseBool("auto"));
    try std.testing.expectError(error.InvalidBool, parseBool("maybe"));
    try std.testing.expectError(error.InvalidNumericSelectionMode, parseNumericSelectionMode("maybe"));
}

test "colors parse hex with optional alpha and none" {
    const c = (try parseColorOptional(" #ff000080 ")).?;
    try std.testing.expectEqual(@as(f64, 1.0), c.r);
    try std.testing.expectEqual(@as(f64, 0.0), c.g);
    try std.testing.expectEqual(@as(f64, 128.0 / 255.0), c.a);
    try std.testing.expectEqual(@as(f64, 1.0), (try parseColorOptional("00ff00")).?.a);
    try std.testing.expect(try parseColorOptional("none") == null);
    try std.testing.expect(try parseColorOptional("") == null);
    try std.testing.expectError(error.InvalidColor, parseColorOptional("#abc"));
    // parseInt would take a sign; a color is hex digits only
    try std.testing.expectError(error.InvalidColor, parseColorOptional("#+f+f+f"));
    try std.testing.expectError(error.InvalidColor, parseColorOptional("-0-0-0"));
    try std.testing.expectError(error.InvalidColor, parseColorOptional("#zz0000"));
}

test "numbers must be finite" {
    try std.testing.expectEqual(@as(f64, 12.5), try parseNumber("12.5"));
    for ([_][]const u8{ "nan", "inf", "-inf", "NaN", "infinity", "wide" }) |value| {
        try std.testing.expectError(error.InvalidCharacter, parseNumber(value));
    }
}

test "errors name their source and value" {
    const a = std.testing.allocator;
    var diag: Diag = .{};
    diag.set("--padding", null);
    var msg = try formatError(a, &diag, error.MissingValue);
    try std.testing.expectEqualStrings("--padding: needs a value; see zmenu --help", msg);
    a.free(msg);

    diag.set("GMENU_ALTERNATE_ROWS", "maybe");
    msg = try formatError(a, &diag, error.InvalidBool);
    try std.testing.expectEqualStrings("GMENU_ALTERNATE_ROWS: expected true or false (also yes/no, on/off, 1/0), got \"maybe\"; see zmenu --help", msg);
    a.free(msg);

    diag.file = "/cfg/config.yaml";
    diag.line = 3;
    diag.set("text_color", "#abc");
    msg = try formatError(a, &diag, error.InvalidColor);
    try std.testing.expectEqualStrings("/cfg/config.yaml line 3: text_color: expected a hex color like #RRGGBB or #RRGGBBAA, or none, got \"#abc\"; see zmenu --help", msg);
    a.free(msg);

    diag.set("rowheight", "1");
    msg = try formatError(a, &diag, error.InvalidConfigKey);
    try std.testing.expectEqualStrings("/cfg/config.yaml line 3: rowheight: unknown config key; see zmenu --help", msg);
    a.free(msg);

    msg = try formatError(a, &.{}, error.AccessDenied);
    try std.testing.expectEqualStrings("AccessDenied", msg);
    a.free(msg);
}

test "unknown flag warnings suggest the separate-value form" {
    const a = std.testing.allocator;
    var msg = try formatUnknownFlag(a, "--folow-stdin");
    try std.testing.expectEqualStrings("ignoring unknown flag --folow-stdin; see zmenu --help", msg);
    a.free(msg);
    msg = try formatUnknownFlag(a, "--padding=5");
    try std.testing.expectEqualStrings("ignoring unknown flag --padding=5 (most flags take no '=': pass a value as a separate argument); see zmenu --help", msg);
    a.free(msg);
}
