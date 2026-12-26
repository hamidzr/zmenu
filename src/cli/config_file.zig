const std = @import("std");
const appconfig = @import("../config.zig");
const io_compat = @import("../io_compat.zig");
const menu_id_check = @import("../menu_id.zig");
const parse = @import("parse.zig");
const paths = @import("paths.zig");

const ConfigKeyVariant = struct {
    canonical: []const u8,
    camel: []const u8,
};

const config_key_variants = [_]ConfigKeyVariant{
    .{ .canonical = "title", .camel = "" },
    .{ .canonical = "prompt", .camel = "" },
    .{ .canonical = "menu_id", .camel = "menuId" },
    .{ .canonical = "search_method", .camel = "searchMethod" },
    .{ .canonical = "preserve_order", .camel = "preserveOrder" },
    .{ .canonical = "levenshtein_fallback", .camel = "levenshteinFallback" },
    .{ .canonical = "initial_query", .camel = "initialQuery" },
    .{ .canonical = "restore_query", .camel = "restoreQuery" },
    .{ .canonical = "auto_accept", .camel = "autoAccept" },
    .{ .canonical = "terminal_mode", .camel = "terminalMode" },
    .{ .canonical = "follow_stdin", .camel = "followStdin" },
    .{ .canonical = "ipc_only", .camel = "ipcOnly" },
    .{ .canonical = "unique", .camel = "" },
    .{ .canonical = "numeric_selection_mode", .camel = "numericSelectionMode" },
    .{ .canonical = "no_numeric_selection", .camel = "noNumericSelection" },
    .{ .canonical = "show_icons", .camel = "showIcons" },
    .{ .canonical = "limit", .camel = "" },
    .{ .canonical = "min_width", .camel = "minWidth" },
    .{ .canonical = "min_height", .camel = "minHeight" },
    .{ .canonical = "max_width", .camel = "maxWidth" },
    .{ .canonical = "max_height", .camel = "maxHeight" },
    .{ .canonical = "row_height", .camel = "rowHeight" },
    .{ .canonical = "field_height", .camel = "fieldHeight" },
    .{ .canonical = "padding", .camel = "" },
    .{ .canonical = "numeric_column_width", .camel = "numericColumnWidth" },
    .{ .canonical = "icon_column_width", .camel = "iconColumnWidth" },
    .{ .canonical = "alternate_rows", .camel = "alternateRows" },
    .{ .canonical = "accept_custom_selection", .camel = "acceptCustomSelection" },
    .{ .canonical = "background_color", .camel = "backgroundColor" },
    .{ .canonical = "list_background_color", .camel = "listBackgroundColor" },
    .{ .canonical = "field_background_color", .camel = "fieldBackgroundColor" },
    .{ .canonical = "text_color", .camel = "textColor" },
    .{ .canonical = "secondary_text_color", .camel = "secondaryTextColor" },
    .{ .canonical = "selection_color", .camel = "selectionColor" },
    .{ .canonical = "corner_radius", .camel = "cornerRadius" },
    .{ .canonical = "vibrancy", .camel = "" },
    .{ .canonical = "share_usage", .camel = "shareUsage" },
};

pub fn loadConfigFile(allocator: std.mem.Allocator, menu_id: [:0]const u8, config: *appconfig.Config, diag: *parse.Diag) !void {
    const path = try paths.findConfigPath(allocator, menu_id);
    if (path == null) return;
    diag.set("", null);
    diag.file = path.?;
    diag.line = 0;

    const file = io_compat.openFileAbsolute(path.?, .{}) catch |err| switch (err) {
        error.FileNotFound => return,
        else => return err,
    };
    defer io_compat.closeFile(file);

    const contents = try io_compat.readAllFile(allocator, file, 64 * 1024);
    // on error diag points into contents, so it must outlive the message
    try applyConfigContents(allocator, config, diag, contents);
    allocator.free(contents);
    diag.set("", null);
    diag.file = null;
    diag.line = 0;
}

