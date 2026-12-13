//! Template items (prefix, fallback, calc) carry label text with `{q}` and
//! `{result}` placeholders, filled in per query. Plain Zig so the rules are
//! testable headless.

const std = @import("std");

/// `text` with `{q}` replaced by `query` and `{result}` by `result`. Without a
/// result `{result}` stays as typed. NUL-terminated for AppKit; embedded NUL
/// bytes (from an IPC label or query) become U+FFFD so the string does not
/// end early when AppKit reads it as a C string, as `row_text.compose` does.
pub fn expand(allocator: std.mem.Allocator, text: []const u8, query: []const u8, result: ?[]const u8) std.mem.Allocator.Error![:0]u8 {
    var out = std.ArrayList(u8).empty;
    errdefer out.deinit(allocator);

    var rest = text;
    while (rest.len > 0) {
        if (std.mem.startsWith(u8, rest, "{q}")) {
            try appendDrawn(allocator, &out, query);
            rest = rest["{q}".len..];
        } else if (result != null and std.mem.startsWith(u8, rest, "{result}")) {
            try appendDrawn(allocator, &out, result.?);
            rest = rest["{result}".len..];
        } else {
            try appendDrawn(allocator, &out, rest[0..1]);
            rest = rest[1..];
        }
    }
    return out.toOwnedSliceSentinel(allocator, 0);
}

fn appendDrawn(allocator: std.mem.Allocator, out: *std.ArrayList(u8), text: []const u8) std.mem.Allocator.Error!void {
    var rest = text;
    while (std.mem.indexOfScalar(u8, rest, 0)) |nul| {
        try out.appendSlice(allocator, rest[0..nul]);
        try out.appendSlice(allocator, "\u{FFFD}");
        rest = rest[nul + 1 ..];
    }
    try out.appendSlice(allocator, rest);
}

/// The query after `prefix` (leading spaces trimmed) when the query starts with
/// it, ASCII case-insensitively. Null otherwise, and for an empty prefix.
pub fn prefixRemainder(prefix: []const u8, query: []const u8) ?[]const u8 {
    if (prefix.len == 0 or query.len < prefix.len) return null;
    if (!std.ascii.eqlIgnoreCase(query[0..prefix.len], prefix)) return null;
    return std.mem.trimStart(u8, query[prefix.len..], " ");
}

fn expectExpand(text: []const u8, query: []const u8, result: ?[]const u8, expected: []const u8) !void {
    const out = try expand(std.testing.allocator, text, query, result);
    defer std.testing.allocator.free(out);
    try std.testing.expectEqualStrings(expected, out);
    try std.testing.expectEqual(@as(u8, 0), out[out.len]);
}

test "expand fills query and result" {
    try expectExpand("Search Google for {q}", "weather", null, "Search Google for weather");
    try expectExpand("{result}", "1+2", "3", "3");
    try expectExpand("{q} = {result}", "1+2", "3", "1+2 = 3");
    try expectExpand("{q}{q}", "ab", null, "abab");
    try expectExpand("no placeholders", "x", "y", "no placeholders");
    try expectExpand("{q}", "", null, "");
    try expectExpand("", "x", null, "");
}

test "expand leaves other braces and a missing result alone" {
    try expectExpand("{result} for {q}", "x", null, "{result} for x");
    try expectExpand("{Q} {query} {", "x", "y", "{Q} {query} {");
    // the query is inserted verbatim, not rescanned
    try expectExpand("{q}", "{q}{result}", "r", "{q}{result}");
    try expectExpand("café {q}", "naïve", null, "café naïve");
}

test "expand replaces embedded NUL bytes so the C string does not end early" {
    try expectExpand("a\x00b {q}", "x\x00y", "r\x00z", "a\u{FFFD}b x\u{FFFD}y");
    try expectExpand("{result}", "q", "1\x002", "1\u{FFFD}2");
}

test "prefix remainder trims leading spaces only" {
    try std.testing.expectEqualStrings("weather", prefixRemainder("g ", "g weather").?);
    try std.testing.expectEqualStrings("weather today ", prefixRemainder("g ", "g   weather today ").?);
    try std.testing.expectEqualStrings("", prefixRemainder("g ", "g ").?);
    try std.testing.expectEqualStrings("Weather", prefixRemainder("g ", "G Weather").?);
    try std.testing.expectEqualStrings("x", prefixRemainder("gh", "ghx").?);
}

test "prefix remainder needs the whole prefix" {
    try std.testing.expect(prefixRemainder("g ", "g") == null);
    try std.testing.expect(prefixRemainder("g ", "gx weather") == null);
    try std.testing.expect(prefixRemainder("g ", "") == null);
    try std.testing.expect(prefixRemainder("", "anything") == null);
    // prefix chars must match exactly after ASCII case folding
    try std.testing.expect(prefixRemainder("é ", "E x") == null);
}
