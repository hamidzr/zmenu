const std = @import("std");
const io_compat = @import("io_compat.zig");
const appconfig = @import("config.zig");
const menu = @import("menu.zig");
const mods_mod = @import("mods.zig");

const Mods = mods_mod.Mods;

pub const Decision = union(enum) {
    /// nothing to accept; keep the menu open
    ignore,
    /// label is cached, output goes to stdout
    output: struct { label: []const u8, output: []const u8 },
};

/// What accepting prints for an item the caller holds itself (the action panel
/// keeps a copy of the item it was opened for).
pub const Held = struct {
    label: []const u8,
    payload: ?[]const u8,
    arg: ?[]const u8 = null,
    result: ?[]const u8 = null,
};

/// `arena` owns the spliced output; the caller prints it and exits
pub fn decide(arena: std.mem.Allocator, model: *menu.Model, ipc_only: bool, accept_custom_selection: bool, query: []const u8, mods: Mods) Decision {
    if (model.rows.items.len == 0) {
        // ipc-only has no custom selection: there is no payload to print
        if (ipc_only or !accept_custom_selection) return .ignore;
        // nothing typed either, as before the first item of a stream: a blank
        // line with exit 0 would look like a pick to the caller
        if (std.mem.trim(u8, query, " \t").len == 0) return .ignore;
        return .{ .output = .{ .label = query, .output = query } };
    }

    // no selection falls back to the first row
    const row = model.selectedRow() orelse 0;
    const item = model.rowItem(row);
    const expanded = model.rows.items[row].expanded;
    return decideHeld(arena, .{
        .label = model.rowLabel(row),
        .payload = item.ipc_payload,
        .arg = if (expanded) |e| e.arg else null,
        .result = if (expanded) |e| e.result else null,
    }, ipc_only, query, mods);
}

/// `query` is the search text the user typed for the item, `mods` the modifiers of the accept
pub fn decideHeld(arena: std.mem.Allocator, held: Held, ipc_only: bool, query: []const u8, mods: Mods) Decision {
    if (!ipc_only) return .{ .output = .{ .label = held.label, .output = held.label } };
    const payload = held.payload orelse return .{ .output = .{ .label = held.label, .output = held.label } };
    var mods_buf: [mods_mod.canonical_max_len]u8 = undefined;
    const fields = Fields{
        .query = query,
        .mods = mods.canonical(&mods_buf),
        .arg = held.arg,
        .result = held.result,
    };
    // a payload that cannot be spliced (cannot happen for stored payloads) goes out as stored
    const output = spliceFields(arena, payload, fields) catch payload;
    return .{ .output = .{ .label = held.label, .output = output } };
}

/// what zmenu adds to the stored payload on accept
pub const Fields = struct {
    /// the full raw query text, always
    query: []const u8,
    /// canonical "+"-joined modifiers; null or empty adds nothing
    mods: ?[]const u8 = null,
    /// template rows: the prefix remainder, the whole query, or the expression
    arg: ?[]const u8 = null,
    /// calc rows: the formatted value
    result: ?[]const u8 = null,
};

/// Splices `fields` into the payload object. An existing key of the same name is
/// replaced, so the injected value wins and no key repeats. Values are JSON-escaped.
pub fn spliceFields(arena: std.mem.Allocator, payload: []const u8, fields: Fields) ![]const u8 {
    var parsed = try std.json.parseFromSliceLeaky(std.json.Value, arena, payload, .{});
    if (parsed != .object) return error.NotAnObject;
    // invalid UTF-8 would stringify as a byte array, not a string; replace it
    try parsed.object.put(arena, "query", .{ .string = try io_compat.sanitizeUtf8(arena, fields.query) });
    if (fields.mods) |mods| {
        if (mods.len > 0) try parsed.object.put(arena, "mods", .{ .string = try io_compat.sanitizeUtf8(arena, mods) });
    }
    if (fields.arg) |arg| try parsed.object.put(arena, "arg", .{ .string = try io_compat.sanitizeUtf8(arena, arg) });
    if (fields.result) |result| try parsed.object.put(arena, "result", .{ .string = try io_compat.sanitizeUtf8(arena, result) });
    var out: std.Io.Writer.Allocating = .init(arena);
    try std.json.Stringify.value(parsed, .{}, &out.writer);
    return out.written();
}

