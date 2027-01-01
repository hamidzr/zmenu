const std = @import("std");
pub const fold = @import("search/fold.zig");
pub const highlight = @import("search/highlight.zig");
const fuzzy = @import("search/fuzzy.zig");
const levenshtein = @import("search/levenshtein.zig");
const rank = @import("search/rank.zig");
const types = @import("search/types.zig");

test {
    _ = rank;
    _ = fold;
    _ = highlight;
    _ = fuzzy;
    _ = levenshtein;
}

pub const SearchMethod = types.SearchMethod;
pub const Options = types.Options;
pub const Match = types.Match;
pub const Doc = types.Doc;
pub const Role = types.Role;

pub fn filterIndices(
    labels: []const []const u8,
    query: []const u8,
    opts: Options,
    matches: *std.ArrayList(Match),
    out_indices: *std.ArrayList(usize),
) void {
    matches.clearRetainingCapacity();
    out_indices.clearRetainingCapacity();

    const trimmed = std.mem.trim(u8, query, " \t\r\n");
    if (trimmed.len == 0) {
        for (labels, 0..) |_, idx| {
            matches.appendAssumeCapacity(.{ .index = idx, .score = 0 });
        }
    } else {
        matchTexts(labels, trimmed, opts, matches);
    }

    for (matches.items[0..effectiveLimit(opts.limit, matches.items.len)]) |match| {
        out_indices.appendAssumeCapacity(match.index);
    }
}

/// matches of a non-blank query against one text per item, ordered by the options;
/// every method searches the trimmed query, so edge spaces (a scope rest can
/// carry one) never change the result
fn matchTexts(texts: []const []const u8, trimmed: []const u8, opts: Options, matches: *std.ArrayList(Match)) void {
    switch (opts.method) {
        .direct => fuzzy.directSearch(texts, trimmed, matches),
        .fuzzy, .default => fuzzy.fuzzyTokenSearch(texts, trimmed, matches),
        .fuzzy3 => fuzzy.fuzzySearchBrute(texts, trimmed, 2, matches),
        .fuzzy1 => fuzzy.fuzzyScoreSearch(texts, trimmed, opts.preserve_order, matches),
    }

    if (opts.preserve_order) std.mem.sort(Match, matches.items, {}, fuzzy.indexAsc);
    appendSuggestions(texts, trimmed, opts, matches);
}

fn wantsSuggestions(opts: Options, matches: *const std.ArrayList(Match)) bool {
    return opts.levenshtein_fallback and matches.items.len < 3;
}

/// Adds typo suggestions, closest first or in input order (preserve-order),
/// after the matches already found. Those keep their place whatever they
/// scored: fuzzy1 scores can be negative.
fn appendSuggestions(texts: []const []const u8, trimmed: []const u8, opts: Options, matches: *std.ArrayList(Match)) void {
    if (!wantsSuggestions(opts, matches)) return;
    const found = matches.items.len;
    levenshtein.appendFallbackMatches(texts, trimmed, opts.phrase_suggestions, matches);
    const suggestions = matches.items[found..];
    if (opts.preserve_order) {
        std.mem.sort(Match, suggestions, {}, fuzzy.indexAsc);
    } else {
        std.mem.sort(Match, suggestions, {}, fuzzy.scoreDescIndexAsc);
    }
}

/// Like `filterIndices` for items searched by label, subtitle and keywords.
/// `candidates` (ascending doc indexes) are the docs in play; `out_indices` gets
/// doc indexes. `view` is scratch space the caller has sized to the number of
/// docs. The default fuzzy method scores each token on the label first and
/// accepts a reduced score from the subtitle or keywords (`rank.docTokenScore`);
/// the other methods match one haystack of all three texts.
pub fn filterDocs(
    docs: []const Doc,
    candidates: []const usize,
    query: []const u8,
    opts: Options,
    matches: *std.ArrayList(Match),
    out_indices: *std.ArrayList(usize),
    view: *std.ArrayList([]const u8),
) void {
    matches.clearRetainingCapacity();
    out_indices.clearRetainingCapacity();

    const trimmed = std.mem.trim(u8, query, " \t\r\n");
    if (trimmed.len == 0) {
        for (candidates) |doc_index| matches.appendAssumeCapacity(.{ .index = doc_index, .score = 0 });
    } else {
        switch (opts.method) {
            .fuzzy, .default => {
                fuzzy.fuzzyDocSearch(docs, candidates, trimmed, matches);
                if (opts.preserve_order) std.mem.sort(Match, matches.items, {}, fuzzy.indexAsc);
                if (wantsSuggestions(opts, matches)) {
                    fillView(view, docs, candidates, .label);
                    appendSuggestions(view.items, trimmed, opts, matches);
                }
            },
            else => {
                fillView(view, docs, candidates, .haystack);
                matchTexts(view.items, trimmed, opts, matches);
            },
        }
        // match indexes are positions in candidates; hand back doc indexes.
        // `fuzzyDocSearch` has marked and placed its own matches already
        const marked = opts.method == .fuzzy or opts.method == .default;
        for (matches.items) |*match| {
            match.index = candidates[match.index];
            if (!marked or match.suggested) match.notice = fuzzy.isNotice(docs[match.index], trimmed);
        }
        if (!opts.preserve_order) sinkNotices(matches.items, marked);
    }

    for (matches.items[0..effectiveLimit(opts.limit, matches.items.len)]) |match| {
        out_indices.appendAssumeCapacity(match.index);
    }
}

