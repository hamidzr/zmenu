const std = @import("std");
const updates = @import("app/updates.zig");

test {
    _ = @import("cli/config_file.zig");
    _ = @import("menu_id.zig");
    _ = @import("menu.zig");
    _ = @import("cli/args.zig");
    _ = @import("accept.zig");
    _ = @import("ipc.zig");
    _ = @import("cli/paths.zig");
    _ = @import("cache.zig");
    _ = @import("pid.zig");
    _ = @import("cli/parse.zig");
    _ = @import("cli/env.zig");
    _ = @import("cli/help.zig");
    _ = @import("terminal.zig");
    _ = @import("layout.zig");
    _ = @import("display.zig");
    _ = @import("row_text.zig");
    _ = @import("calc.zig");
    _ = @import("template.zig");
    _ = @import("scope.zig");
    _ = @import("mods.zig");
    _ = @import("confirm.zig");
    _ = @import("actions.zig");
    _ = @import("action_panel.zig");
    _ = @import("config.zig");
    _ = @import("build_version.zig");
    _ = @import("usage.zig");
}

// A set must become visible to the UI in one drain, never item by item.
test "set batch enters update queue atomically" {
    const allocator = std.testing.allocator;
    var queue = updates.UpdateQueue.init(allocator);
    defer queue.items.deinit(allocator);

    const first = try allocator.dupe(u8, "first");
    const second = try allocator.dupe(u8, "WhatsApp");
    const batch = [_]updates.ItemUpdate{
        .{ .kind = .set, .source = .ipc, .line = first, .batch = 1 },
        .{ .kind = .set, .source = .ipc, .line = second, .batch = 1 },
    };
    queue.pushBatchOwned(&batch);

    const drained = queue.drain();
    defer {
        for (drained) |item| allocator.free(item.line.?);
        allocator.free(drained);
    }
    try std.testing.expectEqual(@as(usize, 2), drained.len);
    try std.testing.expectEqual(@as(u64, 1), drained[0].batch);
    try std.testing.expectEqual(@as(u64, 1), drained[1].batch);
}
