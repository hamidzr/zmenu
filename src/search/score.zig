const std = @import("std");
const util = @import("util.zig");

const first_char_match_bonus: i32 = 10;
const match_following_separator_bonus: i32 = 20;
const camel_case_match_bonus: i32 = 20;
const adjacent_match_bonus: i32 = 5;
const unmatched_leading_char_penalty: i32 = -5;
const max_unmatched_leading_char_penalty: i32 = -15;

pub fn sahilmScore(pattern: []const u8, candidate: []const u8) ?i32 {
    return sahilm(pattern, candidate, null);
}

/// candidate indexes the pattern matched, spelled exactly as `sahilmScore`
/// aligned it; null when it does not match (or `out` is too small)
pub fn sahilmPositions(pattern: []const u8, candidate: []const u8, out: []usize) ?[]usize {
    if (pattern.len > out.len) return null;
    _ = sahilm(pattern, candidate, out) orelse return null;
    return out[0..pattern.len];
}

fn sahilm(pattern: []const u8, candidate: []const u8, positions: ?[]usize) ?i32 {
    if (pattern.len == 0) return null;
    if (candidate.len == 0) return null;

    var pattern_index: usize = 0;
    var best_score: i32 = -1;
    var matched_index: isize = -1;
    var total_score: i32 = 0;
    var curr_adjacent_bonus: i32 = 0;
    var last: u8 = 0;
    var last_index: isize = -1;
    var last_match_index: isize = -1;
    var matched_count: usize = 0;

    var j: usize = 0;
    while (j < candidate.len) : (j += 1) {
        const candidate_char = candidate[j];

        if (pattern_index < pattern.len and util.charsEqual(candidate_char, pattern[pattern_index], true) and
            // a character counts when all of it is here; the rest of it follows directly
            if (util.continuesChar(pattern, pattern_index)) last_match_index == last_index else util.wholeCharAt(pattern, pattern_index, candidate, j) > 0)
        {
            var score: i32 = 0;
            if (j == 0) score += first_char_match_bonus;
            if (std.ascii.isLower(last) and std.ascii.isUpper(candidate_char)) {
                score += camel_case_match_bonus;
            }
            if (j != 0 and isSeparator(last)) {
                score += match_following_separator_bonus;
            }
            if (matched_count > 0) {
                const bonus = adjacentCharBonus(last_index, last_match_index, curr_adjacent_bonus);
                score +|= bonus;
                curr_adjacent_bonus +|= bonus;
            }
            if (score > best_score) {
                best_score = score;
                matched_index = @intCast(j);
            }
        }

        var nextp: u8 = 0;
        if (pattern_index + 1 < pattern.len) {
            nextp = pattern[pattern_index + 1];
        }
        var nextc: u8 = 0;
        if (j + 1 < candidate.len) {
            nextc = candidate[j + 1];
        }

        if (pattern_index < pattern.len and (util.charsEqual(nextp, nextc, true) or nextc == 0)) {
            if (matched_index > -1) {
                if (matched_count == 0) {
                    const penalty = @as(i32, @intCast(matched_index)) * unmatched_leading_char_penalty;
                    best_score += @max(penalty, max_unmatched_leading_char_penalty);
                }
                if (positions) |out| out[pattern_index] = @intCast(matched_index);
                total_score +|= best_score;
                matched_count += 1;
                last_match_index = matched_index;
                matched_index = -1;
                best_score = -1;
                pattern_index += 1;
            }
        }

        last_index = @intCast(j);
        last = candidate_char;
        if (pattern_index >= pattern.len) break;
    }

    total_score +|= @as(i32, @intCast(matched_count)) - @as(i32, @intCast(candidate.len));
    if (matched_count == pattern.len) return total_score;
    return null;
}

fn adjacentCharBonus(i: isize, last_match: isize, current_bonus: i32) i32 {
    if (last_match == i) {
        return current_bonus *| 2 +| adjacent_match_bonus;
    }
    return 0;
}

fn isSeparator(c: u8) bool {
    return switch (c) {
        '/', '-', '_', ' ', '.', '\\' => true,
        else => false,
    };
}

test "positions spell the pattern at the scored alignment" {
    var out: [32]usize = undefined;
    const hit = sahilmPositions("agda", "agenda", &out).?;
    try std.testing.expectEqual(@as(usize, 4), hit.len);
    for (hit, "agda") |index, want| try std.testing.expectEqual(want, "agenda"[index]);
    // substring and scattered patterns spell too, ascending
    for ([_][2][]const u8{ .{ "saf", "Safari" }, .{ "vsc", "Visual Studio Code" }, .{ "ggl", "Google Chrome" } }) |pair| {
        const got = sahilmPositions(pair[0], pair[1], &out) orelse continue;
        try std.testing.expectEqual(pair[0].len, got.len);
        for (got, 0..) |index, i| {
            if (i > 0) try std.testing.expect(index > got[i - 1]);
            try std.testing.expect(util.charsEqual(pair[1][index], pair[0][i], true));
        }
    }
    try std.testing.expect(sahilmPositions("zz", "agenda", &out) == null);
    try std.testing.expect(sahilmPositions("agenda", "agenda", out[0..2]) == null);
}

test "long contiguous match does not overflow" {
    const q = "abcdefghijklmnopqrstuvwxyzabcdefghijklmn";
    const s = sahilmScore(q, q) orelse return error.TestUnexpectedResult;
    try std.testing.expect(s > 0);
    const path = sahilmScore("projects/zmenu/src/m", "projects/zmenu/src/menu.zig") orelse return error.TestUnexpectedResult;
    try std.testing.expect(path > 0);
}

test "many adjacencies split by a gap do not overflow" {
    const s = sahilmScore("abcdefghijklmnopqrstuvwxyz", "abcdefghij-klmnopqrstuvwxyz") orelse return error.TestUnexpectedResult;
    try std.testing.expect(s > 0);
}