/// Moves notices behind the other matches of their group (text the query
/// matched, then typo suggestions), keeping the order within each. With
/// `placed` the first group is in that order already.
fn sinkNotices(matches: []Match, placed: bool) void {
    var typed = matches.len;
    while (typed > 0 and matches[typed - 1].suggested) typed -= 1;
    if (!placed) noticesLast(matches[0..typed]);
    noticesLast(matches[typed..]);
}

fn noticesLast(matches: []Match) void {
    for (matches) |match| {
        if (match.notice) break;
    } else return;
    std.mem.sort(Match, matches, {}, noticeAfter);
}

fn noticeAfter(_: void, a: Match, b: Match) bool {
    return !a.notice and b.notice;
}

fn fillView(view: *std.ArrayList([]const u8), docs: []const Doc, candidates: []const usize, comptime field: enum { label, haystack }) void {
    view.clearRetainingCapacity();
    for (candidates) |doc_index| {
        view.appendAssumeCapacity(switch (field) {
            .label => docs[doc_index].label,
            .haystack => docs[doc_index].haystack,
        });
    }
}

fn effectiveLimit(limit: usize, count: usize) usize {
    if (limit == 0 or limit > count) return count;
    return limit;
}

test "direct smart-case matches only uppercase when query has uppercase" {
    const labels = [_][]const u8{ "Alpha", "bravo", "BRAVO" };
    var matches = std.ArrayList(Match).empty;
    var out = std.ArrayList(usize).empty;
    defer matches.deinit(std.testing.allocator);
    defer out.deinit(std.testing.allocator);

    try matches.ensureTotalCapacity(std.testing.allocator, labels.len);
    try out.ensureTotalCapacity(std.testing.allocator, labels.len);

    filterIndices(labels[0..], "BR", .{ .method = .direct }, &matches, &out);
    try std.testing.expectEqualSlices(usize, &[_]usize{2}, out.items);

    out.clearRetainingCapacity();
    matches.clearRetainingCapacity();
    filterIndices(labels[0..], "br", .{ .method = .direct }, &matches, &out);
    try std.testing.expectEqualSlices(usize, &[_]usize{ 1, 2 }, out.items);
}

test "every method matches a space-padded query" {
    const labels = [_][]const u8{"Safari"};
    var matches = std.ArrayList(Match).empty;
    var out = std.ArrayList(usize).empty;
    defer matches.deinit(std.testing.allocator);
    defer out.deinit(std.testing.allocator);
    try matches.ensureTotalCapacity(std.testing.allocator, labels.len);
    try out.ensureTotalCapacity(std.testing.allocator, labels.len);

    for ([_]SearchMethod{ .direct, .fuzzy, .fuzzy1, .fuzzy3, .default }) |method| {
        filterIndices(&labels, " saf ", .{ .method = method, .levenshtein_fallback = false }, &matches, &out);
        try std.testing.expectEqualSlices(usize, &[_]usize{0}, out.items);
    }
}

test "padded query matches through the doc haystack path too" {
    const docs = [_]Doc{ doc("Safari", "", ""), doc("Notes", "", "") };
    var run = try DocRun.init(docs.len);
    defer run.deinit();
    const only = [_]usize{ 0, 1 };
    for ([_]SearchMethod{ .direct, .fuzzy1, .fuzzy3 }) |method| {
        try std.testing.expectEqualSlices(usize, &.{0}, run.filter(&docs, &only, " saf ", .{ .method = method, .levenshtein_fallback = false }));
    }
}