/// on error diag names the key, value and line; the caller sets diag.file
fn applyConfigContents(allocator: std.mem.Allocator, config: *appconfig.Config, diag: *parse.Diag, contents: []const u8) !void {
    var seen_keys: [config_key_variants.len]?[]const u8 = @splat(null);
    var iter = std.mem.splitScalar(u8, contents, '\n');
    var line_no: usize = 0;
    while (iter.next()) |line| {
        line_no += 1;
        var trimmed = std.mem.trim(u8, line, " \t\r");
        if (trimmed.len == 0 or trimmed[0] == '#') continue;
        trimmed = std.mem.trim(u8, stripComment(trimmed), " \t");
        if (trimmed.len == 0) continue;

        const colon = std.mem.indexOfScalar(u8, trimmed, ':') orelse {
            // a known key with no colon is a typo (`title Menu`), not stray
            // text: skip it with a warning, since old files may hold one.
            // Lines starting with anything else are skipped silently.
            const first_word_end = std.mem.indexOfAny(u8, trimmed, " \t") orelse trimmed.len;
            const first_word = trimmed[0..first_word_end];
            if (canonicalKeyIndex(first_word) != null) {
                diag.line = line_no;
                diag.set(first_word, trimmed);
                try diag.warn(allocator, error.MissingColon, "line ignored");
            }
            continue;
        };
        const key = std.mem.trim(u8, trimmed[0..colon], " \t");
        var value = std.mem.trim(u8, trimmed[colon + 1 ..], " \t");
        value = stripQuotes(value);
        if (key.len == 0) continue;
        diag.line = line_no;
        diag.set(key, value);

        const canonical_index = canonicalKeyIndex(key) orelse return error.InvalidConfigKey;
        if (seen_keys[canonical_index]) |previous| {
            if (!std.mem.eql(u8, previous, key)) return error.ConfigKeyStyleConflict;
        } else {
            seen_keys[canonical_index] = key;
        }

        try applyConfigKV(allocator, config, diag, config_key_variants[canonical_index].canonical, value);
    }
}

pub fn writeDefaultConfig(allocator: std.mem.Allocator, menu_id: [:0]const u8, diag: *parse.Diag) ![]const u8 {
    const path = try paths.defaultConfigPath(allocator, menu_id);
    diag.file = path;
    const dir = std.fs.path.dirname(path) orelse return error.InvalidPath;
    try paths.makePathAbsolute(dir);

    const text = try defaultConfigText(allocator, menu_id);
    const file = try io_compat.createFileAbsolute(path, .{ .exclusive = true });
    defer io_compat.closeFile(file);
    try io_compat.filePrint(file, "{s}", .{text});

    return path;
}

/// what --init-config writes: every key with its default value
pub fn defaultConfigText(allocator: std.mem.Allocator, menu_id: [:0]const u8) ![]const u8 {
    const defaults = appconfig.defaults();
    return std.fmt.allocPrint(
        allocator,
        \\# gmenu config
        \\title: {s}
        \\prompt: {s}
        \\menu_id: "{s}"
        \\search_method: {s}
        \\preserve_order: {}
        \\levenshtein_fallback: {}
        \\initial_query: "{s}"
        \\restore_query: {}
        \\terminal_mode: {}
        \\follow_stdin: {}
        \\ipc_only: {}
        \\unique: {}
        \\auto_accept: {}
        \\accept_custom_selection: {}
        \\numeric_selection_mode: {s}
        \\show_icons: {}
        \\limit: {d}
        \\min_width: {d}
        \\min_height: {d}
        \\max_width: {d}
        \\max_height: {d}
        \\row_height: {d}
        \\field_height: {d}
        \\padding: {d}
        \\numeric_column_width: {d}
        \\icon_column_width: {d}
        \\alternate_rows: {}
        \\background_color: ""
        \\list_background_color: ""
        \\field_background_color: ""
        \\text_color: ""
        \\secondary_text_color: ""
        \\selection_color: ""
        \\corner_radius: {d}
        \\vibrancy: {}
        \\share_usage: {}
        \\
    ,
        .{
            defaults.title,
            defaults.placeholder,
            menu_id,
            @tagName(defaults.search.method),
            defaults.search.preserve_order,
            defaults.search.levenshtein_fallback,
            defaults.initial_query,
            defaults.restore_query,
            defaults.terminal_mode,
            defaults.follow_stdin,
            defaults.ipc_only,
            defaults.unique,
            defaults.auto_accept,
            defaults.accept_custom_selection,
            @tagName(defaults.numeric_selection_mode),
            defaults.show_icons,
            defaults.search.limit,
            @as(i64, @intFromFloat(defaults.window_width)),
            @as(i64, @intFromFloat(defaults.window_height)),
            @as(i64, @intFromFloat(defaults.max_width)),
            @as(i64, @intFromFloat(defaults.max_height)),
            @as(i64, @intFromFloat(defaults.row_height)),
            @as(i64, @intFromFloat(defaults.field_height)),
            @as(i64, @intFromFloat(defaults.padding)),
            @as(i64, @intFromFloat(defaults.numeric_column_width)),
            @as(i64, @intFromFloat(defaults.icon_column_width)),
            defaults.alternate_rows,
            @as(i64, @intFromFloat(defaults.corner_radius)),
            defaults.vibrancy,
            defaults.share_usage,
        },
    );
}

