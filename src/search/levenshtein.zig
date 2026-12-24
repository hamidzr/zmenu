const std = @import("std");
const types = @import("types.zig");
const util = @import("util.zig");

const levenshtein_distance_threshold: usize = 2;
/// in letters; shorter queries are within the threshold of almost any short word
const min_query_len: usize = 4;

/// Suggest labels with a word within the distance threshold of the query,
/// so typos like "chrme" find "Google Chrome" without whole-label noise. The
/// words of a longer query are checked one by one, sharing the threshold, when
/// `phrases` is set.
pub fn appendFallbackMatches(labels: []const []const u8, query: []const u8, phrases: bool, matches: *std.ArrayList(types.Match)) void {
    if (letterCount(query) < min_query_len) return;

    var max_len: usize = query.len;
    for (labels) |label| {
        if (label.len > max_len) max_len = label.len;
    }

    const row_buffer = std.heap.page_allocator.alloc(usize, max_len + 1) catch return;
    defer std.heap.page_allocator.free(row_buffer);

    const several_words = std.mem.indexOfScalar(u8, query, ' ') != null;
    // "item 2" is two edits from "item", which says nothing about the number
    const whole_query = !several_words or !hasDigit(query);
    const ignore_case = !util.hasUpperAscii(query);
    // fallbacks appended below have index < idx (labels ascend), so only the
    // primary matches can equal idx; scanning just those keeps this linear
    const primary = matches.items.len;
    for (labels, 0..) |label, idx| {
        var already_matched = false;
        for (matches.items[0..primary]) |match| {
            if (match.index == idx) {
                already_matched = true;
                break;
            }
        }
        if (already_matched) continue;
        var distance: usize = std.math.maxInt(usize);
        if (whole_query) distance = bestWordDistance(query, label, row_buffer, ignore_case);
        if (several_words and phrases) distance = @min(distance, tokensDistance(query, label, row_buffer));
        if (distance <= levenshtein_distance_threshold) {
            matches.appendAssumeCapacity(.{
                .index = idx,
                .score = distanceScore(distance),
                .suggested = true,
            });
        }
    }
}

fn isWordByte(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c >= 0x80;
}

/// code points, or bytes for invalid UTF-8
fn letterCount(text: []const u8) usize {
    return std.unicode.utf8CountCodepoints(text) catch text.len;
}

fn hasDigit(text: []const u8) bool {
    return std.mem.indexOfAny(u8, text, "0123456789") != null;
}

/// whether the label contains the token, not counting the tail of a longer
/// number ("2024" in "12024")
fn containsWord(label: []const u8, token: []const u8) bool {
    if (!std.ascii.isDigit(token[0])) return util.containsInsensitive(label, token);
    var from: usize = 0;
    while (std.ascii.findIgnoreCasePos(label, from, token)) |at| : (from = at + 1) {
        if (at == 0 or !std.ascii.isDigit(label[at - 1])) return true;
    }
    return false;
}

/// Total distance of the query's space-separated words, maxInt past the
/// threshold or when no word has a typo. A word the label contains costs
/// nothing; short words have to be there, and numbers from their first digit on.
fn tokensDistance(query: []const u8, label: []const u8, row: []usize) usize {
    const miss = std.math.maxInt(usize);
    var total: usize = 0;
    var tokens = std.mem.tokenizeScalar(u8, query, ' ');
    while (tokens.next()) |token| {
        if (containsWord(label, token)) continue;
        if (letterCount(token) < min_query_len or hasDigit(token)) return miss;
        total +|= bestWordDistance(token, label, row, !util.hasUpperAscii(token));
        if (total > levenshtein_distance_threshold) return miss;
    }
    // all words present is not a typo; the search method already ruled on those
    return if (total == 0) miss else total;
}

/// smallest distance from the query to any word of the label; row needs
/// label.len + 1 slots
fn bestWordDistance(query: []const u8, label: []const u8, row: []usize, ignore_case: bool) usize {
    var best: usize = std.math.maxInt(usize);
    var i: usize = 0;
    while (i < label.len) {
        if (!isWordByte(label[i])) {
            i += 1;
            continue;
        }
        var end = i;
        while (end < label.len and isWordByte(label[end])) end += 1;
        const word = label[i..end];
        i = end;
        // distance is at least the length gap, so skip guaranteed misses
        const len_gap = @max(word.len, query.len) - @min(word.len, query.len);
        if (len_gap > levenshtein_distance_threshold) continue;
        best = @min(best, levenshteinDistance(query, word, row[0 .. word.len + 1], ignore_case));
    }
    return best;
}