test "fuzzy tokenized requires all tokens" {
    const labels = [_][]const u8{ "alpha bravo", "alpha", "bravo" };
    var matches = std.ArrayList(Match).empty;
    var out = std.ArrayList(usize).empty;
    defer matches.deinit(std.testing.allocator);
    defer out.deinit(std.testing.allocator);

    try matches.ensureTotalCapacity(std.testing.allocator, labels.len);
    try out.ensureTotalCapacity(std.testing.allocator, labels.len);

    filterIndices(labels[0..], "al br", .{ .method = .fuzzy }, &matches, &out);
    try std.testing.expectEqualSlices(usize, &[_]usize{0}, out.items);

    out.clearRetainingCapacity();
    matches.clearRetainingCapacity();
    filterIndices(labels[0..], "al zz", .{ .method = .fuzzy, .levenshtein_fallback = false }, &matches, &out);
    try std.testing.expectEqual(@as(usize, 0), out.items.len);
}

test "fuzzy3 orders direct matches before fuzzy" {
    const labels = [_][]const u8{ "abXc", "abc" };
    var matches = std.ArrayList(Match).empty;
    var out = std.ArrayList(usize).empty;
    defer matches.deinit(std.testing.allocator);
    defer out.deinit(std.testing.allocator);

    try matches.ensureTotalCapacity(std.testing.allocator, labels.len);
    try out.ensureTotalCapacity(std.testing.allocator, labels.len);

    filterIndices(labels[0..], "abc", .{ .method = .fuzzy3, .levenshtein_fallback = false }, &matches, &out);
    try std.testing.expectEqualSlices(usize, &[_]usize{ 1, 0 }, out.items);
}

test "limit caps results" {
    const labels = [_][]const u8{
        "item0",  "item1",  "item2",  "item3", "item4",
        "item5",  "item6",  "item7",  "item8", "item9",
        "item10", "item11", "item12",
    };
    var matches = std.ArrayList(Match).empty;
    var out = std.ArrayList(usize).empty;
    defer matches.deinit(std.testing.allocator);
    defer out.deinit(std.testing.allocator);

    try matches.ensureTotalCapacity(std.testing.allocator, labels.len);
    try out.ensureTotalCapacity(std.testing.allocator, labels.len);

    filterIndices(labels[0..], "item", .{ .method = .direct, .limit = 10 }, &matches, &out);
    try std.testing.expectEqual(@as(usize, 10), out.items.len);
    try std.testing.expectEqual(@as(usize, 0), out.items[0]);
    try std.testing.expectEqual(@as(usize, 9), out.items[9]);
}

test "levenshtein fallback returns closest matches when enabled" {
    const labels = [_][]const u8{ "abc", "abcde", "wxyzq" };
    var matches = std.ArrayList(Match).empty;
    var out = std.ArrayList(usize).empty;
    defer matches.deinit(std.testing.allocator);
    defer out.deinit(std.testing.allocator);

    try matches.ensureTotalCapacity(std.testing.allocator, labels.len);
    try out.ensureTotalCapacity(std.testing.allocator, labels.len);

    filterIndices(labels[0..], "abcd", .{ .method = .direct }, &matches, &out);
    try std.testing.expectEqual(@as(usize, 2), out.items.len);
    try std.testing.expectEqual(@as(usize, 1), out.items[0]);
    try std.testing.expectEqual(@as(usize, 0), out.items[1]);
}

test "preserve order lists real matches before suggestions, also under a result limit" {
    const labels = [_][]const u8{ "abc", "abcde", "wxyzq" };
    var matches = std.ArrayList(Match).empty;
    var out = std.ArrayList(usize).empty;
    defer matches.deinit(std.testing.allocator);
    defer out.deinit(std.testing.allocator);

    try matches.ensureTotalCapacity(std.testing.allocator, labels.len);
    try out.ensureTotalCapacity(std.testing.allocator, labels.len);

    // "abcde" contains the query, "abc" is a guess
    const methods = [_]SearchMethod{ .direct, .fuzzy, .fuzzy1, .fuzzy3, .default };
    for (methods) |method| {
        filterIndices(labels[0..], "abcd", .{ .method = method, .preserve_order = true }, &matches, &out);
        try std.testing.expectEqualSlices(usize, &[_]usize{ 1, 0 }, out.items);

        filterIndices(labels[0..], "abcd", .{ .method = method, .preserve_order = true, .limit = 1 }, &matches, &out);
        try std.testing.expectEqualSlices(usize, &[_]usize{1}, out.items);
    }
}

