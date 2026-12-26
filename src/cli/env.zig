const std = @import("std");
const appconfig = @import("../config.zig");
const io_compat = @import("../io_compat.zig");
const menu_id = @import("../menu_id.zig");
const parse = @import("parse.zig");

pub fn applyEnv(allocator: std.mem.Allocator, config: *appconfig.Config, diag: *parse.Diag) !void {
    if (try envValue(allocator, diag, "GMENU_TITLE")) |value| {
        config.title = value;
    }
    if (try envValue(allocator, diag, "GMENU_PROMPT")) |value| {
        config.placeholder = value;
    }
    if (try envValue(allocator, diag, "GMENU_MENU_ID")) |value| {
        try menu_id.validate(value);
        config.menu_id = value;
    }
    if (try envValue(allocator, diag, "GMENU_INITIAL_QUERY")) |value| {
        config.initial_query = value;
    }
    if (try envValue(allocator, diag, "GMENU_RESTORE_QUERY")) |value| {
        config.restore_query = try parse.parseBool(value);
    }

    if (try envValue(allocator, diag, "GMENU_TERMINAL_MODE")) |value| {
        config.terminal_mode = try parse.parseBool(value);
    }
    if (try envValue(allocator, diag, "GMENU_FOLLOW_STDIN")) |value| {
        config.follow_stdin = try parse.parseBool(value);
    }
    if (try envValue(allocator, diag, "GMENU_IPC_ONLY")) |value| {
        config.ipc_only = try parse.parseBool(value);
    }
    if (try envValue(allocator, diag, "GMENU_UNIQUE")) |value| {
        config.unique = try parse.parseBool(value);
    }

    if (try envValue(allocator, diag, "GMENU_MIN_WIDTH")) |value| {
        config.window_width = try parse.parseSizeClamped(allocator, diag, value);
    }
    if (try envValue(allocator, diag, "GMENU_MIN_HEIGHT")) |value| {
        config.window_height = try parse.parseSizeClamped(allocator, diag, value);
    }
    if (try envValue(allocator, diag, "GMENU_MAX_WIDTH")) |value| {
        config.max_width = try parse.parseSizeClamped(allocator, diag, value);
    }
    if (try envValue(allocator, diag, "GMENU_MAX_HEIGHT")) |value| {
        config.max_height = try parse.parseSizeClamped(allocator, diag, value);
    }
    if (try envValue(allocator, diag, "GMENU_ROW_HEIGHT")) |value| {
        config.row_height = try parse.parseSizeClamped(allocator, diag, value);
    }
    if (try envValue(allocator, diag, "GMENU_FIELD_HEIGHT")) |value| {
        config.field_height = try parse.parseSizeClamped(allocator, diag, value);
    }
    if (try envValue(allocator, diag, "GMENU_PADDING")) |value| {
        config.padding = try parse.parseSizeClamped(allocator, diag, value);
    }
    if (try envValue(allocator, diag, "GMENU_NUMERIC_COLUMN_WIDTH")) |value| {
        config.numeric_column_width = try parse.parseSizeClamped(allocator, diag, value);
    }
    if (try envValue(allocator, diag, "GMENU_ICON_COLUMN_WIDTH")) |value| {
        config.icon_column_width = try parse.parseSizeClamped(allocator, diag, value);
    }
    if (try envValue(allocator, diag, "GMENU_ALTERNATE_ROWS")) |value| {
        config.alternate_rows = try parse.parseBool(value);
    }
    if (try envValue(allocator, diag, "GMENU_CORNER_RADIUS")) |value| {
        config.corner_radius = try parse.parseSizeClamped(allocator, diag, value);
    }
    if (try envValue(allocator, diag, "GMENU_VIBRANCY")) |value| {
        config.vibrancy = try parse.parseBool(value);
    }
    if (try envValue(allocator, diag, "GMENU_BACKGROUND_COLOR")) |value| {
        config.background_color = try parse.parseColorOptional(value);
    }
    if (try envValue(allocator, diag, "GMENU_LIST_BACKGROUND_COLOR")) |value| {
        config.list_background_color = try parse.parseColorOptional(value);
    }
    if (try envValue(allocator, diag, "GMENU_FIELD_BACKGROUND_COLOR")) |value| {
        config.field_background_color = try parse.parseColorOptional(value);
    }
    if (try envValue(allocator, diag, "GMENU_TEXT_COLOR")) |value| {
        config.text_color = try parse.parseColorOptional(value);
    }
    if (try envValue(allocator, diag, "GMENU_SECONDARY_TEXT_COLOR")) |value| {
        config.secondary_text_color = try parse.parseColorOptional(value);
    }
    if (try envValue(allocator, diag, "GMENU_SELECTION_COLOR")) |value| {
        config.selection_color = try parse.parseColorOptional(value);
    }

    if (try envValue(allocator, diag, "GMENU_SEARCH_METHOD")) |value| {
        try parse.applySearchMethod(config, value);
    }
    if (try envValue(allocator, diag, "GMENU_PRESERVE_ORDER")) |value| {
        config.search.preserve_order = try parse.parseBool(value);
    }
    if (try envValue(allocator, diag, "GMENU_LEVENSHTEIN_FALLBACK")) |value| {
        config.search.levenshtein_fallback = try parse.parseBool(value);
    }
    if (try envValue(allocator, diag, "GMENU_AUTO_ACCEPT")) |value| {
        config.auto_accept = try parse.parseBool(value);
    }
    if (try envValue(allocator, diag, "GMENU_ACCEPT_CUSTOM_SELECTION")) |value| {
        config.accept_custom_selection = try parse.parseBool(value);
    }
    if (try envValue(allocator, diag, "GMENU_NO_NUMERIC_SELECTION")) |value| {
        const disabled = try parse.parseBool(value);
        config.numeric_selection_mode = if (disabled) .off else .on;
    }
    if (try envValue(allocator, diag, "GMENU_NUMERIC_SELECTION_MODE")) |value| {
        config.numeric_selection_mode = try parse.parseNumericSelectionMode(value);
    }
    if (try envValue(allocator, diag, "GMENU_SHOW_ICONS")) |value| {
        config.show_icons = try parse.parseBool(value);
    }
    if (try envValue(allocator, diag, "GMENU_SHARE_USAGE")) |value| {
        // new since 0.1.1 like GMENU_LIMIT below; an unreadable value keeps the counts off
        if (parse.parseBool(value)) |share| {
            config.share_usage = share;
        } else |err| {
            config.share_usage = false;
            try diag.warn(allocator, err, "usage counts off");
        }
    }
    if (try envValue(allocator, diag, "GMENU_LIMIT")) |value| {
        // releases up to 0.1.1 did not read this one, so a bad value must not stop the menu
        if (std.fmt.parseInt(usize, value, 10)) |limit| {
            config.search.limit = limit;
        } else |err| try diag.warn(allocator, err, "ignored");
    }
}