fn canonicalKeyIndex(key: []const u8) ?usize {
    for (config_key_variants, 0..) |variant, idx| {
        if (std.mem.eql(u8, key, variant.canonical)) return idx;
        if (variant.camel.len > 0 and std.mem.eql(u8, key, variant.camel)) return idx;
    }
    return null;
}

/// key is the canonical snake_case name
fn applyConfigKV(allocator: std.mem.Allocator, config: *appconfig.Config, diag: *parse.Diag, key: []const u8, value: []const u8) !void {
    if (eqKey(key, "title")) {
        config.title = try allocator.dupeSentinel(u8, value, 0);
        return;
    }
    if (eqKey(key, "prompt")) {
        config.placeholder = try allocator.dupeSentinel(u8, value, 0);
        return;
    }
    if (eqKey(key, "menu_id")) {
        try menu_id_check.validate(value);
        config.menu_id = try allocator.dupeSentinel(u8, value, 0);
        return;
    }
    if (eqKey(key, "initial_query")) {
        config.initial_query = try allocator.dupeSentinel(u8, value, 0);
        return;
    }
    if (eqKey(key, "restore_query")) {
        config.restore_query = try parse.parseBool(value);
        return;
    }
    if (eqKey(key, "search_method")) {
        try parse.applySearchMethod(config, value);
        return;
    }
    if (eqKey(key, "terminal_mode")) {
        config.terminal_mode = try parse.parseBool(value);
        return;
    }
    if (eqKey(key, "follow_stdin")) {
        config.follow_stdin = try parse.parseBool(value);
        return;
    }
    if (eqKey(key, "ipc_only")) {
        config.ipc_only = try parse.parseBool(value);
        return;
    }
    if (eqKey(key, "unique")) {
        config.unique = try parse.parseBool(value);
        return;
    }
    if (eqKey(key, "preserve_order")) {
        config.search.preserve_order = try parse.parseBool(value);
        return;
    }
    if (eqKey(key, "levenshtein_fallback")) {
        config.search.levenshtein_fallback = try parse.parseBool(value);
        return;
    }
    if (eqKey(key, "auto_accept")) {
        config.auto_accept = try parse.parseBool(value);
        return;
    }
    if (eqKey(key, "accept_custom_selection")) {
        config.accept_custom_selection = try parse.parseBool(value);
        return;
    }
    if (eqKey(key, "numeric_selection_mode")) {
        config.numeric_selection_mode = try parse.parseNumericSelectionMode(value);
        return;
    }
    if (eqKey(key, "no_numeric_selection")) {
        const disabled = try parse.parseBool(value);
        config.numeric_selection_mode = if (disabled) .off else .on;
        return;
    }
    if (eqKey(key, "show_icons")) {
        config.show_icons = try parse.parseBool(value);
        return;
    }
    if (eqKey(key, "limit")) {
        config.search.limit = try std.fmt.parseInt(usize, value, 10);
        return;
    }
    if (eqKey(key, "min_width")) {
        config.window_width = try parse.parseSizeClamped(allocator, diag, value);
        return;
    }
    if (eqKey(key, "min_height")) {
        config.window_height = try parse.parseSizeClamped(allocator, diag, value);
        return;
    }
    if (eqKey(key, "max_width")) {
        config.max_width = try parse.parseSizeClamped(allocator, diag, value);
        return;
    }
    if (eqKey(key, "max_height")) {
        config.max_height = try parse.parseSizeClamped(allocator, diag, value);
        return;
    }
    if (eqKey(key, "row_height")) {
        config.row_height = try parse.parseSizeClamped(allocator, diag, value);
        return;
    }
    if (eqKey(key, "field_height")) {
        config.field_height = try parse.parseSizeClamped(allocator, diag, value);
        return;
    }
    if (eqKey(key, "padding")) {
        config.padding = try parse.parseSizeClamped(allocator, diag, value);
        return;
    }
    if (eqKey(key, "numeric_column_width")) {
        config.numeric_column_width = try parse.parseSizeClamped(allocator, diag, value);
        return;
    }
    if (eqKey(key, "icon_column_width")) {
        config.icon_column_width = try parse.parseSizeClamped(allocator, diag, value);
        return;
    }
    if (eqKey(key, "alternate_rows")) {
        config.alternate_rows = try parse.parseBool(value);
        return;
    }
    if (eqKey(key, "corner_radius")) {
        config.corner_radius = try parse.parseSizeClamped(allocator, diag, value);
        return;
    }
    if (eqKey(key, "vibrancy")) {
        config.vibrancy = try parse.parseBool(value);
        return;
    }
    if (eqKey(key, "share_usage")) {
        config.share_usage = try parse.parseBool(value);
        return;
    }
    if (eqKey(key, "background_color")) {
        config.background_color = try parse.parseColorOptional(value);
        return;
    }
    if (eqKey(key, "list_background_color")) {
        config.list_background_color = try parse.parseColorOptional(value);
        return;
    }
    if (eqKey(key, "field_background_color")) {
        config.field_background_color = try parse.parseColorOptional(value);
        return;
    }
    if (eqKey(key, "text_color")) {
        config.text_color = try parse.parseColorOptional(value);
        return;
    }
    if (eqKey(key, "secondary_text_color")) {
        config.secondary_text_color = try parse.parseColorOptional(value);
        return;
    }
    if (eqKey(key, "selection_color")) {
        config.selection_color = try parse.parseColorOptional(value);
        return;
    }
}