test "preserve order keeps input order within real matches and within suggestions" {
    // by score "report" and "raport" would come first in their groups
    const labels = [_][]const u8{ "ropart", "my report", "raport", "report" };
    const docs = [_]Doc{ doc("ropart", "", ""), doc("my report", "", ""), doc("raport", "", ""), doc("report", "", "") };
    var run = try DocRun.init(docs.len);
    defer run.deinit();
    for ([_]SearchMethod{ .direct, .fuzzy, .fuzzy1, .fuzzy3, .default }) |method| {
        const opts = Options{ .method = method, .preserve_order = true };
        try expectOrderWith(&labels, "report", opts, &.{ 1, 3, 0, 2 });
        try std.testing.expectEqualSlices(usize, &.{ 1, 3, 0, 2 }, run.filter(&docs, &all_four, "report", opts));
    }
}

test "preserve order applies to ranked matches without fallback" {
    const labels = [_][]const u8{ "abXc", "abc" };
    var matches = std.ArrayList(Match).empty;
    var out = std.ArrayList(usize).empty;
    defer matches.deinit(std.testing.allocator);
    defer out.deinit(std.testing.allocator);

    try matches.ensureTotalCapacity(std.testing.allocator, labels.len);
    try out.ensureTotalCapacity(std.testing.allocator, labels.len);

    const methods = [_]SearchMethod{ .fuzzy, .fuzzy1, .fuzzy3, .default };
    for (methods) |method| {
        filterIndices(labels[0..], "abc", .{ .method = method, .preserve_order = true, .levenshtein_fallback = false }, &matches, &out);
        try std.testing.expectEqualSlices(usize, &[_]usize{ 0, 1 }, out.items);
    }
}

test "fuzzy matches agenda after direct hit for anda" {
    const labels = [_][]const u8{ "agenda", "anda" };
    var matches = std.ArrayList(Match).empty;
    var out = std.ArrayList(usize).empty;
    defer matches.deinit(std.testing.allocator);
    defer out.deinit(std.testing.allocator);

    try matches.ensureTotalCapacity(std.testing.allocator, labels.len);
    try out.ensureTotalCapacity(std.testing.allocator, labels.len);

    filterIndices(labels[0..], "anda", .{ .method = .fuzzy }, &matches, &out);
    try std.testing.expectEqualSlices(usize, &[_]usize{ 1, 0 }, out.items);
}

test "today query returns only lock screen and today note" {
    const labels = [_][]const u8{
        "[OS] Lock Screen - put the display to sleep immediately",
        "Edit: ~/notes/today.md",
        "Edit: ~/notes/agenda.md",
        "Open: ~/notes/week.md",
    };

    var matches = std.ArrayList(Match).empty;
    var out = std.ArrayList(usize).empty;
    defer matches.deinit(std.testing.allocator);
    defer out.deinit(std.testing.allocator);

    try matches.ensureTotalCapacity(std.testing.allocator, labels.len);
    try out.ensureTotalCapacity(std.testing.allocator, labels.len);

    filterIndices(labels[0..], "today", .{ .method = .fuzzy, .levenshtein_fallback = true }, &matches, &out);
    try std.testing.expectEqualSlices(usize, &[_]usize{ 1, 0 }, out.items);
}

test "fuzzy ranks direct substring above subsequence match" {
    const labels = [_][]const u8{
        // matches "today" via subsequence (to + d + a + y), but not as a verbatim substring
        "to d a y",
        // matches "today" as a direct substring
        "today.md",
    };

    var matches = std.ArrayList(Match).empty;
    var out = std.ArrayList(usize).empty;
    defer matches.deinit(std.testing.allocator);
    defer out.deinit(std.testing.allocator);

    try matches.ensureTotalCapacity(std.testing.allocator, labels.len);
    try out.ensureTotalCapacity(std.testing.allocator, labels.len);

    filterIndices(labels[0..], "today", .{ .method = .fuzzy, .levenshtein_fallback = true }, &matches, &out);
    try std.testing.expectEqualSlices(usize, &[_]usize{ 1, 0 }, out.items);
}

fn expectOrder(labels: []const []const u8, query: []const u8, expected: []const usize) !void {
    var matches = std.ArrayList(Match).empty;
    var out = std.ArrayList(usize).empty;
    defer matches.deinit(std.testing.allocator);
    defer out.deinit(std.testing.allocator);
    try matches.ensureTotalCapacity(std.testing.allocator, labels.len);
    try out.ensureTotalCapacity(std.testing.allocator, labels.len);

    filterIndices(labels, query, .{ .method = .fuzzy, .levenshtein_fallback = false }, &matches, &out);
    try std.testing.expectEqualSlices(usize, expected, out.items);
}

