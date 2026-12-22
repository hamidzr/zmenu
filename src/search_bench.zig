//! filters 200k labels for the slow-path repros and exits 1 if any takes over 250 ms.
//! run with `just search-bench` (ReleaseFast); Debug timings are not meaningful.
const std = @import("std");
const search = @import("search.zig");
const time_compat = @import("time_compat.zig");

const count = 200_000;
const budget_ms: f64 = 250;

const Case = struct {
    name: []const u8,
    query: []const u8,
    options: search.Options,
    prefix: []const u8,
};

pub fn main() !void {
    const allocator = std.heap.page_allocator;
    var failed = false;
    const cases = [_]Case{
        .{ .name = "fuzzy preserve-order, 'seq' labels", .query = "1", .options = .{ .preserve_order = true }, .prefix = "" },
        .{ .name = "fuzzy plain", .query = "1", .options = .{}, .prefix = "" },
        .{ .name = "fuzzy1, 'seq' labels", .query = "1", .options = .{ .method = .fuzzy1 }, .prefix = "" },
        .{ .name = "levenshtein fallback, all labels near", .query = "itme", .options = .{}, .prefix = "item " },
        .{ .name = "levenshtein fallback, two words", .query = "quarterly itme", .options = .{}, .prefix = "a quarterly planning folder item " },
        .{ .name = "fuzzy3, long labels", .query = "zzzzzzzz", .options = .{ .method = .fuzzy3 }, .prefix = "zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz" },
    };

    for (cases) |case| {
        const labels = try allocator.alloc([]const u8, count);
        defer allocator.free(labels);
        for (labels, 0..) |*label, i| label.* = try std.fmt.allocPrint(allocator, "{s}{d}", .{ case.prefix, i + 1 });
        defer for (labels) |label| allocator.free(label);

        var matches = try std.ArrayList(search.Match).initCapacity(allocator, count);
        defer matches.deinit(allocator);
        var out = try std.ArrayList(usize).initCapacity(allocator, count);
        defer out.deinit(allocator);

        const start = time_compat.monotonicNs();
        search.filterIndices(labels, case.query, case.options, &matches, &out);
        const ms = @as(f64, @floatFromInt(time_compat.monotonicNs() - start)) / 1_000_000.0;
        const ok = ms <= budget_ms;
        if (!ok) failed = true;
        std.debug.print("{s}: {d} results in {d:.1} ms {s}\n", .{ case.name, out.items.len, ms, if (ok) "ok" else "OVER BUDGET" });
    }
    if (failed) std.process.exit(1);
}