fn levenshteinDistance(a: []const u8, b: []const u8, row: []usize, ignore_case: bool) usize {
    const b_len = b.len;
    var j: usize = 0;
    while (j <= b_len) : (j += 1) {
        row[j] = j;
    }

    var i: usize = 0;
    while (i < a.len) : (i += 1) {
        var prev = row[0];
        row[0] = i + 1;
        j = 0;
        while (j < b_len) : (j += 1) {
            const old = row[j + 1];
            const cost: usize = if (util.charsEqual(a[i], b[j], ignore_case)) 0 else 1;
            const deletion = old + 1;
            const insertion = row[j] + 1;
            const substitution = prev + cost;
            row[j + 1] = @min(deletion, @min(insertion, substitution));
            prev = old;
        }
    }

    return row[b_len];
}

fn distanceScore(distance: usize) i32 {
    const capped: i32 = if (distance > std.math.maxInt(i32)) std.math.maxInt(i32) else @as(i32, @intCast(distance));
    return -capped;
}

test "fallback keeps words at the length-difference boundary" {
    var buf: [8]types.Match = undefined;
    var matches = std.ArrayList(types.Match).initBuffer(&buf);
    // "abcd" -> "abcdef" is two insertions; "abcdefg" is three and must be dropped
    appendFallbackMatches(&.{ "abcdef", "abcdefg", "xbcd", "abc" }, "abcd", true, &matches);
    try std.testing.expectEqual(@as(usize, 3), matches.items.len);
    try std.testing.expectEqual(@as(usize, 0), matches.items[0].index);
    try std.testing.expectEqual(@as(i32, -2), matches.items[0].score);
    try std.testing.expectEqual(@as(usize, 2), matches.items[1].index);
    try std.testing.expectEqual(@as(usize, 3), matches.items[2].index);
}

test "fallback ignores queries shorter than four chars" {
    var buf: [8]types.Match = undefined;
    var matches = std.ArrayList(types.Match).initBuffer(&buf);
    appendFallbackMatches(&.{ "ab", "abc", "xyz" }, "abc", true, &matches);
    try std.testing.expectEqual(@as(usize, 0), matches.items.len);
}

test "fallback compares against label words, not the whole label" {
    var buf: [8]types.Match = undefined;
    var matches = std.ArrayList(types.Match).initBuffer(&buf);
    appendFallbackMatches(&.{ "Google Chrome Dev", "Safari", "Chromium - release notes" }, "chrme", true, &matches);
    try std.testing.expectEqual(@as(usize, 1), matches.items.len);
    try std.testing.expectEqual(@as(usize, 0), matches.items[0].index);
    try std.testing.expectEqual(@as(i32, -1), matches.items[0].score);
}

test "short non-Latin words and single emoji are too short for a suggestion" {
    var buf: [8]types.Match = undefined;
    var matches = std.ArrayList(types.Match).initBuffer(&buf);
    const labels = [_][]const u8{ "нет", "дом", "בית", "\u{1F600} grin", "\u{1F389} party" };
    // three letters or one emoji, but four or more bytes; also as one word of several
    for ([_][]const u8{ "кот", "том", "בוא", "\u{1F60E}", "\u{1F41B}", "\u{1F60E} grin", "нет кот" }) |query| {
        appendFallbackMatches(&labels, query, true, &matches);
        try std.testing.expectEqual(@as(usize, 0), matches.items.len);
    }
}

test "longer non-Latin typos are still suggested" {
    var buf: [8]types.Match = undefined;
    var matches = std.ArrayList(types.Match).initBuffer(&buf);
    appendFallbackMatches(&.{ "почта", "работа" }, "работф", true, &matches);
    try std.testing.expectEqual(@as(usize, 1), matches.items.len);
    try std.testing.expectEqual(@as(usize, 1), matches.items[0].index);
}