test "fuzzy ranks acronym vsc first" {
    const labels = [_][]const u8{ "Preview scratch", "Visual Studio Code", "Vivaldi", "Discover screencast" };
    try expectOrder(&labels, "vsc", &.{ 1, 0, 3 });
}

test "fuzzy ranks label prefix above later word start" {
    const labels = [_][]const u8{ "Dash - safari docs", "Safari", "Unsafe mode" };
    try expectOrder(&labels, "saf", &.{ 1, 0, 2 });
}

test "fuzzy multi-token scores sum across tokens" {
    const labels = [_][]const u8{
        "xchrome xdev",
        "Notes: chromium dev notes",
        "Google Chrome",
        "Chrome Canary - dev tools",
    };
    // prefix + word start > two word starts > two mid-word hits; Google Chrome lacks "dev"
    try expectOrder(&labels, "chr dev", &.{ 3, 1, 0 });
}

test "fuzzy ties keep input order" {
    const labels = [_][]const u8{ "Zebra app", "Alpha app", "Mango app" };
    try expectOrder(&labels, "app", &.{ 0, 1, 2 });
}

test "fuzzy empty query keeps input order" {
    const labels = [_][]const u8{ "c", "a", "b" };
    try expectOrder(&labels, "  ", &.{ 0, 1, 2 });
}

test "fuzzy substring beats scattered subsequence regardless of order" {
    const labels = [_][]const u8{ "to d a y", "today.md" };
    try expectOrder(&labels, "today", &.{ 1, 0 });
}

test "levenshtein fallback stays quiet for short queries" {
    const labels = [_][]const u8{ "ab", "abc", "xyz", "q" };
    var matches = std.ArrayList(Match).empty;
    var out = std.ArrayList(usize).empty;
    defer matches.deinit(std.testing.allocator);
    defer out.deinit(std.testing.allocator);
    try matches.ensureTotalCapacity(std.testing.allocator, labels.len);
    try out.ensureTotalCapacity(std.testing.allocator, labels.len);

    filterIndices(labels[0..], "zz", .{ .method = .fuzzy }, &matches, &out);
    try std.testing.expectEqual(@as(usize, 0), out.items.len);
}

fn doc(comptime label: []const u8, comptime subtitle: []const u8, comptime keywords: []const u8) Doc {
    return .{ .label = label, .subtitle = subtitle, .keywords = keywords, .haystack = label ++ "  " ++ subtitle ++ " " ++ keywords };
}

const DocRun = struct {
    matches: std.ArrayList(Match) = .empty,
    out: std.ArrayList(usize) = .empty,
    view: std.ArrayList([]const u8) = .empty,

    fn init(count: usize) !DocRun {
        var run = DocRun{};
        try run.matches.ensureTotalCapacity(std.testing.allocator, count);
        try run.out.ensureTotalCapacity(std.testing.allocator, count);
        try run.view.ensureTotalCapacity(std.testing.allocator, count);
        return run;
    }

    fn deinit(self: *DocRun) void {
        self.matches.deinit(std.testing.allocator);
        self.out.deinit(std.testing.allocator);
        self.view.deinit(std.testing.allocator);
    }

    fn filter(self: *DocRun, docs: []const Doc, candidates: []const usize, query: []const u8, opts: Options) []const usize {
        filterDocs(docs, candidates, query, opts, &self.matches, &self.out, &self.view);
        return self.out.items;
    }
};

const all_four = [_]usize{ 0, 1, 2, 3 };

test "subtitle and keywords are searched" {
    const docs = [_]Doc{
        doc("Inbox - Gmail", "Safari", ""),
        doc("Notes", "", "scratchpad memo"),
        doc("Terminal", "iTerm", ""),
        doc("Calendar", "", ""),
    };
    var run = try DocRun.init(docs.len);
    defer run.deinit();
    const opts = Options{ .levenshtein_fallback = false };
    try std.testing.expectEqualSlices(usize, &.{0}, run.filter(&docs, &all_four, "safari", opts));
    try std.testing.expectEqualSlices(usize, &.{1}, run.filter(&docs, &all_four, "memo", opts));
    try std.testing.expectEqualSlices(usize, &.{2}, run.filter(&docs, &all_four, "iterm", opts));
    // every token must hit some field, not necessarily the same one
    try std.testing.expectEqualSlices(usize, &.{0}, run.filter(&docs, &all_four, "inbox safari", opts));
    try std.testing.expectEqual(@as(usize, 0), run.filter(&docs, &all_four, "inbox iterm", opts).len);
}

