//! Search scopes: a query that starts with "<prefix> " narrows the list to
//! items of the scope's kind and searches only the text after it.

const std = @import("std");
const ipc = @import("ipc.zig");

pub const Scope = ipc.Scope;

pub const Match = struct {
    /// index into the scope list
    index: usize,
    /// the query after the prefix and its space; this is what gets searched
    rest: []const u8,
};

fn usable(scope: Scope) bool {
    return scope.prefix.len > 0 and scope.kind.len > 0;
}

/// whether `query` starts with the prefix and one space
fn prefixStarts(prefix: []const u8, query: []const u8) bool {
    return query.len > prefix.len and query[prefix.len] == ' ' and
        std.ascii.eqlIgnoreCase(query[0..prefix.len], prefix);
}

/// The first scope whose prefix, then one space, starts the query (prefix
/// compared ASCII case-insensitively). Scopes with an empty prefix or kind never match.
pub fn match(scopes: []const Scope, query: []const u8) ?Match {
    for (scopes, 0..) |scope, index| {
        if (!usable(scope) or !prefixStarts(scope.prefix, query)) continue;
        return .{ .index = index, .rest = query[scope.prefix.len + 1 ..] };
    }
    return null;
}

/// Whether the scope at `index` is exclusive and some query selects it. One
/// that nothing selects, because an earlier scope takes its prefix, must not
/// hide items: they could not be found at all.
fn hides(scopes: []const Scope, index: usize) bool {
    const scope = scopes[index];
    if (!scope.exclusive or !usable(scope)) return false;
    for (scopes[0..index]) |earlier| {
        if (!usable(earlier)) continue;
        if (std.ascii.eqlIgnoreCase(earlier.prefix, scope.prefix)) return false;
        if (prefixStarts(earlier.prefix, scope.prefix)) return false;
    }
    return true;
}

/// whether an exclusive scope keeps items of `kind` out of plain queries
pub fn hidesKind(scopes: []const Scope, kind: []const u8) bool {
    for (scopes, 0..) |scope, index| {
        if (std.mem.eql(u8, scope.kind, kind) and hides(scopes, index)) return true;
    }
    return false;
}

pub fn anyExclusive(scopes: []const Scope) bool {
    for (0..scopes.len) |index| {
        if (hides(scopes, index)) return true;
    }
    return false;
}

/// what the counter shows for the scope: its label, else its kind
pub fn displayLabel(scope: Scope) []const u8 {
    return if (scope.label.len > 0) scope.label else scope.kind;
}

const tabs = [_]Scope{
    .{ .prefix = "t", .kind = "tab", .label = "Tabs" },
    .{ .prefix = "win", .kind = "window" },
};

test "a scope needs its prefix and one space" {
    const hit = match(&tabs, "t gmail").?;
    try std.testing.expectEqual(@as(usize, 0), hit.index);
    try std.testing.expectEqualStrings("gmail", hit.rest);

    try std.testing.expect(match(&tabs, "t") == null);
    try std.testing.expect(match(&tabs, "tgmail") == null);
    try std.testing.expect(match(&tabs, "tab gmail") == null);
    try std.testing.expect(match(&tabs, "") == null);
    try std.testing.expect(match(&tabs, " t gmail") == null);
}

test "scope prefixes are case-insensitive and the rest is verbatim" {
    const hit = match(&tabs, "T  Gmail ").?;
    try std.testing.expectEqualStrings(" Gmail ", hit.rest);
    try std.testing.expectEqualStrings("", match(&tabs, "WIN ").?.rest);
    try std.testing.expectEqual(@as(usize, 1), match(&tabs, "Win x").?.index);
}

test "the first matching scope wins and unusable scopes are skipped" {
    const scopes = [_]Scope{
        .{ .prefix = "", .kind = "x" },
        .{ .prefix = "a", .kind = "" },
        .{ .prefix = "a", .kind = "first" },
        .{ .prefix = "a", .kind = "second" },
    };
    try std.testing.expectEqual(@as(usize, 2), match(&scopes, "a q").?.index);
    try std.testing.expect(match(&.{}, "t q") == null);
}

test "only exclusive scopes with a prefix hide their kind" {
    const scopes = [_]Scope{
        .{ .prefix = "tg", .kind = "contact", .exclusive = true },
        .{ .prefix = "t", .kind = "tab" },
        .{ .prefix = "", .kind = "note", .exclusive = true },
    };
    try std.testing.expect(anyExclusive(&scopes));
    try std.testing.expect(hidesKind(&scopes, "contact"));
    try std.testing.expect(!hidesKind(&scopes, "tab"));
    // an unreachable scope must not hide its items for good
    try std.testing.expect(!hidesKind(&scopes, "note"));
    try std.testing.expect(!anyExclusive(&tabs));
}

test "an exclusive scope whose prefix an earlier scope takes hides nothing" {
    const scopes = [_]Scope{
        .{ .prefix = "t", .kind = "tab" },
        .{ .prefix = "T", .kind = "note", .exclusive = true },
        .{ .prefix = "t g", .kind = "contact", .exclusive = true },
        .{ .prefix = "tg", .kind = "chat", .exclusive = true },
    };
    try std.testing.expect(!hidesKind(&scopes, "note"));
    try std.testing.expect(!hidesKind(&scopes, "contact"));
    try std.testing.expect(hidesKind(&scopes, "chat"));
    try std.testing.expect(!anyExclusive(scopes[0..3]));
}

test "display label falls back to the kind" {
    try std.testing.expectEqualStrings("Tabs", displayLabel(tabs[0]));
    try std.testing.expectEqualStrings("window", displayLabel(tabs[1]));
}