fn testModel(allocator: std.mem.Allocator) !menu.Model {
    const items = try allocator.alloc(menu.MenuItem, 2);
    items[0] = .{ .label = "alpha", .index = 0, .icon = null, .ipc_payload = "{\"label\":\"alpha\",\"id\":\"a\"}" };
    items[1] = .{ .label = "beta", .index = 1, .icon = null };
    return menu.Model.init(allocator, items, false);
}

fn expectOutput(decision: Decision, label: []const u8, output: []const u8) !void {
    try std.testing.expectEqualStrings(label, decision.output.label);
    try std.testing.expectEqualStrings(output, decision.output.output);
}

fn expectJsonField(arena: std.mem.Allocator, output: []const u8, key: []const u8, expected: ?[]const u8) !void {
    const parsed = try std.json.parseFromSliceLeaky(std.json.Value, arena, output, .{});
    const value = parsed.object.get(key) orelse {
        try std.testing.expect(expected == null);
        return;
    };
    try std.testing.expectEqualStrings(expected.?, value.string);
}

test "accept prefers selection and falls back to first match" {
    const allocator = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    var model = try testModel(allocator);
    defer model.deinit(allocator);
    model.applyFilter("", .{});

    model.selected = 1;
    try expectOutput(decide(arena.allocator(), &model, false, true, "", .{}), "beta", "beta");
    model.selected = -1;
    try expectOutput(decide(arena.allocator(), &model, false, true, "", .{}), "alpha", "alpha");
}

test "ipc-only accept prints the stored payload with the query, or the label" {
    const allocator = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    var model = try testModel(allocator);
    defer model.deinit(allocator);
    model.applyFilter("", .{});

    model.selected = 0;
    try expectOutput(decide(arena.allocator(), &model, true, true, "", .{}), "alpha", "{\"label\":\"alpha\",\"id\":\"a\",\"query\":\"\"}");
    model.selected = 1;
    try expectOutput(decide(arena.allocator(), &model, true, true, "", .{}), "beta", "beta");
}

test "no matches keeps the menu open in ipc-only, else custom or ignore" {
    const allocator = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    var model = try testModel(allocator);
    defer model.deinit(allocator);
    model.applyFilter("zzz", .{ .levenshtein_fallback = false });
    try std.testing.expectEqual(@as(usize, 0), model.rows.items.len);

    try std.testing.expect(decide(arena.allocator(), &model, true, true, "zzz", .{}) == .ignore);
    try std.testing.expect(decide(arena.allocator(), &model, false, false, "zzz", .{}) == .ignore);
    try expectOutput(decide(arena.allocator(), &model, false, true, "zzz", .{}), "zzz", "zzz");
}

test "Enter on an empty list with nothing typed is not a pick" {
    const allocator = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    // --follow-stdin before its first item
    var model = try menu.Model.init(allocator, try allocator.alloc(menu.MenuItem, 0), false);
    defer model.deinit(allocator);

    for ([_][]const u8{ "", "  " }) |query| {
        model.applyFilter(query, .{});
        try std.testing.expect(decide(arena.allocator(), &model, false, true, query, .{}) == .ignore);
    }
    // typed text is still a pick of its own, printed as typed
    model.applyFilter(" new", .{});
    try expectOutput(decide(arena.allocator(), &model, false, true, " new", .{}), " new", " new");
}

test "a typo suggestion never takes Enter from typed text of several words" {
    const allocator = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const items = try allocator.alloc(menu.MenuItem, 1);
    items[0] = .{ .label = "Fix logic page", .index = 0, .icon = null };
    var model = try menu.Model.init(allocator, items, false);
    defer model.deinit(allocator);

    var config = appconfig.defaults();
    const query = "fix login page";
    model.applyFilter(query, config.searchOptions());
    try expectOutput(decide(arena.allocator(), &model, config.ipc_only, config.accept_custom_selection, query, .{}), query, query);

    // with no use for the typed text the suggestion is welcome
    config.accept_custom_selection = false;
    model.applyFilter(query, config.searchOptions());
    try expectOutput(decide(arena.allocator(), &model, config.ipc_only, config.accept_custom_selection, query, .{}), "Fix logic page", "Fix logic page");
}