/// Cuts a trailing comment. An unquoted hex color is a value, and inside
/// unquoted text a `#` starts a comment only after a space, as in YAML.
fn stripComment(line: []const u8) []const u8 {
    const colon = std.mem.indexOfScalar(u8, line, ':') orelse return line;
    if (std.mem.indexOfScalar(u8, line[0..colon], '#')) |idx| return line[0..idx];
    const value_start = line.len - std.mem.trimStart(u8, line[colon + 1 ..], " \t").len;
    const key = std.mem.trim(u8, line[0..colon], " \t");
    const text = isTextKey(key);
    const color_start: ?usize = if (isColorKey(key) and startsWithHexColor(line[value_start..])) value_start else null;
    var quote: ?u8 = null;
    var quoted = false;
    var escaped = false;
    for (line, 0..) |char, idx| {
        if (quote) |delimiter| {
            if (escaped) {
                escaped = false;
            } else if (delimiter == '"' and char == '\\') {
                escaped = true;
            } else if (char == delimiter) {
                quote = null;
            }
        } else if (char == '#' and idx != color_start and (!text or quoted or idx == value_start or std.ascii.isWhitespace(line[idx - 1]))) {
            return line[0..idx];
        } else if (idx == value_start and (char == '"' or char == '\'')) {
            quote = char;
            quoted = true;
        }
    }
    return line;
}

/// keys whose value is free text; a menu id cannot contain a `#`
fn isTextKey(key: []const u8) bool {
    const idx = canonicalKeyIndex(key) orelse return false;
    for ([_][]const u8{ "title", "prompt", "initial_query" }) |name| {
        if (std.mem.eql(u8, config_key_variants[idx].canonical, name)) return true;
    }
    return false;
}

fn isColorKey(key: []const u8) bool {
    const idx = canonicalKeyIndex(key) orelse return false;
    return std.mem.endsWith(u8, config_key_variants[idx].canonical, "_color");
}