test "label matches rank above subtitle and keywords matches" {
    const docs = [_]Doc{
        doc("Inbox - Gmail", "Safari", ""),
        doc("Docs", "", "safari browser"),
        doc("Safari", "", ""),
        doc("Safari Technology Preview", "", ""),
    };
    var run = try DocRun.init(docs.len);
    defer run.deinit();
    // app first, longer label next, then subtitle hit, then keywords hit
    try std.testing.expectEqualSlices(usize, &.{ 2, 3, 0, 1 }, run.filter(&docs, &all_four, "safari", .{ .levenshtein_fallback = false }));
}

test "candidates restrict the search and the output holds doc indexes" {
    const docs = [_]Doc{ doc("alpha", "", ""), doc("alpine", "", ""), doc("alps", "", ""), doc("beta", "", "") };
    var run = try DocRun.init(docs.len);
    defer run.deinit();
    const only = [_]usize{ 1, 3 };
    try std.testing.expectEqualSlices(usize, &.{1}, run.filter(&docs, &only, "al", .{}));
    // blank query lists every candidate in order, and the limit applies
    try std.testing.expectEqualSlices(usize, &.{ 1, 3 }, run.filter(&docs, &only, "  ", .{}));
    try std.testing.expectEqualSlices(usize, &.{1}, run.filter(&docs, &only, "", .{ .limit = 1 }));
    try std.testing.expectEqual(@as(usize, 0), run.filter(&docs, &.{}, "al", .{}).len);
}

test "levenshtein fallback uses labels of the candidates only" {
    const docs = [_]Doc{ doc("Google Chrome", "", ""), doc("Chrome helper", "", ""), doc("Other", "", "") };
    var run = try DocRun.init(docs.len);
    defer run.deinit();
    const only = [_]usize{ 1, 2 };
    try std.testing.expectEqualSlices(usize, &.{1}, run.filter(&docs, &only, "chrme", .{}));
    try std.testing.expectEqualSlices(usize, &.{ 0, 1 }, run.filter(&docs, &.{ 0, 1, 2 }, "chrme", .{ .preserve_order = true }));
}

test "preserve order keeps candidate order for doc matches" {
    const docs = [_]Doc{ doc("xx app", "", ""), doc("app", "", ""), doc("my app", "", "") };
    var run = try DocRun.init(docs.len);
    defer run.deinit();
    try std.testing.expectEqualSlices(usize, &.{ 0, 1, 2 }, run.filter(&docs, &.{ 0, 1, 2 }, "app", .{ .preserve_order = true }));
}

test "non-default methods match the haystack" {
    const docs = [_]Doc{ doc("Inbox", "Safari", ""), doc("Notes", "", "memo"), doc("Other", "", "") };
    var run = try DocRun.init(docs.len);
    defer run.deinit();
    const methods = [_]SearchMethod{ .direct, .fuzzy1, .fuzzy3 };
    for (methods) |method| {
        const opts = Options{ .method = method, .levenshtein_fallback = false };
        try std.testing.expectEqualSlices(usize, &.{0}, run.filter(&docs, &.{ 0, 1, 2 }, "safari", opts));
        try std.testing.expectEqualSlices(usize, &.{1}, run.filter(&docs, &.{ 0, 1, 2 }, "memo", opts));
    }
}

fn shuffledMatches(allocator: std.mem.Allocator, n: usize) ![]Match {
    var prng = std.Random.DefaultPrng.init(42);
    const random = prng.random();
    const items = try allocator.alloc(Match, n);
    for (items, 0..) |*item, i| item.* = .{ .index = i, .score = random.intRangeAtMost(i32, 0, 2) };
    random.shuffle(Match, items);
    return items;
}

test "mem.sort gives the same order as the old insertion sort" {
    const a = try shuffledMatches(std.testing.allocator, 5000);
    defer std.testing.allocator.free(a);
    const b = try std.testing.allocator.dupe(Match, a);
    defer std.testing.allocator.free(b);
    std.sort.insertion(Match, a, {}, fuzzy.scoreDescIndexAsc);
    std.mem.sort(Match, b, {}, fuzzy.scoreDescIndexAsc);
    try std.testing.expectEqualSlices(Match, a, b);
    std.sort.insertion(Match, a, {}, fuzzy.indexAsc);
    std.mem.sort(Match, b, {}, fuzzy.indexAsc);
    try std.testing.expectEqualSlices(Match, a, b);
}