test "Korean and Japanese labels match in either form and print their own bytes" {
    const allocator = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const korean = "\u{1112}\u{1161}\u{11AB}\u{1100}\u{1173}\u{11AF}.txt";
    const japanese = "\u{30AB}\u{3099}\u{30A4}\u{30C8}\u{3099}.pdf";
    const labels = [_][:0]const u8{ korean, japanese, "문서", "デスク" };
    const items = try allocator.alloc(menu.MenuItem, labels.len);
    for (items, labels, 0..) |*item, label, i| item.* = .{ .label = label, .index = i, .icon = null };
    var model = try menu.Model.init(allocator, items, false);
    defer model.deinit(allocator);

    const cases = [_]struct { []const u8, []const u8 }{
        .{ "한글", korean },
        .{ "ガイド", japanese },
        .{ "\u{1106}\u{116E}\u{11AB}\u{1109}\u{1165}", "문서" },
        .{ "\u{30C6}\u{3099}ス", "デスク" },
    };
    const config = appconfig.defaults();
    for (cases) |case| {
        model.applyFilter(case[0], config.searchOptions());
        try std.testing.expectEqual(@as(usize, 1), model.rows.items.len);
        try expectOutput(decide(arena.allocator(), &model, false, true, case[0], .{}), case[1], case[1]);
    }
    // the voicing mark counts: this is another word
    model.applyFilter("カイト", config.searchOptions());
    try std.testing.expectEqual(@as(usize, 0), model.rows.items.len);
}

test "splice adds fields, escapes values and lets the injected value win" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const out = try spliceFields(a, "{\"id\":\"x\",\"query\":\"old\",\"arg\":\"old\"}", .{
        .query = "say \"hi\"\n\\",
        .mods = "shift+cmd",
        .arg = "a\tb",
        .result = "42",
    });
    try expectJsonField(a, out, "id", "x");
    try expectJsonField(a, out, "query", "say \"hi\"\n\\");
    try expectJsonField(a, out, "mods", "shift+cmd");
    try expectJsonField(a, out, "arg", "a\tb");
    try expectJsonField(a, out, "result", "42");
    // no key repeats
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, out, "\"query\""));
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, out, "\"arg\""));
}

test "splice omits empty mods and unset fields" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const out = try spliceFields(a, "{\"label\":\"x\"}", .{ .query = "q", .mods = "" });
    try expectJsonField(a, out, "mods", null);
    try expectJsonField(a, out, "arg", null);
    try expectJsonField(a, out, "result", null);
    try expectJsonField(a, out, "query", "q");
    try std.testing.expectError(error.NotAnObject, spliceFields(a, "[1]", .{ .query = "q" }));
}

test "splice keeps non-UTF-8 field values as strings" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const out = try spliceFields(a, "{\"label\":\"x\"}", .{ .query = "a\xffb", .mods = "\xffcmd", .arg = "\xc3c", .result = "\xfe" });
    const parsed = try std.json.parseFromSliceLeaky(std.json.Value, a, out, .{});
    try std.testing.expectEqualStrings("a\u{FFFD}b", parsed.object.get("query").?.string);
    try std.testing.expectEqualStrings("\u{FFFD}cmd", parsed.object.get("mods").?.string);
    try std.testing.expectEqualStrings("\u{FFFD}", parsed.object.get("result").?.string);
}