/// `#RRGGBB` or `#RRGGBBAA`, alone or before a comment
fn startsWithHexColor(value: []const u8) bool {
    if (value.len == 0 or value[0] != '#') return false;
    const end = std.mem.indexOfAny(u8, value, " \t") orelse value.len;
    if (end != 7 and end != 9) return false;
    for (value[1..end]) |char| {
        if (!std.ascii.isHex(char)) return false;
    }
    const rest = std.mem.trimStart(u8, value[end..], " \t");
    return rest.len == 0 or rest[0] == '#';
}

fn stripQuotes(value: []const u8) []const u8 {
    if (value.len >= 2 and ((value[0] == '"' and value[value.len - 1] == '"') or (value[0] == '\'' and value[value.len - 1] == '\''))) {
        return value[1 .. value.len - 1];
    }
    return value;
}

fn eqKey(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

test "quoted color hashes survive inline comments" {
    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    try applyConfigContents(std.testing.allocator, &config, &diag,
        \\background_color: "#112233" # dark theme
        \\textColor: '#aabbccdd' # camel alias
    );
    try std.testing.expectEqual(try parse.parseColorOptional("#112233"), config.background_color);
    try std.testing.expectEqual(try parse.parseColorOptional("#aabbccdd"), config.text_color);
}

test "quoted text retains hashes and comment markers" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    try applyConfigContents(arena.allocator(), &config, &diag,
        \\title: "Review #2" # trailing comment
        \\prompt: 'Search #tag' # trailing comment
        \\initial_query: "quote \" #inside" # trailing comment
    );
    try std.testing.expectEqualStrings("Review #2", config.title);
    try std.testing.expectEqualStrings("Search #tag", config.placeholder);
    try std.testing.expectEqualStrings(
        \\quote \" #inside
    , config.initial_query);
}

test "unquoted comments and key style conflicts retain behavior" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    try applyConfigContents(arena.allocator(), &config, &diag,
        \\# full line comment
        \\ignored # comment containing a colon:
        \\title: Today's menu # trailing comment
        \\preserve_order: true # retain order
        \\background_color: none # no color
    );
    try std.testing.expectEqualStrings("Today's menu", config.title);
    try std.testing.expect(config.search.preserve_order);
    try std.testing.expectEqual(null, config.background_color);
    try std.testing.expectError(error.ConfigKeyStyleConflict, applyConfigContents(std.testing.allocator, &config, &diag,
        \\preserve_order: true
        \\preserveOrder: false
    ));
}

test "camelCase aliases set the same fields as snake_case keys" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    try applyConfigContents(arena.allocator(), &config, &diag,
        \\menuId: work
        \\rowHeight: 40
        \\noNumericSelection: true
        \\iconColumnWidth: 24
        \\selectionColor: "#010203"
    );
    try std.testing.expectEqualStrings("work", config.menu_id);
    try std.testing.expectEqual(@as(f64, 40), config.row_height);
    try std.testing.expectEqual(appconfig.NumericSelectionMode.off, config.numeric_selection_mode);
    try std.testing.expectEqual(@as(f64, 24), config.icon_column_width);
    try std.testing.expectEqual(try parse.parseColorOptional("#010203"), config.selection_color);
    try std.testing.expectError(error.InvalidConfigKey, applyConfigContents(arena.allocator(), &config, &diag, "rowheight: 1"));
}

test "bad config values name the key, value and line" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    try std.testing.expectError(error.InvalidBool, applyConfigContents(arena.allocator(), &config, &diag,
        \\# comment
        \\title: Menu
        \\alternateRows: maybe
    ));
    try std.testing.expectEqualStrings("alternateRows", diag.source);
    try std.testing.expectEqualStrings("maybe", diag.value.?);
    try std.testing.expectEqual(@as(usize, 3), diag.line);
    try std.testing.expectError(error.InvalidConfigKey, applyConfigContents(arena.allocator(), &config, &diag, "\nrowheight: 1"));
    try std.testing.expectEqualStrings("rowheight", diag.source);
    try std.testing.expectEqual(@as(usize, 2), diag.line);
}

