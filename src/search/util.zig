const std = @import("std");

pub fn hasUpperAscii(text: []const u8) bool {
    for (text) |c| {
        if (std.ascii.isUpper(c)) return true;
    }
    return false;
}

pub fn charsEqual(a: u8, b: u8, ignore_case: bool) bool {
    if (!ignore_case) return a == b;
    return std.ascii.toLower(a) == std.ascii.toLower(b);
}

pub fn containsInsensitive(haystack: []const u8, needle: []const u8) bool {
    if (needle.len > haystack.len) return false;
    for (0..haystack.len - needle.len + 1) |i| {
        if (std.ascii.eqlIgnoreCase(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

/// Whether the byte at `i` belongs to the same character as the one before it:
/// the rest of a UTF-8 sequence, or a further code point of one emoji (variation
/// selector, keycap, skin tone, tag, joined part, second half of a flag).
pub fn continuesChar(text: []const u8, i: usize) bool {
    if (i == 0 or text[i] < 0x80) return false;
    if (text[i] & 0xC0 == 0x80) return true;
    const rest = text[i..];
    for ([_][]const u8{ "\u{FE0F}", "\u{20E3}", "\u{200D}" }) |mark| {
        if (std.mem.startsWith(u8, rest, mark)) return true;
    }
    if (std.mem.endsWith(u8, text[0..i], "\u{200D}")) return true;
    if (rest.len < 4) return false;
    if (std.mem.startsWith(u8, rest, "\xF0\x9F\x8F")) return rest[3] >= 0xBB; // U+1F3FB..1F3FF
    if (std.mem.startsWith(u8, rest, "\xF3\xA0")) return true; // U+E0020..E007F
    // flags are pairs of regional indicators
    var start = i;
    while (isRegionalIndicator(text[start..]) and start >= 4 and isRegionalIndicator(text[start - 4 ..])) start -= 4;
    return (i - start) % 8 == 4;
}

/// U+1F1E6..1F1FF
fn isRegionalIndicator(text: []const u8) bool {
    return text.len >= 4 and std.mem.startsWith(u8, text, "\xF0\x9F\x87") and text[3] >= 0xA6;
}

/// Bytes of the query character starting at `qi` when the whole of it is at
/// `text[ti..]` (ignoring ASCII case), else 0. The loose matchers go by these,
/// so bytes of one character never match parts of several others.
pub fn wholeCharAt(query: []const u8, qi: usize, text: []const u8, ti: usize) usize {
    if (!charsEqual(query[qi], text[ti], true)) return 0;
    var len: usize = 1;
    while (qi + len < query.len and continuesChar(query, qi + len)) : (len += 1) {
        if (ti + len >= text.len or query[qi + len] != text[ti + len]) return 0;
    }
    return len;
}

test wholeCharAt {
    try std.testing.expectEqual(@as(usize, 1), wholeCharAt("ab", 0, "xAb", 1));
    try std.testing.expectEqual(@as(usize, 0), wholeCharAt("ab", 0, "xAb", 0));
    try std.testing.expectEqual(@as(usize, 4), wholeCharAt("\u{1F600}a", 0, "\u{1F600}", 0));
    try std.testing.expectEqual(@as(usize, 0), wholeCharAt("\u{1F600}", 0, "\u{1F60E}", 0));
    try std.testing.expectEqual(@as(usize, 0), wholeCharAt("\u{1F600}", 0, "\xF0\x9F\x98", 0));
    // two flags are two characters, also after a letter
    const flags = "a\u{1F1FA}\u{1F1F8}\u{1F1E9}\u{1F1EA}";
    try std.testing.expectEqual(@as(usize, 8), wholeCharAt(flags, 1, flags, 1));
    try std.testing.expectEqual(@as(usize, 8), wholeCharAt(flags, 9, flags, 9));
    // skin tone, and a family of three
    try std.testing.expectEqual(@as(usize, 8), wholeCharAt("\u{1F44D}\u{1F3FD}\u{1F44D}", 0, "\u{1F44D}\u{1F3FD}", 0));
    const family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}";
    try std.testing.expectEqual(family.len, wholeCharAt(family ++ "x", 0, family, 0));
}

test containsInsensitive {
    try std.testing.expect(containsInsensitive("Hello World", "WORLD"));
    try std.testing.expect(containsInsensitive("abc", ""));
    try std.testing.expect(containsInsensitive("", ""));
    try std.testing.expect(!containsInsensitive("ab", "abc"));
    try std.testing.expect(!containsInsensitive("Hello", "hellp"));
}