test "template rows output their arg and result" {
    const allocator = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const items = try allocator.alloc(menu.MenuItem, 3);
    items[0] = .{ .label = "Safari", .index = 0, .icon = null, .ipc_payload = "{\"id\":\"app:safari\",\"label\":\"Safari\"}" };
    items[1] = .{
        .label = "Search Google for {q}",
        .index = 1,
        .icon = null,
        .template = .prefix,
        .template_prefix = "g ",
        .ipc_payload = "{\"id\":\"g\",\"label\":\"Search Google for {q}\"}",
    };
    items[2] = .{
        .label = "{result}",
        .subtitle = "{q}",
        .index = 2,
        .icon = null,
        .template = .calc,
        .ipc_payload = "{\"id\":\"calc\",\"label\":\"{result}\"}",
    };
    var model = try menu.Model.init(allocator, items, false);
    defer model.deinit(allocator);

    model.applyFilter("g weather", .{});
    model.selected = 0;
    const prefixed = decide(arena.allocator(), &model, true, false, "g weather", .{});
    try std.testing.expectEqualStrings("Search Google for weather", prefixed.output.label);
    try expectJsonField(arena.allocator(), prefixed.output.output, "arg", "weather");
    try expectJsonField(arena.allocator(), prefixed.output.output, "query", "g weather");
    try expectJsonField(arena.allocator(), prefixed.output.output, "result", null);
    try expectJsonField(arena.allocator(), prefixed.output.output, "id", "g");

    model.applyFilter("12*(3+4)", .{});
    model.selected = 0;
    const calc = decide(arena.allocator(), &model, true, false, "12*(3+4)", .{});
    try std.testing.expectEqualStrings("84", calc.output.label);
    try expectJsonField(arena.allocator(), calc.output.output, "arg", "12*(3+4)");
    try expectJsonField(arena.allocator(), calc.output.output, "result", "84");
    try expectJsonField(arena.allocator(), calc.output.output, "query", "12*(3+4)");
}

test "mods are output in canonical order and omitted when empty" {
    const allocator = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    var model = try testModel(allocator);
    defer model.deinit(allocator);
    model.applyFilter("", .{});
    model.selected = 0;

    const plain = decide(arena.allocator(), &model, true, true, "q", .{});
    try expectJsonField(arena.allocator(), plain.output.output, "mods", null);
    const combo = decide(arena.allocator(), &model, true, true, "q", .{ .cmd = true, .alt = true, .ctrl = true });
    try expectJsonField(arena.allocator(), combo.output.output, "mods", "ctrl+alt+cmd");
    try expectJsonField(arena.allocator(), combo.output.output, "id", "a");
    try expectJsonField(arena.allocator(), combo.output.output, "query", "q");
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, combo.output.output, "\"mods\""));
}

test "classic accept prints the raw label bytes, NUL included" {
    const allocator = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const items = try allocator.alloc(menu.MenuItem, 1);
    items[0] = .{ .label = "a\x00b", .index = 0, .icon = null };
    var model = try menu.Model.init(allocator, items, false);
    defer model.deinit(allocator);
    model.applyFilter("", .{});
    const out = decide(arena.allocator(), &model, false, true, "", .{});
    try std.testing.expectEqualStrings("a\x00b", out.output.label);
    try std.testing.expectEqualStrings("a\x00b", out.output.output);
}

test "classic accept of a template row prints the raw expanded label" {
    const allocator = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const items = try allocator.alloc(menu.MenuItem, 1);
    items[0] = .{ .label = "x\x00{q}", .index = 0, .icon = null, .template = .prefix, .template_prefix = "g " };
    var model = try menu.Model.init(allocator, items, false);
    defer model.deinit(allocator);
    model.applyFilter("g a\x00b", .{});
    try std.testing.expectEqual(@as(usize, 1), model.rowCount());
    const out = decide(arena.allocator(), &model, false, true, "g a\x00b", .{});
    try std.testing.expectEqualStrings("x\x00a\x00b", out.output.label);
    try std.testing.expectEqualStrings("x\x00a\x00b", out.output.output);
}

test "a held item prints its own payload with the saved query, mods, arg and result" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const held = Held{
        .label = "Safari",
        .payload = "{\"id\":\"win:1\",\"label\":\"Safari\",\"mods\":\"old\"}",
        .arg = "weather",
        .result = "84",
    };
    const out = decideHeld(a, held, true, "saf", .{ .alt = true });
    try std.testing.expectEqualStrings("Safari", out.output.label);
    try expectJsonField(a, out.output.output, "id", "win:1");
    try expectJsonField(a, out.output.output, "mods", "alt");
    try expectJsonField(a, out.output.output, "query", "saf");
    try expectJsonField(a, out.output.output, "arg", "weather");
    try expectJsonField(a, out.output.output, "result", "84");
    // without ipc-only, or without a payload, only the label goes out
    try expectOutput(decideHeld(a, held, false, "saf", .{}), "Safari", "Safari");
    try expectOutput(decideHeld(a, .{ .label = "x", .payload = null }, true, "q", .{}), "x", "x");
}