/// null when the variable is unset; a set variable becomes diag's source so a
/// parse error right after names it
fn envValue(allocator: std.mem.Allocator, diag: *parse.Diag, name: []const u8) !?[:0]const u8 {
    const value = try io_compat.getEnvVarOwnedOptional(allocator, name) orelse return null;
    defer allocator.free(value);
    const owned = try allocator.dupeSentinel(u8, value, 0);
    diag.set(name, owned);
    return owned;
}

const test_env = @import("../test_env.zig");

test "a bad env value names the variable and value" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    // GMENU_TERMINAL_MODE is the first parsed var after GMENU_MENU_ID, so
    // other ambient GMENU_* values cannot fail first
    const guard = try test_env.Guard.init(allocator, &.{ "GMENU_TITLE", "GMENU_MENU_ID", "GMENU_TERMINAL_MODE" });
    defer guard.restore();
    test_env.set("GMENU_TITLE", "Menu");
    test_env.unset("GMENU_MENU_ID");
    test_env.set("GMENU_TERMINAL_MODE", "maybe");

    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    try std.testing.expectError(error.InvalidBool, applyEnv(allocator, &config, &diag));
    try std.testing.expectEqualStrings("GMENU_TERMINAL_MODE", diag.source);
    try std.testing.expectEqualStrings("maybe", diag.value.?);
}

