const std = @import("std");
const rank = @import("rank.zig");
const score = @import("score.zig");
const types = @import("types.zig");
const util = @import("util.zig");

pub fn directSearch(labels: []const []const u8, query: []const u8, matches: *std.ArrayList(types.Match)) void {
    for (labels, 0..) |label, idx| {
        if (containsSmartCase(label, query)) {
            matches.appendAssumeCapacity(.{ .index = idx, .score = 0 });
        }
    }
}

/// Every space-separated token must match; token scores add up. Higher
/// scores first, ties keep label order (the client order carries recency).
pub fn fuzzyTokenSearch(
    labels: []const []const u8,
    query: []const u8,
    matches: *std.ArrayList(types.Match),
) void {
    matches.clearRetainingCapacity();
    outer: for (labels, 0..) |label, idx| {
        var total: i32 = 0;
        var tokens = std.mem.splitScalar(u8, query, ' ');
        while (tokens.next()) |token| {
            if (token.len == 0) continue;
            total +|= rank.tokenScore(token, label) orelse continue :outer;
        }
        matches.appendAssumeCapacity(.{ .index = idx, .score = total });
    }
    std.mem.sort(types.Match, matches.items, {}, scoreDescIndexAsc);
}

/// `fuzzyTokenSearch` over items searched by label, subtitle and keywords.
/// `candidates` picks the docs to search; match indexes are positions in it.
/// Notices come after the other matches. `matches` needs room for every
/// candidate.
pub fn fuzzyDocSearch(
    docs: []const types.Doc,
    candidates: []const usize,
    query: []const u8,
    matches: *std.ArrayList(types.Match),
) void {
    matches.clearRetainingCapacity();
    // notices collect at the back of the buffer, so each group is sorted on its
    // own: one sort over both would lose the input order most scores tie in
    const buffer = matches.items.ptr[0..matches.capacity];
    var notices: usize = 0;
    var words: i32 = 0;
    var counted = std.mem.tokenizeScalar(u8, query, ' ');
    while (counted.next()) |_| words +|= 1;

    outer: for (candidates, 0..) |doc_index, position| {
        const doc = docs[doc_index];
        var total: i32 = 0;
        var tokens = std.mem.splitScalar(u8, query, ' ');
        while (tokens.next()) |token| {
            if (token.len == 0) continue;
            total +|= rank.docTokenScore(token, doc.label, doc.subtitle, doc.keywords) orelse continue :outer;
        }
        var match = types.Match{ .index = position, .score = total };
        if (doc.label.len == query.len or doc.role != .plain) applyRole(doc, query, words, &match);
        if (match.notice) {
            notices += 1;
            buffer[buffer.len - notices] = match;
        } else {
            matches.appendAssumeCapacity(match);
        }
    }
    // no two matches compare equal, so an unstable sort gives one order
    std.sort.pdq(types.Match, matches.items, {}, scoreDescIndexAsc);
    if (notices == 0) return;

    const held = buffer[buffer.len - notices ..];
    std.mem.reverse(types.Match, held);
    std.sort.pdq(types.Match, held, {}, scoreDescIndexAsc);
    const start = matches.items.len;
    matches.items.len += notices;
    std.mem.copyForwards(types.Match, matches.items[start..], held);
}

/// the ranking an item's kind or a whole field adds to its token scores. Kept
/// out of line: inlined, it slows the scoring loop for every item
noinline fn applyRole(doc: types.Doc, query: []const u8, words: i32, match: *types.Match) void {
    const app_name = if (doc.role == .window) doc.subtitle else "";
    if (doc.label.len == query.len or app_name.len == query.len) {
        match.score = rank.wholeFieldScore(query, doc.label, app_name, match.score, words);
    }
    match.notice = isNotice(doc, query);
}

/// whether a match on `doc` goes behind the others: a status row, unless the
/// query asks for it by its whole label
pub fn isNotice(doc: types.Doc, query: []const u8) bool {
    return doc.role == .notice and !rank.isWholeField(query, doc.label);
}

pub fn fuzzySearchBrute(
    labels: []const []const u8,
    query: []const u8,
    min_consecutive: usize,
    matches: *std.ArrayList(types.Match),
) void {
    fuzzySearchBruteOnIndices(labels, null, query, min_consecutive, matches);
}