test "equal labels keep input order for every method" {
    var labels: [45][]const u8 = undefined;
    for (&labels, 0..) |*l, i| l.* = if (i % 9 == 0) "app" else if (i % 3 == 0) "my app thing" else "application";
    for ([_]SearchMethod{ .fuzzy, .fuzzy1, .fuzzy3 }) |method| {
        for ([_]bool{ false, true }) |preserve| {
            var matches = std.ArrayList(Match).empty;
            var out = std.ArrayList(usize).empty;
            defer matches.deinit(std.testing.allocator);
            defer out.deinit(std.testing.allocator);
            try matches.ensureTotalCapacity(std.testing.allocator, labels.len * 2);
            try out.ensureTotalCapacity(std.testing.allocator, labels.len * 2);
            filterIndices(&labels, "app", .{ .method = method, .preserve_order = preserve, .levenshtein_fallback = false }, &matches, &out);
            var prev_score: i32 = std.math.maxInt(i32);
            var prev_index: usize = 0;
            for (matches.items, 0..) |m, n| {
                if (preserve) {
                    if (n > 0) try std.testing.expect(m.index > prev_index);
                } else if (n > 0 and m.score == prev_score) {
                    try std.testing.expect(m.index > prev_index);
                } else if (n > 0) {
                    try std.testing.expect(m.score < prev_score);
                }
                prev_score = m.score;
                prev_index = m.index;
            }
        }
    }
}

test "levenshtein fallback adds no duplicate indexes" {
    const labels = [_][]const u8{ "item", "itme", "plain", "item" };
    var matches = std.ArrayList(Match).empty;
    var out = std.ArrayList(usize).empty;
    defer matches.deinit(std.testing.allocator);
    defer out.deinit(std.testing.allocator);
    try matches.ensureTotalCapacity(std.testing.allocator, labels.len);
    try out.ensureTotalCapacity(std.testing.allocator, labels.len);
    filterIndices(&labels, "itme", .{}, &matches, &out);
    // index 1 is the primary hit, 0 and 3 only match through the fallback
    try std.testing.expectEqual(@as(usize, 3), out.items.len);
    try std.testing.expectEqual(@as(usize, 1), out.items[0]);
    for (out.items, 0..) |a, i| for (out.items[i + 1 ..]) |b| try std.testing.expect(a != b);
}

/// labels in the order `query` lists them
fn expectOrderWith(labels: []const []const u8, query: []const u8, opts: Options, expected: []const usize) !void {
    var matches = std.ArrayList(Match).empty;
    var out = std.ArrayList(usize).empty;
    defer matches.deinit(std.testing.allocator);
    defer out.deinit(std.testing.allocator);
    try matches.ensureTotalCapacity(std.testing.allocator, labels.len);
    try out.ensureTotalCapacity(std.testing.allocator, labels.len);
    filterIndices(labels, query, opts, &matches, &out);
    try std.testing.expectEqualSlices(usize, expected, out.items);
}

test "typo suggestions rank below real matches in every method" {
    // fuzzy1 takes the label length off the score, so a long label's real match
    // scores below the -1 of a one-typo suggestion
    const labels = [_][]const u8{ "raport", "a long folder name kept for the quarterly planning report archive" };
    for ([_]SearchMethod{ .direct, .fuzzy, .fuzzy1, .fuzzy3, .default }) |method| {
        try expectOrderWith(&labels, "report", .{ .method = method }, &.{ 1, 0 });
    }
}

test "a typo in one word of a longer query still gets suggestions" {
    const labels = [_][]const u8{ "Google Chrome", "Google Drive", "Chromium" };
    // swapped letters, so no fuzzy match either
    try expectOrderWith(&labels, "chorme", .{}, &.{0});
    try expectOrderWith(&labels, "google chorme", .{}, &.{0});
    try expectOrderWith(&labels, "chorme goo", .{}, &.{0});
    try expectOrderWith(&labels, "Google chorme", .{}, &.{0});
    // numbers are not typos of each other, nor are scattered fragments
    try expectOrderWith(&.{"issue 1234 crash"}, "issue 1239", .{}, &.{});
    try expectOrderWith(&.{ "Report 12024", "Report 2024" }, "reprot 2024", .{}, &.{1});
    try expectOrderWith(&.{"Item 1"}, "item 2", .{}, &.{});
    try expectOrderWith(&.{"tobacco beet"}, "to be", .{ .method = .direct }, &.{});
    // the other words have to be there as typed
    try expectOrderWith(&labels, "chorme xyz", .{}, &.{});
}