test "GMENU_LIMIT sets the search limit and bad values are ignored with a warning" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const guard = try test_env.Guard.init(allocator, &.{ "GMENU_TITLE", "GMENU_MENU_ID", "GMENU_LIMIT" });
    defer guard.restore();
    test_env.unset("GMENU_TITLE");
    test_env.unset("GMENU_MENU_ID");

    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    test_env.set("GMENU_LIMIT", "7");
    try applyEnv(allocator, &config, &diag);
    try std.testing.expectEqual(@as(usize, 7), config.search.limit);

    test_env.set("GMENU_LIMIT", "wide");
    try applyEnv(allocator, &config, &diag);
    try std.testing.expectEqual(@as(usize, 7), config.search.limit);
    try std.testing.expectEqualStrings("GMENU_LIMIT: expected a number, got \"wide\"; see zmenu --help (ignored)", diag.warnings.items[0]);
}

test "a bad GMENU_SHARE_USAGE keeps usage counts off with a warning" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const guard = try test_env.Guard.init(allocator, &.{ "GMENU_MENU_ID", "GMENU_SHARE_USAGE" });
    defer guard.restore();
    test_env.unset("GMENU_MENU_ID");
    test_env.set("GMENU_SHARE_USAGE", "maybe");

    var config = appconfig.defaults();
    config.share_usage = true;
    var diag: parse.Diag = .{};
    try applyEnv(allocator, &config, &diag);
    try std.testing.expect(!config.share_usage);
    try std.testing.expectEqual(@as(usize, 1), diag.warnings.items.len);
}

test "negative and huge env sizes are clamped with a warning" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const sizes = [_]struct { [:0]const u8, []const u8 }{
        .{ "GMENU_MIN_WIDTH", "window_width" },
        .{ "GMENU_MIN_HEIGHT", "window_height" },
        .{ "GMENU_MAX_WIDTH", "max_width" },
        .{ "GMENU_MAX_HEIGHT", "max_height" },
        .{ "GMENU_ROW_HEIGHT", "row_height" },
        .{ "GMENU_FIELD_HEIGHT", "field_height" },
        .{ "GMENU_PADDING", "padding" },
        .{ "GMENU_NUMERIC_COLUMN_WIDTH", "numeric_column_width" },
        .{ "GMENU_ICON_COLUMN_WIDTH", "icon_column_width" },
        .{ "GMENU_CORNER_RADIUS", "corner_radius" },
    };
    inline for (sizes) |pair| {
        const guard = try test_env.Guard.init(allocator, &.{ "GMENU_MENU_ID", pair[0] });
        defer guard.restore();
        test_env.unset("GMENU_MENU_ID");
        var config = appconfig.defaults();
        var diag: parse.Diag = .{};
        test_env.set(pair[0], "-1e300");
        try applyEnv(allocator, &config, &diag);
        try std.testing.expectEqual(@as(f64, 0), @field(config, pair[1]));
        try std.testing.expectEqualStrings(pair[0] ++ ": expected a size from 0 to 100000, got \"-1e300\"; see zmenu --help (using 0)", diag.warnings.items[0]);
        test_env.set(pair[0], "1e21");
        try applyEnv(allocator, &config, &diag);
        try std.testing.expectEqual(parse.max_size, @field(config, pair[1]));
        try std.testing.expectEqual(@as(usize, 2), diag.warnings.items.len);
    }
}