test "a known key without a colon is skipped with a warning, stray lines silently" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var config = appconfig.defaults();
    var diag: parse.Diag = .{ .file = "config.yaml" };
    try applyConfigContents(arena.allocator(), &config, &diag, "just some stray text\nrowHeight 40\nmenu_id\ntitle: Menu");
    try std.testing.expectEqual(appconfig.defaults().row_height, config.row_height);
    // the lines after it still apply
    try std.testing.expectEqualStrings("Menu", config.title);
    try std.testing.expectEqual(@as(usize, 2), diag.warnings.items.len);
    try std.testing.expectEqualStrings("config.yaml line 2: rowHeight: expected 'key: value' (missing colon), got \"rowHeight 40\"; see zmenu --help (line ignored)", diag.warnings.items[0]);
    try std.testing.expectEqualStrings("config.yaml line 3: menu_id: expected 'key: value' (missing colon), got \"menu_id\"; see zmenu --help (line ignored)", diag.warnings.items[1]);
}

test "out of range sizes in config are clamped with a warning" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const size_keys = [_]struct { []const u8, []const u8 }{
        .{ "min_width", "window_width" },
        .{ "min_height", "window_height" },
        .{ "max_width", "max_width" },
        .{ "max_height", "max_height" },
        .{ "row_height", "row_height" },
        .{ "field_height", "field_height" },
        .{ "padding", "padding" },
        .{ "numeric_column_width", "numeric_column_width" },
        .{ "icon_column_width", "icon_column_width" },
        .{ "corner_radius", "corner_radius" },
    };
    inline for (size_keys) |pair| {
        var config = appconfig.defaults();
        var diag: parse.Diag = .{ .file = "config.yaml" };
        try applyConfigContents(arena.allocator(), &config, &diag, "title: x\n" ++ pair[0] ++ ": -1");
        try std.testing.expectEqual(@as(f64, 0), @field(config, pair[1]));
        try std.testing.expectEqualStrings("config.yaml line 2: " ++ pair[0] ++ ": expected a size from 0 to 100000, got \"-1\"; see zmenu --help (using 0)", diag.warnings.items[0]);
        try applyConfigContents(arena.allocator(), &config, &diag, pair[0] ++ ": 1e21");
        try std.testing.expectEqual(parse.max_size, @field(config, pair[1]));
        try std.testing.expectEqual(@as(usize, 2), diag.warnings.items.len);
        // text that is no number never worked and still names the line
        try std.testing.expectError(error.InvalidCharacter, applyConfigContents(arena.allocator(), &config, &diag, pair[0] ++ ": wide"));
    }
}

const test_env = @import("../test_env.zig");

test "config file errors name the file, and --init-config names an existing file" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const scratch = try test_env.Scratch.init(allocator, "config-diag");
    defer scratch.deinit();
    const guard = try test_env.Guard.init(allocator, &.{ "HOME", "XDG_CONFIG_HOME" });
    defer guard.restore();
    test_env.set("HOME", try scratch.path("/home"));
    test_env.unset("XDG_CONFIG_HOME");

    var diag: parse.Diag = .{};
    const path = try writeDefaultConfig(allocator, "", &diag);
    try std.testing.expectError(error.PathAlreadyExists, writeDefaultConfig(allocator, "", &diag));
    const exists = try std.fmt.allocPrint(allocator, "{s}: file already exists; edit or remove it first; see zmenu --help", .{path});
    try std.testing.expectEqualStrings(exists, try parse.formatError(allocator, &diag, error.PathAlreadyExists));

    const file = try io_compat.createFileAbsolute(path, .{});
    try io_compat.filePrint(file, "title: Menu\npadding: wide\n", .{});
    io_compat.closeFile(file);
    var config = appconfig.defaults();
    diag = .{};
    try std.testing.expectError(error.InvalidCharacter, loadConfigFile(allocator, "", &config, &diag));
    const msg = try parse.formatError(allocator, &diag, error.InvalidCharacter);
    const expected = try std.fmt.allocPrint(allocator, "{s} line 2: padding: expected a number, got \"wide\"; see zmenu --help", .{path});
    try std.testing.expectEqualStrings(expected, msg);

    // after a good load nothing points into the freed file contents
    const ok = try io_compat.createFileAbsolute(path, .{});
    try io_compat.filePrint(ok, "padding: 3\n", .{});
    io_compat.closeFile(ok);
    diag = .{};
    try loadConfigFile(allocator, "", &config, &diag);
    try std.testing.expectEqualStrings("", diag.source);
    try std.testing.expectEqual(null, diag.value);
    try std.testing.expectEqual(null, diag.file);
}