/// null indices means every label
fn fuzzySearchBruteOnIndices(
    labels: []const []const u8,
    indices: ?[]const usize,
    query: []const u8,
    min_consecutive: usize,
    matches: *std.ArrayList(types.Match),
) void {
    matches.clearRetainingCapacity();
    const count = if (indices) |list| list.len else labels.len;
    if (query.len == 0) {
        for (0..count) |n| {
            matches.appendAssumeCapacity(.{ .index = labelIndex(indices, n), .score = 0 });
        }
        return;
    }

    for (0..count) |n| {
        const idx = labelIndex(indices, n);
        if (containsSmartCase(labels[idx], query)) {
            // direct substring matches should rank ahead of fuzzy subsequence matches when we sort later
            matches.appendAssumeCapacity(.{ .index = idx, .score = 1 });
        }
    }
    for (0..count) |n| {
        const idx = labelIndex(indices, n);
        const label = labels[idx];
        if (!containsSmartCase(label, query) and fuzzyContainsConsec(label, query, min_consecutive)) {
            matches.appendAssumeCapacity(.{ .index = idx, .score = 0 });
        }
    }
}

fn labelIndex(indices: ?[]const usize, n: usize) usize {
    return if (indices) |list| list[n] else n;
}

pub fn fuzzyScoreSearch(
    labels: []const []const u8,
    query: []const u8,
    preserve_order: bool,
    matches: *std.ArrayList(types.Match),
) void {
    matches.clearRetainingCapacity();
    if (query.len == 0) return;

    for (labels, 0..) |label, idx| {
        if (score.sahilmScore(query, label)) |score_val| {
            matches.appendAssumeCapacity(.{ .index = idx, .score = score_val });
        }
    }

    std.mem.sort(types.Match, matches.items, {}, scoreDescIndexAsc);
    filterOutUnlikelyMatches(matches);

    if (preserve_order) {
        std.mem.sort(types.Match, matches.items, {}, indexAsc);
    }
}

fn filterOutUnlikelyMatches(matches: *std.ArrayList(types.Match)) void {
    if (matches.items.len == 0) return;
    if (matches.items[0].score <= 0) return;

    var write: usize = 0;
    for (matches.items) |match| {
        if (match.score > 0) {
            matches.items[write] = match;
            write += 1;
        }
    }
    matches.items = matches.items[0..write];
}

fn containsSmartCase(haystack: []const u8, needle: []const u8) bool {
    if (util.hasUpperAscii(needle)) {
        return std.mem.indexOf(u8, haystack, needle) != null;
    }
    return util.containsInsensitive(haystack, needle);
}

fn fuzzyContainsConsec(s: []const u8, query: []const u8, min_consecutive: usize) bool {
    if (query.len == 0) return true;

    var min = min_consecutive;
    if (min < 1) min = 1;
    if (min > query.len) min = query.len;
    while (min < query.len and util.continuesChar(query, min)) min += 1;
    if (s.len < min) return false;

    var i: usize = 0;
    while (i + min <= s.len) : (i += 1) {
        var k: usize = 0;
        while (k < min) : (k += 1) {
            if (!util.charsEqual(s[i + k], query[k], true)) {
                break;
            }
        }
        if (k != min) continue;

        var query_index = min;
        var j = i + min;
        while (j < s.len and query_index < query.len) {
            const len = util.wholeCharAt(query, query_index, s, j);
            query_index += len;
            j += @max(len, 1);
        }
        // query[min..] is not a subsequence of this suffix, so it is not of any shorter one
        return query_index == query.len;
    }

    return false;
}

pub fn scoreDescIndexAsc(_: void, a: types.Match, b: types.Match) bool {
    if (a.score == b.score) return a.index < b.index;
    return a.score > b.score;
}

pub fn indexAsc(_: void, a: types.Match, b: types.Match) bool {
    return a.index < b.index;
}

test "consecutive match gives up after the first prefix hit that fails" {
    const long = "ab" ++ "ab" ++ "ab" ++ "ab" ++ "ab" ++ "ab" ++ "ab" ++ "ab" ++ "x";
    try std.testing.expect(!fuzzyContainsConsec(long, "abz", 2));
    try std.testing.expect(fuzzyContainsConsec(long, "abx", 2));
    try std.testing.expect(fuzzyContainsConsec("xxabyyc", "abc", 2));
    try std.testing.expect(!fuzzyContainsConsec("abab", "acb", 2));
}
