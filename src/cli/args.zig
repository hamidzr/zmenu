const std = @import("std");
const appconfig = @import("../config.zig");
const menu_id = @import("../menu_id.zig");
const parse = @import("parse.zig");

pub fn resolveMenuIDFromArgs(allocator: std.mem.Allocator, args: []const [:0]const u8, diag: *parse.Diag) !?[:0]const u8 {
    if (findArgValue(args, "--menu-id", "-m")) |value| {
        diag.set("--menu-id", value);
        try menu_id.validate(value);
        return try allocator.dupeSentinel(u8, value, 0);
    }
    return null;
}

/// unknown flags are collected in diag.unknown_flags rather than failing, since
/// consumers such as combo-switcher may pass flags a given build does not know
pub fn applyArgs(allocator: std.mem.Allocator, args: []const [:0]const u8, config: *appconfig.Config, diag: *parse.Diag) !void {
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        diag.set(arg, null);

        if (std.mem.eql(u8, arg, "--menu-id") or std.mem.eql(u8, arg, "-m")) {
            const value = try nextValue(args, &i, diag);
            try menu_id.validate(value);
            config.menu_id = try allocator.dupeSentinel(u8, value, 0);
            continue;
        }
        if (std.mem.startsWith(u8, arg, "--menu-id=")) {
            const value = arg["--menu-id=".len..];
            try menu_id.validate(value);
            config.menu_id = try allocator.dupeSentinel(u8, value, 0);
            continue;
        }
        if (std.mem.eql(u8, arg, "--initial-query") or std.mem.eql(u8, arg, "-q")) {
            config.initial_query = try allocator.dupeSentinel(u8, try nextValue(args, &i, diag), 0);
            continue;
        }
        if (std.mem.eql(u8, arg, "--title") or std.mem.eql(u8, arg, "-t")) {
            config.title = try allocator.dupeSentinel(u8, try nextValue(args, &i, diag), 0);
            continue;
        }
        if (std.mem.eql(u8, arg, "--prompt") or std.mem.eql(u8, arg, "-p")) {
            config.placeholder = try allocator.dupeSentinel(u8, try nextValue(args, &i, diag), 0);
            continue;
        }
        if (std.mem.eql(u8, arg, "--search-method") or std.mem.eql(u8, arg, "-s")) {
            try parse.applySearchMethod(config, try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--terminal")) {
            config.terminal_mode = true;
            continue;
        }
        if (std.mem.eql(u8, arg, "--follow-stdin")) {
            config.follow_stdin = true;
            continue;
        }
        if (std.mem.eql(u8, arg, "--ipc-only")) {
            config.ipc_only = true;
            continue;
        }
        if (std.mem.eql(u8, arg, "--unique") or std.mem.eql(u8, arg, "-u")) {
            config.unique = true;
            continue;
        }
        if (std.mem.eql(u8, arg, "--no-unique")) {
            config.unique = false;
            continue;
        }
        if (std.mem.startsWith(u8, arg, "--unique=")) {
            const value = arg["--unique=".len..];
            config.unique = try parse.parseBool(value);
            continue;
        }
        if (std.mem.eql(u8, arg, "--preserve-order") or std.mem.eql(u8, arg, "-o")) {
            config.search.preserve_order = true;
            continue;
        }
        if (std.mem.startsWith(u8, arg, "--levenshtein-fallback=")) {
            const value = arg["--levenshtein-fallback=".len..];
            config.search.levenshtein_fallback = try parse.parseBool(value);
            continue;
        }
        if (std.mem.eql(u8, arg, "--levenshtein-fallback")) {
            config.search.levenshtein_fallback = true;
            continue;
        }
        if (std.mem.startsWith(u8, arg, "--no-levenshtein-fallback=")) {
            const value = arg["--no-levenshtein-fallback=".len..];
            config.search.levenshtein_fallback = !try parse.parseBool(value);
            continue;
        }
        if (std.mem.eql(u8, arg, "--no-levenshtein-fallback")) {
            config.search.levenshtein_fallback = false;
            continue;
        }
        if (std.mem.eql(u8, arg, "--restore-query")) {
            config.restore_query = true;
            continue;
        }
        if (std.mem.eql(u8, arg, "--no-restore-query")) {
            config.restore_query = false;
            continue;
        }
        if (std.mem.startsWith(u8, arg, "--restore-query=")) {
            config.restore_query = try parse.parseBool(arg["--restore-query=".len..]);
            continue;
        }
        if (std.mem.eql(u8, arg, "--auto-accept")) {
            config.auto_accept = true;
            continue;
        }
        if (std.mem.eql(u8, arg, "--accept-custom-selection")) {
            config.accept_custom_selection = true;
            continue;
        }
        if (std.mem.eql(u8, arg, "--no-custom-selection")) {
            config.accept_custom_selection = false;
            continue;
        }
        if (std.mem.eql(u8, arg, "--no-numeric-selection")) {
            config.numeric_selection_mode = .off;
            continue;
        }
        if (std.mem.startsWith(u8, arg, "--no-numeric-selection=")) {
            const value = arg["--no-numeric-selection=".len..];
            const disabled = try parse.parseBool(value);
            config.numeric_selection_mode = if (disabled) .off else .on;
            continue;
        }
        if (std.mem.eql(u8, arg, "--numeric-selection-mode")) {
            config.numeric_selection_mode = try parse.parseNumericSelectionMode(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.startsWith(u8, arg, "--numeric-selection-mode=")) {
            const value = arg["--numeric-selection-mode=".len..];
            config.numeric_selection_mode = try parse.parseNumericSelectionMode(value);
            continue;
        }
        if (std.mem.eql(u8, arg, "--show-icons")) {
            config.show_icons = true;
            continue;
        }
        if (std.mem.eql(u8, arg, "--limit")) {
            config.search.limit = try std.fmt.parseInt(usize, try nextValue(args, &i, diag), 10);
            continue;
        }
        if (std.mem.eql(u8, arg, "--min-width")) {
            config.window_width = try parse.parseSize(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--min-height")) {
            config.window_height = try parse.parseSize(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--max-width")) {
            config.max_width = try parse.parseSize(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--max-height")) {
            config.max_height = try parse.parseSize(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--row-height")) {
            config.row_height = try parse.parseSize(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--field-height")) {
            config.field_height = try parse.parseSize(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--padding")) {
            config.padding = try parse.parseSize(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--numeric-column-width")) {
            config.numeric_column_width = try parse.parseSize(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--icon-column-width")) {
            config.icon_column_width = try parse.parseSize(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--alternate-rows")) {
            config.alternate_rows = true;
            continue;
        }
        if (std.mem.eql(u8, arg, "--corner-radius")) {
            config.corner_radius = try parse.parseSize(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--share-usage")) {
            config.share_usage = true;
            continue;
        }
        if (std.mem.eql(u8, arg, "--no-share-usage")) {
            config.share_usage = false;
            continue;
        }
        if (std.mem.eql(u8, arg, "--no-vibrancy")) {
            config.vibrancy = false;
            continue;
        }
        if (std.mem.startsWith(u8, arg, "--vibrancy=")) {
            const value = arg["--vibrancy=".len..];
            config.vibrancy = try parse.parseBool(value);
            continue;
        }
        if (std.mem.eql(u8, arg, "--background-color")) {
            config.background_color = try parse.parseColorOptional(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--list-background-color")) {
            config.list_background_color = try parse.parseColorOptional(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--field-background-color")) {
            config.field_background_color = try parse.parseColorOptional(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--text-color")) {
            config.text_color = try parse.parseColorOptional(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--secondary-text-color")) {
            config.secondary_text_color = try parse.parseColorOptional(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--selection-color")) {
            config.selection_color = try parse.parseColorOptional(try nextValue(args, &i, diag));
            continue;
        }
        if (std.mem.eql(u8, arg, "--render-bench")) {
            config.render_bench = true;
            continue;
        }
        if (std.mem.eql(u8, arg, "--startup-profile")) {
            config.startup_profile = true;
            continue;
        }
        if (isUnknownFlag(arg)) {
            try diag.unknown_flags.append(allocator, arg);
        }
    }
}

/// "-", "--" and negative numbers are not flags
fn isUnknownFlag(arg: []const u8) bool {
    if (arg.len < 2 or arg[0] != '-') return false;
    if (std.mem.eql(u8, arg, "--")) return false;
    _ = parse.parseNumber(arg) catch return true;
    return false;
}

fn nextValue(args: []const [:0]const u8, i: *usize, diag: *parse.Diag) ![:0]const u8 {
    i.* += 1;
    if (i.* >= args.len) return error.MissingValue;
    diag.value = args[i.*];
    return args[i.*];
}

/// flags that take the next argument as their value (the separate form;
/// `--flag=value` forms carry their value in the same argument)
fn takesValue(arg: []const u8) bool {
    const value_flags = [_][]const u8{
        "--menu-id",                "-m",                     "--initial-query",        "-q",                "--title",                  "-t",
        "--prompt",                 "-p",                     "--search-method",        "-s",                "--numeric-selection-mode", "--limit",
        "--min-width",              "--min-height",           "--max-width",            "--max-height",      "--row-height",             "--field-height",
        "--padding",                "--numeric-column-width", "--icon-column-width",    "--corner-radius",   "--background-color",       "--list-background-color",
        "--field-background-color", "--text-color",           "--secondary-text-color", "--selection-color",
    };
    for (value_flags) |candidate| {
        if (std.mem.eql(u8, arg, candidate)) return true;
    }
    return false;
}

pub fn hasFlag(args: []const [:0]const u8, flag: []const u8) bool {
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, flag)) return true;
        // a value that looks like a flag belongs to the flag before it
        if (takesValue(arg)) i += 1;
    }
    return false;
}

fn findArgValue(args: []const [:0]const u8, long_flag: []const u8, short_flag: []const u8) ?[]const u8 {
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, long_flag) or std.mem.eql(u8, arg, short_flag)) {
            if (i + 1 < args.len) return args[i + 1];
            return null;
        }
        if (std.mem.startsWith(u8, arg, long_flag)) {
            if (arg.len > long_flag.len and arg[long_flag.len] == '=') {
                return arg[long_flag.len + 1 ..];
            }
        }
        // skip values consumed by earlier flags, matching applyArgs
        if (takesValue(arg)) i += 1;
    }
    return null;
}

test "value flags parse and report missing values" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    try applyArgs(arena.allocator(), &.{ "zmenu", "-m", "work", "--row-height", "40", "--limit", "7", "-t", "Title", "--no-vibrancy" }, &config, &diag);
    try std.testing.expectEqualStrings("work", config.menu_id);
    try std.testing.expectEqual(@as(f64, 40), config.row_height);
    try std.testing.expectEqual(@as(usize, 7), config.search.limit);
    try std.testing.expectEqualStrings("Title", config.title);
    try std.testing.expect(!config.vibrancy);

    try std.testing.expectError(error.MissingValue, applyArgs(arena.allocator(), &.{ "zmenu", "--padding" }, &config, &diag));
    try std.testing.expectEqualStrings("--padding", diag.source);
    try std.testing.expectEqual(null, diag.value);
    try std.testing.expectError(error.MissingValue, applyArgs(arena.allocator(), &.{ "zmenu", "-q" }, &config, &diag));
    try std.testing.expectEqualStrings("-q", diag.source);
}

test "bad flag values name the flag and the value" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    try std.testing.expectError(error.InvalidCharacter, applyArgs(arena.allocator(), &.{ "zmenu", "-t", "x", "--padding", "wide" }, &config, &diag));
    try std.testing.expectEqualStrings("--padding", diag.source);
    try std.testing.expectEqualStrings("wide", diag.value.?);
    try std.testing.expectError(error.InvalidBool, applyArgs(arena.allocator(), &.{ "zmenu", "--unique=maybe" }, &config, &diag));
    try std.testing.expectEqualStrings("--unique=maybe", diag.source);
    try std.testing.expectError(error.InvalidColor, applyArgs(arena.allocator(), &.{ "zmenu", "--text-color", "#abc" }, &config, &diag));
    try std.testing.expectEqualStrings("--text-color", diag.source);
    try std.testing.expectEqualStrings("#abc", diag.value.?);
}

test "negative and huge sizes are rejected with the flag named" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    try std.testing.expectError(error.SizeOutOfRange, applyArgs(arena.allocator(), &.{ "zmenu", "--padding", "-1e300" }, &config, &diag));
    try std.testing.expectEqualStrings("--padding", diag.source);
    try std.testing.expectEqualStrings("-1e300", diag.value.?);
    try std.testing.expectError(error.SizeOutOfRange, applyArgs(arena.allocator(), &.{ "zmenu", "--min-height", "1e21" }, &config, &diag));
    try std.testing.expectError(error.SizeOutOfRange, applyArgs(arena.allocator(), &.{ "zmenu", "--field-height", "-1e300" }, &config, &diag));
}

test "unknown flags are collected, not fatal, and do not eat values" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    try applyArgs(arena.allocator(), &.{ "zmenu", "--folow-stdin", "-x", "-q", "-not-a-flag", "-", "--", "-5", "plain", "--menu-id=work" }, &config, &diag);
    try std.testing.expectEqual(@as(usize, 2), diag.unknown_flags.items.len);
    try std.testing.expectEqualStrings("--folow-stdin", diag.unknown_flags.items[0]);
    try std.testing.expectEqualStrings("-x", diag.unknown_flags.items[1]);
    try std.testing.expectEqualStrings("-not-a-flag", config.initial_query);
    try std.testing.expect(!config.follow_stdin);
    try std.testing.expectEqualStrings("work", config.menu_id);
}

test "flag values that look like flags are not flags" {
    try std.testing.expect(!hasFlag(&.{ "zmenu", "--title", "--help" }, "--help"));
    try std.testing.expect(!hasFlag(&.{ "zmenu", "--title", "--init-config" }, "--init-config"));
    try std.testing.expect(!hasFlag(&.{ "zmenu", "-q", "--version" }, "--version"));
    try std.testing.expect(hasFlag(&.{ "zmenu", "--title", "x", "--help" }, "--help"));
    try std.testing.expect(hasFlag(&.{ "zmenu", "--help" }, "--help"));
    try std.testing.expect(!hasFlag(&.{ "zmenu", "--title=--help" }, "--help"));
    // a trailing value flag with nothing after it does not run past the end
    try std.testing.expect(!hasFlag(&.{ "zmenu", "--title" }, "--help"));
}

test "menu id resolution skips values consumed by earlier flags" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var diag: parse.Diag = .{};
    // --menu-id is the title here, so there is no menu id to resolve
    try std.testing.expect(try resolveMenuIDFromArgs(arena.allocator(), &.{ "zmenu", "--title", "--menu-id", "work" }, &diag) == null);
    try std.testing.expectEqualStrings("work", (try resolveMenuIDFromArgs(arena.allocator(), &.{ "zmenu", "--title", "x", "--menu-id", "work" }, &diag)).?);
    try std.testing.expectEqualStrings("eq", (try resolveMenuIDFromArgs(arena.allocator(), &.{ "zmenu", "--menu-id=eq" }, &diag)).?);
    // short value flags and `--flag=value` forms are consumed the same way
    try std.testing.expect(try resolveMenuIDFromArgs(arena.allocator(), &.{ "zmenu", "-t", "--menu-id", "work" }, &diag) == null);
    try std.testing.expect(try resolveMenuIDFromArgs(arena.allocator(), &.{ "zmenu", "--title", "--menu-id=eq" }, &diag) == null);
    try std.testing.expect(!hasFlag(&.{ "zmenu", "-q", "-h" }, "-h"));
    try std.testing.expect(!hasFlag(&.{ "zmenu", "-t", "-V" }, "-V"));
}

test "restore-query flags" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    try std.testing.expect(config.restore_query);
    try applyArgs(arena.allocator(), &.{ "zmenu", "--no-restore-query" }, &config, &diag);
    try std.testing.expect(!config.restore_query);
    try applyArgs(arena.allocator(), &.{ "zmenu", "--restore-query" }, &config, &diag);
    try std.testing.expect(config.restore_query);
    try applyArgs(arena.allocator(), &.{ "zmenu", "--restore-query=off" }, &config, &diag);
    try std.testing.expect(!config.restore_query);
    try std.testing.expectError(error.InvalidBool, applyArgs(arena.allocator(), &.{ "zmenu", "--restore-query=maybe" }, &config, &diag));
    try std.testing.expectEqual(@as(usize, 0), diag.unknown_flags.items.len);
}