test "restore_query config key and env var" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    try applyConfigContents(allocator, &config, &diag, "restore_query: false");
    try std.testing.expect(!config.restore_query);
    try applyConfigContents(allocator, &config, &diag, "restoreQuery: true");
    try std.testing.expect(config.restore_query);

    const env = @import("env.zig");
    const guard = try test_env.Guard.init(allocator, &.{ "GMENU_MENU_ID", "GMENU_TERMINAL_MODE", "GMENU_RESTORE_QUERY" });
    defer guard.restore();
    test_env.unset("GMENU_MENU_ID");
    test_env.unset("GMENU_TERMINAL_MODE");
    test_env.set("GMENU_RESTORE_QUERY", "no");
    try env.applyEnv(allocator, &config, &diag);
    try std.testing.expect(!config.restore_query);
}

test "--init-config text loads back as the defaults" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    const text = try defaultConfigText(allocator, "");
    // every key the file layer accepts is in the template, limit included
    try std.testing.expect(std.mem.indexOf(u8, text, "limit: 0") != null);
    try applyConfigContents(allocator, &config, &diag, text);
    try std.testing.expectEqualDeep(appconfig.defaults(), config);
}

test "share_usage is off by default; config key, env var and flags turn it on and off" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    try std.testing.expect(!config.share_usage);
    try std.testing.expect(std.mem.indexOf(u8, try defaultConfigText(allocator, ""), "share_usage: false") != null);

    try applyConfigContents(allocator, &config, &diag, "share_usage: true");
    try std.testing.expect(config.share_usage);
    try applyConfigContents(allocator, &config, &diag, "shareUsage: false");
    try std.testing.expect(!config.share_usage);

    const env = @import("env.zig");
    const guard = try test_env.Guard.init(allocator, &.{ "GMENU_MENU_ID", "GMENU_TERMINAL_MODE", "GMENU_SHARE_USAGE" });
    defer guard.restore();
    test_env.unset("GMENU_MENU_ID");
    test_env.unset("GMENU_TERMINAL_MODE");
    test_env.set("GMENU_SHARE_USAGE", "1");
    try env.applyEnv(allocator, &config, &diag);
    try std.testing.expect(config.share_usage);

    const args = @import("args.zig");
    try args.applyArgs(allocator, &.{ "zmenu", "--no-share-usage" }, &config, &diag);
    try std.testing.expect(!config.share_usage);
    try args.applyArgs(allocator, &.{ "zmenu", "--share-usage" }, &config, &diag);
    try std.testing.expect(config.share_usage);
}

test "a hash inside an unquoted value is not a comment" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    try applyConfigContents(arena.allocator(), &config, &diag,
        \\text_color: #112233
        \\selectionColor: #aabbccdd # accent
        \\background_color: # pick one later
        \\title: C# snippets # trailing comment
    );
    try std.testing.expectEqual(try parse.parseColorOptional("#112233"), config.text_color);
    try std.testing.expectEqual(try parse.parseColorOptional("#aabbccdd"), config.selection_color);
    try std.testing.expectEqual(null, config.background_color);
    try std.testing.expectEqualStrings("C# snippets", config.title);
}

test "a comment right after a quoted or non-text value still ends it" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var config = appconfig.defaults();
    var diag: parse.Diag = .{};
    try applyConfigContents(arena.allocator(), &config, &diag,
        \\preserve_order: true#c
        \\limit: 10#c
        \\background_color: "#112233"#c
        \\title: "a"#c
        \\menu_id: work#home
        \\text_color: #112233 dark blue
        \\prompt:#none
    );
    try std.testing.expectEqualStrings("work", config.menu_id);
    try std.testing.expectEqual(null, config.text_color);
    try std.testing.expectEqualStrings("", config.placeholder);
    try std.testing.expect(config.search.preserve_order);
    try std.testing.expectEqual(try parse.parseColorOptional("#112233"), config.background_color);
    try std.testing.expectEqualStrings("a", config.title);
}