test "a character matches only as a whole in every method" {
    const party = "\u{1F600} \u{1F389} party";
    const doll = "\u{1F618} \u{1F38E}";
    const korean = "\u{B098} \u{AC01}";
    const cases = [_]struct { query: []const u8, labels: []const []const u8, expected: []const usize }{
        .{ .query = "\u{1F60E}", .labels = &.{ party, doll }, .expected = &.{} },
        .{ .query = "\u{1F60E}", .labels = &.{ party, "\u{1F60E} cool", doll }, .expected = &.{1} },
        .{ .query = "\u{1F600}", .labels = &.{ party, doll }, .expected = &.{0} },
        // the first byte of one letter and the second of another
        .{ .query = "\u{43A}\u{43E}\u{440}", .labels = &.{ "\u{43A}\u{43E}\u{441} \u{2014}", "x \u{43A}\u{43E}\u{440}" }, .expected = &.{1} },
        .{ .query = "a\u{440}", .labels = &.{ "a\u{441} \u{2014}", "a\u{440}" }, .expected = &.{1} },
        .{ .query = "\u{B081}", .labels = &.{ korean, "\u{B081}" }, .expected = &.{1} },
        // bytes of a character apart in text that is not valid UTF-8
        .{ .query = "\u{1F60E}", .labels = &.{ "\xF0 \x9F \x98 \x8E", "\xF0\x9F\x98 \x8E", "\xF0\x9F\x98", "\xFF \u{1F60E}" }, .expected = &.{3} },
        // a flag, a skin tone and a family are one emoji of several code points
        .{ .query = "\u{1F1FA}\u{1F1F8}", .labels = &.{ "\u{1F1FA}\u{1F1E6} \u{1F1F7}\u{1F1F8}", "x \u{1F1FA}\u{1F1F8}" }, .expected = &.{1} },
        .{ .query = "\u{1F44D}\u{1F3FD}", .labels = &.{ "\u{1F44D} \u{1F44B}\u{1F3FD}", "x \u{1F44D}\u{1F3FD}" }, .expected = &.{1} },
        .{ .query = "\u{1F468}\u{200D}\u{1F467}", .labels = &.{ "\u{1F468}\u{200D}\u{1F4BB} \u{1F467}", "x \u{1F468}\u{200D}\u{1F467}" }, .expected = &.{1} },
        .{ .query = "1\u{FE0F}\u{20E3}", .labels = &.{ "1\u{FE0F} 2\u{FE0F}\u{20E3}", "x 1\u{FE0F}\u{20E3}" }, .expected = &.{1} },
    };
    for ([_]SearchMethod{ .direct, .fuzzy, .fuzzy1, .fuzzy3, .default }) |method| {
        for (cases) |case| {
            errdefer std.debug.print("{t}: {s}\n", .{ method, case.query });
            // suggestions off: a family emoji is long enough for one
            const opts = Options{ .method = method, .levenshtein_fallback = false };
            try expectOrderWith(case.labels, case.query, opts, case.expected);
        }
    }
}

test "whole characters still match loosely, in order and with gaps" {
    // letters apart; emoji apart; an emoji without its skin tone; Latin around emoji
    const cases = [_][2][]const u8{
        .{ "\u{43A}\u{43E}\u{442}", "\u{43A}\u{440}\u{43E}\u{43B}\u{442}" },
        .{ "\u{D55C}\u{AE00}", "\u{D55C} \u{AE08} \u{AE00}" },
        .{ "\u{1F600}\u{1F389}", "\u{1F600} \u{1F60E} \u{1F389}" },
        .{ "\u{1F44D}", "ok \u{1F44D}\u{1F3FD}" },
        .{ "pa\u{1F389}y", "pa \u{1F38E} \u{1F389} x y" },
        .{ "\u{1F600}y", "\xF0\x9F \u{1F600} x\xFFy" },
    };
    // the default method wants the second character next to the first or at a word
    // start, and a lookalike there does not count
    try expectOrderWith(&.{"a \u{1F600} x\u{1F60E}"}, "a\u{1F60E}", .{}, &.{});
    for ([_]SearchMethod{ .fuzzy, .fuzzy1, .fuzzy3, .default }) |method| {
        for (cases) |case| {
            errdefer std.debug.print("{t}: {s}\n", .{ method, case[0] });
            try expectOrderWith(&.{case[1]}, case[0], .{ .method = method, .levenshtein_fallback = false }, &.{0});
        }
    }
}
