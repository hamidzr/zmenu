const std = @import("std");
const appconfig = @import("../config.zig");
const ipc = @import("../ipc.zig");
const io_compat = @import("../io_compat.zig");
const menu = @import("../menu.zig");
const test_env = @import("../test_env.zig");

const ipc_max_payload: usize = 1024 * 1024;
const stdin_max_line_bytes: usize = 64 * 1024;

pub const UpdateKind = enum {
    append,
    prepend,
    set,
    stream_closed,
    /// line is a `Meta` JSON object: the loading flag and, when sent, the scope list
    meta,
};

/// per-message state riding along with the items; `scopes` null keeps the old list
pub const Meta = struct {
    loading: bool = false,
    scopes: ?[]const ipc.Scope = null,
};

pub const UpdateSource = enum {
    stdin,
    ipc,
};

pub const ItemUpdate = struct {
    kind: UpdateKind,
    source: UpdateSource,
    line: ?[]const u8,
    batch: u64,
};

pub const WakeFn = *const fn (ctx: ?*anyopaque) void;

pub const UpdateQueue = struct {
    allocator: std.mem.Allocator,
    mutex: std.Io.Mutex = .init,
    items: std.ArrayList(ItemUpdate),
    next_batch: u64,
    /// called from the pushing thread when the consumer should drain; at most
    /// one call is outstanding until the next drain
    wake_fn: ?WakeFn = null,
    wake_ctx: ?*anyopaque = null,
    wake_pending: std.atomic.Value(bool) = .init(false),

    pub fn init(allocator: std.mem.Allocator) UpdateQueue {
        return .{
            .allocator = allocator,
            .items = std.ArrayList(ItemUpdate).empty,
            .next_batch = 1,
        };
    }

    /// install before the first push; wake() requests a drain of anything queued earlier
    pub fn setWake(self: *UpdateQueue, wake_fn: WakeFn, ctx: ?*anyopaque) void {
        self.wake_fn = wake_fn;
        self.wake_ctx = ctx;
        self.wake();
    }

    pub fn wake(self: *UpdateQueue) void {
        const wake_fn = self.wake_fn orelse return;
        if (self.wake_pending.swap(true, .acq_rel)) return;
        wake_fn(self.wake_ctx);
    }

    pub fn pushOwned(self: *UpdateQueue, kind: UpdateKind, source: UpdateSource, line: []const u8, batch: u64) void {
        self.push(kind, source, line, batch);
    }

    pub fn pushBatchOwned(self: *UpdateQueue, batch: []const ItemUpdate) void {
        if (batch.len == 0) return;
        {
            self.mutex.lockUncancelable(io_compat.globalIo());
            defer self.mutex.unlock(io_compat.globalIo());
            self.items.appendSlice(self.allocator, batch) catch freeLines(self.allocator, batch);
        }
        self.wake();
    }

    pub fn pushSignal(self: *UpdateQueue, kind: UpdateKind, source: UpdateSource, batch: u64) void {
        self.push(kind, source, null, batch);
    }

    fn push(self: *UpdateQueue, kind: UpdateKind, source: UpdateSource, line: ?[]const u8, batch: u64) void {
        {
            self.mutex.lockUncancelable(io_compat.globalIo());
            defer self.mutex.unlock(io_compat.globalIo());
            self.items.append(self.allocator, .{ .kind = kind, .source = source, .line = line, .batch = batch }) catch {
                if (line) |owned_line| {
                    self.allocator.free(owned_line);
                }
            };
        }
        self.wake();
    }

    pub fn nextBatchId(self: *UpdateQueue) u64 {
        self.mutex.lockUncancelable(io_compat.globalIo());
        defer self.mutex.unlock(io_compat.globalIo());
        const batch = self.next_batch;
        self.next_batch += 1;
        return batch;
    }

    pub fn reset(self: *UpdateQueue) void {
        self.mutex.lockUncancelable(io_compat.globalIo());
        defer self.mutex.unlock(io_compat.globalIo());
        freeLines(self.allocator, self.items.items);
        self.items.clearRetainingCapacity();
        self.next_batch = 1;
    }

    pub fn drain(self: *UpdateQueue) []const ItemUpdate {
        self.mutex.lockUncancelable(io_compat.globalIo());
        defer self.mutex.unlock(io_compat.globalIo());
        // cleared under the lock: a push after this point wakes us again
        self.wake_pending.store(false, .release);
        if (self.items.items.len == 0) {
            return &[_]ItemUpdate{};
        }
        const out = self.allocator.alloc(ItemUpdate, self.items.items.len) catch {
            freeLines(self.allocator, self.items.items);
            self.items.clearRetainingCapacity();
            return &[_]ItemUpdate{};
        };
        @memcpy(out, self.items.items);
        self.items.clearRetainingCapacity();
        return out;
    }
};

fn freeLines(allocator: std.mem.Allocator, batch: []const ItemUpdate) void {
    for (batch) |update| {
        if (update.line) |line| allocator.free(line);
    }
}

/// what one drain changed, beyond the model's items
pub const Drained = struct {
    /// a set, append or prepend reached the model
    items_changed: bool = false,
    stream_closed: bool = false,
    /// last message wins for loading; scopes stay until a message sends a list
    meta: ?Meta = null,
};

fn parseUpdateItem(allocator: std.mem.Allocator, update: ItemUpdate) ?menu.MenuItem {
    const line = update.line orelse return null;
    return switch (update.source) {
        .stdin => menu.parseItem(allocator, line, 0) catch null,
        .ipc => menuItemFromIpc(allocator, line),
    };
}

/// Applies drained queue entries to `model`. Item contents are allocated from
/// `allocator` (an arena in the GUI, which never frees), meta from `meta_arena`;
/// the model's own arrays and the run list use `model.allocator`, which must be
/// a freeing allocator or every streamed append leaks a copy of them. Every line
/// is freed with `queue_allocator`.
pub fn applyDrained(
    model: *menu.Model,
    allocator: std.mem.Allocator,
    queue_allocator: std.mem.Allocator,
    meta_arena: std.mem.Allocator,
    drained: []const ItemUpdate,
) !Drained {
    defer freeLines(queue_allocator, drained);
    var result: Drained = .{};

    for (drained) |update| {
        switch (update.kind) {
            .stream_closed => result.stream_closed = true,
            .meta => if (update.line) |line| {
                if (parseMeta(meta_arena, line)) |parsed| {
                    const scopes = parsed.scopes orelse if (result.meta) |previous| previous.scopes else null;
                    result.meta = .{ .loading = parsed.loading, .scopes = scopes };
                }
            },
            .set, .append, .prepend => {},
        }
    }

    // everything queued before the newest set is replaced by it
    var first: usize = 0;
    var index = drained.len;
    while (index > 0) {
        index -= 1;
        if (drained[index].kind != .set) continue;
        first = index;
        while (first > 0 and drained[first - 1].kind == .set and drained[first - 1].batch == drained[index].batch) first -= 1;
        break;
    }

    // one run per message, applied in queue order; consecutive appends share a run
    var run = std.ArrayList(menu.MenuItem).empty;
    defer run.deinit(model.allocator);
    var run_kind: ?UpdateKind = null;
    var run_batch: u64 = 0;
    for (drained[first..]) |update| {
        switch (update.kind) {
            .meta, .stream_closed => continue,
            .set, .append, .prepend => {},
        }
        const same_run = run_kind == update.kind and (update.kind == .append or run_batch == update.batch);
        if (!same_run) {
            if (run_kind) |kind| try applyRun(model, kind, run.items);
            run.clearRetainingCapacity();
            run_kind = update.kind;
            run_batch = update.batch;
            result.items_changed = true;
        }
        const item = parseUpdateItem(allocator, update) orelse continue;
        try run.append(model.allocator, item);
    }
    if (run_kind) |kind| try applyRun(model, kind, run.items);
    return result;
}

fn applyRun(model: *menu.Model, kind: UpdateKind, items: []const menu.MenuItem) !void {
    const allocator = model.allocator;
    switch (kind) {
        .set => try model.setItems(allocator, items),
        .prepend => try model.prependItems(allocator, items),
        .append => try model.appendItems(allocator, items),
        .stream_closed, .meta => unreachable,
    }
}

pub const QueueState = struct {
    queue: ?*UpdateQueue,
    ipc_path: ?[]const u8,

    pub fn deinit(self: QueueState) void {
        if (self.queue) |queue| {
            queue.reset();
            std.heap.c_allocator.destroy(queue);
        }
        if (self.ipc_path) |path| {
            io_compat.deleteFileAbsolute(path) catch {};
        }
    }
};

pub fn startUpdateQueue(config: appconfig.Config) !QueueState {
    if (!config.follow_stdin and !config.ipc_only) {
        return .{ .queue = null, .ipc_path = null };
    }

    const queue = try std.heap.c_allocator.create(UpdateQueue);
    queue.* = UpdateQueue.init(std.heap.c_allocator);

    const ipc_path = startIpcServer(queue, config.menu_id) catch |err| {
        std.heap.c_allocator.destroy(queue);
        return err;
    };
    // no reset here: the queue is new, and a fast client may already have sent
    // the frame the menu is waiting for

    return .{ .queue = queue, .ipc_path = ipc_path };
}

/// one line for stderr when the IPC socket cannot be opened
pub fn ipcStartErrorMessage(buf: []u8, err: anyerror, menu_id: []const u8) []const u8 {
    var scratch: [4096]u8 = undefined;
    var fba = std.heap.FixedBufferAllocator.init(&scratch);
    const path = ipc.socketPathUnchecked(fba.allocator(), menu_id) catch null;
    var inner: [384]u8 = undefined;
    const detail = ipc.socketPathErrorMessage(&inner, err, path);
    return std.fmt.bufPrint(buf, "zmenu: cannot start the IPC server: {s}", .{detail}) catch "zmenu: cannot start the IPC server";
}

pub fn followStdinThread(queue: *UpdateQueue) void {
    var pending = std.ArrayList(u8).empty;
    defer pending.deinit(queue.allocator);
    defer queue.pushSignal(.stream_closed, .stdin, 0);

    var buf: [4096]u8 = undefined;
    var discarding = false;
    while (true) {
        const n = std.posix.read(std.posix.STDIN_FILENO, &buf) catch return;
        if (n == 0) break;
        processStdinChunk(queue, &pending, &discarding, buf[0..n]) catch return;
    }
    if (!discarding) flushPendingStdinLine(queue, &pending);
}

fn processStdinChunk(queue: *UpdateQueue, pending: *std.ArrayList(u8), discarding: *bool, chunk: []const u8) !void {
    for (chunk) |byte| {
        if (byte == '\n') {
            if (!discarding.*) flushPendingStdinLine(queue, pending);
            pending.clearRetainingCapacity();
            discarding.* = false;
        } else if (!discarding.*) {
            if (pending.items.len == stdin_max_line_bytes) {
                pending.clearRetainingCapacity();
                discarding.* = true;
            } else {
                try pending.append(queue.allocator, byte);
            }
        }
    }
}

fn flushPendingStdinLine(queue: *UpdateQueue, pending: *std.ArrayList(u8)) void {
    defer pending.clearRetainingCapacity();
    const trimmed = std.mem.trimEnd(u8, pending.items, "\r");
    if (trimmed.len == 0) return;

    const line = queue.allocator.dupe(u8, trimmed) catch return;
    queue.pushOwned(.append, .stdin, line, 0);
}

/// The first of calc, prefix, fallback that an item sets wins.
fn templateOf(item: ipc.Item) menu.Template {
    if (item.calc == true) return .calc;
    if (item.prefix) |prefix| {
        if (prefix.len > 0) return .prefix;
    }
    if (item.fallback == true) return .fallback;
    return .none;
}

/// subtitle and detail reach AppKit as C strings (the detail directly);
/// an embedded NUL becomes U+FFFD so the text does not end early. UTF-16
/// spans are unchanged: both count as one unit (see row_text).
fn dupeOptionalZ(allocator: std.mem.Allocator, text: ?[]const u8) !?[:0]const u8 {
    const value = text orelse return null;
    if (value.len == 0) return null;
    if (std.mem.indexOfScalar(u8, value, 0) == null) return try allocator.dupeSentinel(u8, value, 0);
    var out = std.ArrayList(u8).empty;
    errdefer out.deinit(allocator);
    var rest = value;
    while (std.mem.indexOfScalar(u8, rest, 0)) |nul| {
        try out.appendSlice(allocator, rest[0..nul]);
        try out.appendSlice(allocator, "\u{FFFD}");
        rest = rest[nul + 1 ..];
    }
    try out.appendSlice(allocator, rest);
    const owned: [:0]const u8 = try out.toOwnedSliceSentinel(allocator, 0);
    return owned;
}

/// Builds a menu item from one item's JSON. Everything the item keeps is
/// allocated from `allocator` (the GUI's arena); the payload is copied whole.
pub fn menuItemFromIpc(allocator: std.mem.Allocator, payload: []const u8) ?menu.MenuItem {
    return buildMenuItem(allocator, payload) catch null;
}

fn buildMenuItem(allocator: std.mem.Allocator, payload: []const u8) !menu.MenuItem {
    // alloc_always: strings must not point into `payload`, which the caller frees
    const item = try std.json.parseFromSliceLeaky(ipc.Item, allocator, payload, .{
        .ignore_unknown_fields = true,
        .allocate = .alloc_always,
    });

    const label = std.mem.trim(u8, item.label, " \t\r\n");
    if (label.len == 0) return error.EmptyLabel;

    return .{
        .label = try allocator.dupeSentinel(u8, label, 0),
        .index = 0,
        .icon = if (item.icon) |path| try allocator.dupeSentinel(u8, path, 0) else null,
        .ipc_payload = try allocator.dupe(u8, payload),
        .id = if (item.id.len > 0) item.id else null,
        .subtitle = try dupeOptionalZ(allocator, item.subtitle),
        .detail = try dupeOptionalZ(allocator, item.detail),
        .keywords = item.keywords,
        .kind = item.kind,
        .action = item.action,
        .actions = item.actions,
        .confirm = item.confirm,
        .template = templateOf(item),
        .template_prefix = if (item.prefix) |prefix| prefix else "",
    };
}

fn startIpcServer(queue: *UpdateQueue, menu_id: []const u8) ![]const u8 {
    const path = try ipc.socketPath(std.heap.c_allocator, menu_id);
    errdefer std.heap.c_allocator.free(path);
    try serveIpcAt(queue, path);
    return path;
}

/// binds `path` and serves it on a detached thread
fn serveIpcAt(queue: *UpdateQueue, path: []const u8) !void {
    var server = try openIpcServer(path);
    errdefer server.deinit(io_compat.globalIo());

    const server_ptr = try std.heap.c_allocator.create(std.Io.net.Server);
    errdefer std.heap.c_allocator.destroy(server_ptr);
    server_ptr.* = server;

    const thread = try std.Thread.spawn(.{}, ipcServerLoop, .{ server_ptr, queue });
    thread.detach();
}

fn openIpcServer(path: []const u8) !std.Io.net.Server {
    io_compat.deleteFileAbsolute(path) catch |err| switch (err) {
        error.FileNotFound => {},
        else => return err,
    };

    const address = try std.Io.net.UnixAddress.init(path);
    // connect needs write access to the socket file; bind it 0600 so a
    // permissive umask (002, 000) can't open it to other users when the temp
    // dir is shared (TMPDIR unset, falling back to /tmp)
    const old_mask = std.c.umask(0o077);
    defer _ = std.c.umask(old_mask);
    return address.listen(io_compat.globalIo(), .{});
}

fn ipcServerLoop(server: *std.Io.net.Server, queue: *UpdateQueue) void {
    while (true) {
        const stream = server.accept(io_compat.globalIo()) catch continue;
        // one connection at a time keeps messages in connect order (clients open one
        // per message); a read timeout bounds how long an idle or half-sent
        // client can hold up the ones behind it
        handleIpcConnection(stream, queue);
        stream.close(io_compat.globalIo());
    }
}

/// how long a client may stay silent mid-connection before it is dropped
const ipc_read_timeout_ms: i32 = 1000;

/// Reads exactly `out.len` bytes from `fd`, giving up (false) at EOF, on an
/// error, or when the peer is silent for the timeout. poll is used because
/// std's reader treats a socket timeout (EAGAIN) as a bug.
fn readExactTimed(fd: std.posix.fd_t, out: []u8) bool {
    var got: usize = 0;
    while (got < out.len) {
        var fds = [_]std.posix.pollfd{.{ .fd = fd, .events = std.posix.POLL.IN, .revents = 0 }};
        const ready = std.posix.poll(&fds, ipc_read_timeout_ms) catch return false;
        if (ready == 0) return false;
        const n = std.posix.read(fd, out[got..]) catch return false;
        if (n == 0) return false;
        got += n;
    }
    return true;
}

fn handleIpcConnection(stream: std.Io.net.Stream, queue: *UpdateQueue) void {
    const fd = stream.socket.handle;
    while (true) {
        // length line, at most 64 bytes
        var line: [64]u8 = undefined;
        var line_len: usize = 0;
        while (line_len < line.len) {
            var byte: [1]u8 = undefined;
            if (!readExactTimed(fd, &byte)) return;
            if (byte[0] == '\n') break;
            if (byte[0] == '\r') continue;
            line[line_len] = byte[0];
            line_len += 1;
        }

        const trimmed = std.mem.trim(u8, line[0..line_len], " \t\r");
        if (trimmed.len == 0) continue;

        const payload_len = std.fmt.parseInt(usize, trimmed, 10) catch continue;
        if (payload_len == 0 or payload_len > ipc_max_payload) return;

        const payload = std.heap.c_allocator.alloc(u8, payload_len) catch return;
        defer std.heap.c_allocator.free(payload);

        if (!readExactTimed(fd, payload)) return;

        handleIpcPayload(queue, payload);
    }
}

pub fn handleIpcPayload(queue: *UpdateQueue, payload: []const u8) void {
    ipc.checkDepth(payload) catch return;
    const parsed = std.json.parseFromSlice(ipc.Incoming, std.heap.c_allocator, payload, .{ .ignore_unknown_fields = true }) catch return;
    defer parsed.deinit();

    const kind: UpdateKind = switch (ipc.parseCommand(parsed.value.cmd) orelse return) {
        .set => .set,
        .append => .append,
        .prepend => .prepend,
    };
    const items = parsed.value.items orelse &[_]std.json.Value{};
    // an items-less message is only useful when it carries state
    if (parsed.value.items == null and parsed.value.loading == null and parsed.value.scopes == null) return;

    const batch_id = queue.nextBatchId();
    var batch = std.ArrayList(ItemUpdate).empty;
    defer batch.deinit(queue.allocator);
    // first, so one drain applies the scopes before the items are filtered
    pushMeta(queue, &batch, .{ .loading = parsed.value.loading orelse false, .scopes = parsed.value.scopes }, batch_id);
    for (items) |value| {
        if (!isUsableItem(value)) continue;

        // re-serialized from the parsed value: whitespace is normalized, every field kept
        var json_out: std.Io.Writer.Allocating = .init(queue.allocator);
        defer json_out.deinit();
        std.json.Stringify.value(value, .{}, &json_out.writer) catch continue;
        const payload_copy = queue.allocator.dupe(u8, json_out.written()) catch continue;
        batch.append(queue.allocator, .{ .kind = kind, .source = .ipc, .line = payload_copy, .batch = batch_id }) catch {
            queue.allocator.free(payload_copy);
        };
    }
    if (kind == .set and batch.items.len == 1) {
        // only the meta entry: still clears the list
        batch.append(queue.allocator, .{ .kind = .set, .source = .ipc, .line = null, .batch = batch_id }) catch {};
    }
    queue.pushBatchOwned(batch.items);
}

fn pushMeta(queue: *UpdateQueue, batch: *std.ArrayList(ItemUpdate), meta: Meta, batch_id: u64) void {
    var json_out: std.Io.Writer.Allocating = .init(queue.allocator);
    defer json_out.deinit();
    std.json.Stringify.value(meta, .{ .emit_null_optional_fields = false }, &json_out.writer) catch return;
    const line = queue.allocator.dupe(u8, json_out.written()) catch return;
    batch.append(queue.allocator, .{ .kind = .meta, .source = .ipc, .line = line, .batch = batch_id }) catch queue.allocator.free(line);
}

/// parses a queued meta line; the result lives in `arena` and does not point into `line`
pub fn parseMeta(arena: std.mem.Allocator, line: []const u8) ?Meta {
    return std.json.parseFromSliceLeaky(Meta, arena, line, .{ .ignore_unknown_fields = true, .allocate = .alloc_always }) catch null;
}

/// an object whose label is a non-blank string
fn isUsableItem(value: std.json.Value) bool {
    if (value != .object) return false;
    const label = value.object.get("label") orelse return false;
    if (label != .string) return false;
    return std.mem.trim(u8, label.string, " \t\r\n").len > 0;
}

test "oversized stdin line is skipped and later lines survive" {
    const allocator = std.testing.allocator;
    var queue = UpdateQueue.init(allocator);
    defer {
        queue.reset();
        queue.items.deinit(allocator);
    }
    var pending = std.ArrayList(u8).empty;
    defer pending.deinit(allocator);
    var discarding = false;

    const oversized = try allocator.alloc(u8, stdin_max_line_bytes + 1);
    defer allocator.free(oversized);
    @memset(oversized, 'x');
    try processStdinChunk(&queue, &pending, &discarding, oversized);
    try processStdinChunk(&queue, &pending, &discarding, "\nvalid\n");

    const drained = queue.drain();
    defer {
        for (drained) |update| if (update.line) |line| allocator.free(line);
        allocator.free(drained);
    }
    try std.testing.expectEqual(@as(usize, 1), drained.len);
    try std.testing.expectEqualStrings("valid", drained[0].line.?);
}

test "IPC socket is owner-only" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const scratch = try test_env.Scratch.init(arena.allocator(), "ipcsock");
    defer scratch.deinit();

    const path = try scratch.path("/zmenu.sock");
    var server = try openIpcServer(path);
    defer server.deinit(io_compat.globalIo());

    const stat = try std.Io.Dir.cwd().statFile(io_compat.globalIo(), path, .{});
    try std.testing.expectEqual(@as(std.posix.mode_t, 0), stat.permissions.toMode() & 0o077);
}

test "empty IPC set enqueues a clear signal" {
    const allocator = std.testing.allocator;
    var queue = UpdateQueue.init(allocator);
    defer {
        queue.reset();
        queue.items.deinit(allocator);
    }
    handleIpcPayload(&queue, "{\"v\":2,\"cmd\":\"set\",\"items\":[]}");
    const drained = queue.drain();
    defer allocator.free(drained);
    defer for (drained) |update| if (update.line) |line| allocator.free(line);
    try std.testing.expectEqual(@as(usize, 2), drained.len);
    try std.testing.expectEqual(UpdateKind.meta, drained[0].kind);
    try std.testing.expectEqual(UpdateKind.set, drained[1].kind);
    try std.testing.expect(drained[1].line == null);
}

test "loading and scopes ride along as a meta entry" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var queue = UpdateQueue.init(std.testing.allocator);
    defer {
        queue.reset();
        queue.items.deinit(std.testing.allocator);
    }
    handleIpcPayload(&queue, "{\"v\":3,\"cmd\":\"set\",\"loading\":true," ++
        "\"scopes\":[{\"prefix\":\"t\",\"kind\":\"tab\",\"label\":\"Tabs\"}],\"items\":[{\"label\":\"a\"}]}");
    const drained = queue.drain();
    defer {
        for (drained) |update| if (update.line) |line| queue.allocator.free(line);
        queue.allocator.free(drained);
    }
    try std.testing.expectEqual(@as(usize, 2), drained.len);
    try std.testing.expectEqual(UpdateKind.meta, drained[0].kind);
    const meta = parseMeta(arena.allocator(), drained[0].line.?).?;
    try std.testing.expect(meta.loading);
    try std.testing.expectEqualStrings("tab", meta.scopes.?[0].kind);
    try std.testing.expectEqualStrings("Tabs", meta.scopes.?[0].label);
    try std.testing.expectEqual(UpdateKind.set, drained[1].kind);
}

test "parsed meta does not point into the freed line" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const line = try std.testing.allocator.dupe(u8, "{\"loading\":false,\"scopes\":[{\"prefix\":\"t\",\"kind\":\"tab\"}]}");
    const meta = parseMeta(arena.allocator(), line).?;
    @memset(line, 'x');
    std.testing.allocator.free(line);
    try std.testing.expectEqualStrings("t", meta.scopes.?[0].prefix);
    try std.testing.expectEqualStrings("tab", meta.scopes.?[0].kind);
}

test "a message without loading or scopes resets them" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var queue = UpdateQueue.init(std.testing.allocator);
    defer {
        queue.reset();
        queue.items.deinit(std.testing.allocator);
    }
    handleIpcPayload(&queue, "{\"v\":2,\"cmd\":\"append\",\"items\":[{\"label\":\"a\"}]}");
    const drained = queue.drain();
    defer {
        for (drained) |update| if (update.line) |line| queue.allocator.free(line);
        queue.allocator.free(drained);
    }
    const meta = parseMeta(arena.allocator(), drained[0].line.?).?;
    try std.testing.expect(!meta.loading);
    try std.testing.expect(meta.scopes == null);
}

test "an items-less message with only loading is accepted, one with nothing is not" {
    var queue = UpdateQueue.init(std.testing.allocator);
    defer {
        queue.reset();
        queue.items.deinit(std.testing.allocator);
    }
    handleIpcPayload(&queue, "{\"v\":3,\"cmd\":\"append\"}");
    try std.testing.expectEqual(@as(usize, 0), queue.items.items.len);
    handleIpcPayload(&queue, "{\"v\":3,\"cmd\":\"append\",\"loading\":false}");
    try std.testing.expectEqual(@as(usize, 1), queue.items.items.len);
}

test "menuItemFromIpc keeps the item id" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const with_id = menuItemFromIpc(allocator, "{\"id\":\"w:1\",\"label\":\"Safari\"}").?;
    try std.testing.expectEqualStrings("w:1", with_id.id.?);
    const without = menuItemFromIpc(allocator, "{\"label\":\"Safari\"}").?;
    try std.testing.expect(without.id == null);
}

fn drainedLine(allocator: std.mem.Allocator, queue: *UpdateQueue, index: usize) ![]u8 {
    const drained = queue.drain();
    defer {
        for (drained) |update| if (update.line) |line| queue.allocator.free(line);
        queue.allocator.free(drained);
    }
    // entry 0 is the meta of the message
    return allocator.dupe(u8, drained[index + 1].line.?);
}

test "queued item payload keeps unknown fields and v3 fields" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var queue = UpdateQueue.init(std.testing.allocator);
    defer {
        queue.reset();
        queue.items.deinit(std.testing.allocator);
    }

    handleIpcPayload(&queue,
        \\{"v":3,"cmd":"set","items":[{"id":"w:1","label":"Inbox","subtitle":"Safari","detail":"S2",
        \\"keywords":"mail","kind":"window","action":"Switch","actions":[{"mods":"cmd","label":"Reveal"}],
        \\"confirm":true,"extra":{"pid":42,"tags":["a","b"]}}]}
    );
    const line = try drainedLine(allocator, &queue, 0);
    const parsed = try std.json.parseFromSliceLeaky(std.json.Value, allocator, line, .{});
    const obj = parsed.object;
    try std.testing.expectEqualStrings("Safari", obj.get("subtitle").?.string);
    try std.testing.expectEqualStrings("S2", obj.get("detail").?.string);
    try std.testing.expectEqualStrings("Switch", obj.get("action").?.string);
    try std.testing.expectEqualStrings("Reveal", obj.get("actions").?.array.items[0].object.get("label").?.string);
    try std.testing.expect(obj.get("confirm").?.bool);
    try std.testing.expectEqual(@as(i64, 42), obj.get("extra").?.object.get("pid").?.integer);
    try std.testing.expectEqualStrings("b", obj.get("extra").?.object.get("tags").?.array.items[1].string);
}

test "items without a usable label are skipped" {
    var queue = UpdateQueue.init(std.testing.allocator);
    defer {
        queue.reset();
        queue.items.deinit(std.testing.allocator);
    }
    handleIpcPayload(&queue, "{\"cmd\":\"append\",\"items\":[{\"label\":\"  \"},{\"label\":5},\"x\",{\"id\":\"n\"},{\"label\":\"ok\"}]}");
    const drained = queue.drain();
    defer {
        for (drained) |update| if (update.line) |line| queue.allocator.free(line);
        queue.allocator.free(drained);
    }
    try std.testing.expectEqual(@as(usize, 2), drained.len);
    try std.testing.expectEqualStrings("{\"label\":\"ok\"}", drained[1].line.?);
}

test "menuItemFromIpc reads the v3 fields" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const payload_buf = try allocator.dupe(u8,
        \\{"id":"t:9","label":" Inbox - Gmail ","icon":"/Applications/Safari.app","subtitle":"mail.google.com",
        \\"detail":"Tab","keywords":"email","kind":"tab","action":"Switch","confirm":"Sure?",
        \\"actions":[{"mods":"cmd","label":"Close","confirm":true}]}
    );
    const item = menuItemFromIpc(allocator, payload_buf).?;
    // strings must not alias the caller's buffer
    @memset(payload_buf, 'x');
    try std.testing.expectEqualStrings("Inbox - Gmail", item.label);
    try std.testing.expectEqualStrings("mail.google.com", item.subtitle.?);
    try std.testing.expectEqualStrings("Tab", item.detail.?);
    try std.testing.expectEqualStrings("email", item.keywords.?);
    try std.testing.expectEqualStrings("tab", item.kind.?);
    try std.testing.expectEqualStrings("Switch", item.action.?);
    try std.testing.expectEqualStrings("Sure?", item.confirm.?.string);
    try std.testing.expectEqualStrings("cmd", item.actions.?[0].mods);
    try std.testing.expect(item.actions.?[0].confirm.?.bool);
    try std.testing.expectEqual(menu.Template.none, item.template);

    // v2 items have none of them
    const plain = menuItemFromIpc(allocator, "{\"label\":\"Safari\"}").?;
    try std.testing.expect(plain.subtitle == null and plain.detail == null and plain.kind == null);
    // empty strings count as absent for the displayed fields
    const empty = menuItemFromIpc(allocator, "{\"label\":\"A\",\"subtitle\":\"\",\"detail\":\"\"}").?;
    try std.testing.expect(empty.subtitle == null and empty.detail == null);
}

test "menuItemFromIpc shows NUL in subtitle and detail as U+FFFD" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const item = menuItemFromIpc(arena.allocator(), "{\"label\":\"A\",\"subtitle\":\"x\\u0000y\",\"detail\":\"d\\u0000e\"}").?;
    try std.testing.expectEqualStrings("x\u{FFFD}y", item.subtitle.?);
    try std.testing.expectEqualStrings("d\u{FFFD}e", item.detail.?);
}

test "menuItemFromIpc picks the template kind" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const calc = menuItemFromIpc(allocator, "{\"label\":\"= {result}\",\"calc\":true}").?;
    try std.testing.expectEqual(menu.Template.calc, calc.template);
    const prefix = menuItemFromIpc(allocator, "{\"label\":\"Google {q}\",\"prefix\":\"g \"}").?;
    try std.testing.expectEqual(menu.Template.prefix, prefix.template);
    try std.testing.expectEqualStrings("g ", prefix.template_prefix);
    const fallback = menuItemFromIpc(allocator, "{\"label\":\"Search {q}\",\"fallback\":true}").?;
    try std.testing.expectEqual(menu.Template.fallback, fallback.template);
    // false flags and an empty prefix are not templates; calc outranks the rest
    const none = menuItemFromIpc(allocator, "{\"label\":\"x\",\"fallback\":false,\"calc\":false,\"prefix\":\"\"}").?;
    try std.testing.expectEqual(menu.Template.none, none.template);
    const both = menuItemFromIpc(allocator, "{\"label\":\"x\",\"calc\":true,\"fallback\":true,\"prefix\":\"g \"}").?;
    try std.testing.expectEqual(menu.Template.calc, both.template);
}

const WakeCounter = struct {
    var calls: usize = 0;
    fn wake(_: ?*anyopaque) void {
        calls += 1;
    }
};

test "pushes wake the consumer once until it drains" {
    const allocator = std.testing.allocator;
    var queue = UpdateQueue.init(allocator);
    defer {
        queue.reset();
        queue.items.deinit(allocator);
    }
    WakeCounter.calls = 0;

    // no hook yet: pushes just queue
    queue.pushSignal(.append, .ipc, 0);
    try std.testing.expectEqual(@as(usize, 0), WakeCounter.calls);

    // installing the hook asks for a drain of what is already queued
    queue.setWake(WakeCounter.wake, null);
    try std.testing.expectEqual(@as(usize, 1), WakeCounter.calls);

    // coalesced while the wake is outstanding
    queue.pushSignal(.append, .ipc, 0);
    queue.pushSignal(.set, .ipc, 1);
    try std.testing.expectEqual(@as(usize, 1), WakeCounter.calls);

    allocator.free(queue.drain());
    queue.pushSignal(.stream_closed, .stdin, 0);
    try std.testing.expectEqual(@as(usize, 2), WakeCounter.calls);

    // an empty drain still rearms the wake
    allocator.free(queue.drain());
    queue.pushSignal(.append, .ipc, 0);
    try std.testing.expectEqual(@as(usize, 3), WakeCounter.calls);
}

const DrainHarness = struct {
    arena: std.heap.ArenaAllocator,
    queue: UpdateQueue,
    model: menu.Model,

    fn init(self: *DrainHarness, labels: []const []const u8, unique: bool) !void {
        self.arena = std.heap.ArenaAllocator.init(std.testing.allocator);
        self.queue = UpdateQueue.init(std.testing.allocator);
        const allocator = self.arena.allocator();
        const items = try allocator.alloc(menu.MenuItem, labels.len);
        for (labels, items) |label, *item| {
            item.* = .{ .label = try allocator.dupeSentinel(u8, label, 0), .index = 0, .icon = null };
        }
        self.model = try menu.Model.init(allocator, items, unique);
    }

    fn deinit(self: *DrainHarness) void {
        self.queue.reset();
        self.queue.items.deinit(std.testing.allocator);
        self.arena.deinit();
    }

    fn ipc(self: *DrainHarness, payload: []const u8) void {
        handleIpcPayload(&self.queue, payload);
    }

    fn stdinLine(self: *DrainHarness, line: []const u8) !void {
        self.queue.pushOwned(.append, .stdin, try std.testing.allocator.dupe(u8, line), 0);
    }

    fn drain(self: *DrainHarness) !Drained {
        const drained = self.queue.drain();
        defer std.testing.allocator.free(drained);
        const allocator = self.arena.allocator();
        return applyDrained(&self.model, allocator, std.testing.allocator, allocator, drained);
    }

    fn expectLabels(self: *DrainHarness, expected: []const []const u8) !void {
        try std.testing.expectEqual(expected.len, self.model.items.len);
        for (expected, self.model.items) |label, item| {
            try std.testing.expectEqualStrings(label, item.label);
        }
    }
};

test "drain drops appends queued before a later set" {
    var h: DrainHarness = undefined;
    try h.init(&.{"old"}, false);
    defer h.deinit();
    h.ipc("{\"v\":2,\"cmd\":\"append\",\"items\":[{\"label\":\"A\"}]}");
    h.ipc("{\"v\":2,\"cmd\":\"set\",\"items\":[{\"label\":\"B\"}]}");
    h.ipc("{\"v\":2,\"cmd\":\"append\",\"items\":[{\"label\":\"C\"}]}");
    const result = try h.drain();
    try std.testing.expect(result.items_changed);
    try h.expectLabels(&.{ "B", "C" });
}

test "drain keeps message order across several prepends" {
    var h: DrainHarness = undefined;
    try h.init(&.{"old"}, false);
    defer h.deinit();
    h.ipc("{\"v\":2,\"cmd\":\"prepend\",\"items\":[{\"label\":\"A1\"},{\"label\":\"A2\"}]}");
    h.ipc("{\"v\":2,\"cmd\":\"prepend\",\"items\":[{\"label\":\"B\"}]}");
    _ = try h.drain();
    try h.expectLabels(&.{ "B", "A1", "A2", "old" });
}

test "drain applies set, prepend and append interleavings in order" {
    var h: DrainHarness = undefined;
    try h.init(&.{"old"}, false);
    defer h.deinit();
    h.ipc("{\"v\":2,\"cmd\":\"set\",\"items\":[{\"label\":\"S1\"}]}");
    h.ipc("{\"v\":2,\"cmd\":\"prepend\",\"items\":[{\"label\":\"P1\"}]}");
    h.ipc("{\"v\":2,\"cmd\":\"set\",\"items\":[{\"label\":\"S2\"},{\"label\":\"S3\"}]}");
    h.ipc("{\"v\":2,\"cmd\":\"append\",\"items\":[{\"label\":\"A1\"}]}");
    h.ipc("{\"v\":2,\"cmd\":\"prepend\",\"items\":[{\"label\":\"P2\"}]}");
    h.ipc("{\"v\":2,\"cmd\":\"append\",\"items\":[{\"label\":\"A2\"}]}");
    h.ipc("{\"v\":2,\"cmd\":\"prepend\",\"items\":[{\"label\":\"P3\"}]}");
    _ = try h.drain();
    try h.expectLabels(&.{ "P3", "P2", "S2", "S3", "A1", "A2" });
}

test "drain clears on an empty set after appends" {
    var h: DrainHarness = undefined;
    try h.init(&.{"old"}, false);
    defer h.deinit();
    h.ipc("{\"v\":2,\"cmd\":\"append\",\"items\":[{\"label\":\"A\"}]}");
    h.ipc("{\"v\":2,\"cmd\":\"set\",\"items\":[]}");
    const result = try h.drain();
    try std.testing.expect(result.items_changed);
    try h.expectLabels(&.{});
}

test "drain keeps stdin and IPC in arrival order" {
    var h: DrainHarness = undefined;
    try h.init(&.{}, false);
    defer h.deinit();
    try h.stdinLine("s1");
    h.ipc("{\"v\":2,\"cmd\":\"set\",\"items\":[{\"label\":\"B\"}]}");
    try h.stdinLine("s2");
    h.ipc("{\"v\":2,\"cmd\":\"prepend\",\"items\":[{\"label\":\"P\"}]}");
    try h.stdinLine("s3");
    h.queue.pushSignal(.stream_closed, .stdin, 0);
    const result = try h.drain();
    try std.testing.expect(result.stream_closed);
    try h.expectLabels(&.{ "P", "B", "s2", "s3" });
}

test "drain with unique matches applying each message in turn" {
    var h: DrainHarness = undefined;
    try h.init(&.{}, true);
    defer h.deinit();
    h.ipc("{\"v\":2,\"cmd\":\"prepend\",\"items\":[{\"label\":\"x\"},{\"label\":\"y\"}]}");
    h.ipc("{\"v\":2,\"cmd\":\"prepend\",\"items\":[{\"label\":\"z\"},{\"label\":\"x\"}]}");
    _ = try h.drain();
    try h.expectLabels(&.{ "z", "x", "y" });
}

test "drain merges meta: last loading wins, scopes persist" {
    var h: DrainHarness = undefined;
    try h.init(&.{}, false);
    defer h.deinit();
    h.ipc("{\"v\":3,\"cmd\":\"append\",\"loading\":true,\"scopes\":[{\"prefix\":\"t\",\"kind\":\"tab\"}]}");
    h.ipc("{\"v\":3,\"cmd\":\"append\",\"items\":[{\"label\":\"a\"}]}");
    const result = try h.drain();
    const meta = result.meta.?;
    try std.testing.expect(!meta.loading);
    try std.testing.expectEqualStrings("tab", meta.scopes.?[0].kind);
    try h.expectLabels(&.{"a"});
}

fn drainCount(queue: *UpdateQueue) usize {
    const drained = queue.drain();
    defer queue.allocator.free(drained);
    defer for (drained) |update| if (update.line) |line| queue.allocator.free(line);
    var items: usize = 0;
    for (drained) |update| {
        if (update.kind == .set and update.line != null) items += 1;
    }
    return items;
}

test "too deeply nested item is dropped, a shallow one is queued" {
    const allocator = std.testing.allocator;
    var queue = UpdateQueue.init(allocator);
    defer {
        queue.reset();
        queue.items.deinit(allocator);
    }
    handleIpcPayload(&queue, "{\"cmd\":\"set\",\"items\":[{\"label\":\"a\",\"x\":" ++ comptime ipc.nested(256) ++ "}]}");
    try std.testing.expectEqual(@as(usize, 0), queue.items.items.len);

    handleIpcPayload(&queue, "{\"cmd\":\"set\",\"items\":[{\"label\":\"a\",\"x\":" ++ comptime ipc.nested(60) ++ "}]}");
    try std.testing.expectEqual(@as(usize, 1), drainCount(&queue));
}

test "an idle client delays another by at most the read timeout, and an early frame survives startup" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const scratch = try test_env.Scratch.init(arena.allocator(), "ipcidle");
    defer scratch.deinit();
    const path = try scratch.path("/z.sock");

    // leaked on purpose: detached server threads keep using it
    const queue = try std.heap.c_allocator.create(UpdateQueue);
    queue.* = UpdateQueue.init(std.heap.c_allocator);
    try serveIpcAt(queue, path);

    const address = try std.Io.net.UnixAddress.init(path);
    const idle = try address.connect(io_compat.globalIo());
    defer idle.close(io_compat.globalIo());
    var idle_buf: [64]u8 = undefined;
    var idle_writer = idle.writer(io_compat.globalIo(), &idle_buf);
    try idle_writer.interface.writeAll("100\n{\"cmd\"");
    try idle_writer.interface.flush();

    const busy = try address.connect(io_compat.globalIo());
    defer busy.close(io_compat.globalIo());
    var busy_buf: [256]u8 = undefined;
    var busy_writer = busy.writer(io_compat.globalIo(), &busy_buf);
    const body = "{\"cmd\":\"set\",\"items\":[{\"label\":\"b\"}]}";
    try busy_writer.interface.print("{d}\n{s}", .{ body.len, body });
    try busy_writer.interface.flush();

    var seen: usize = 0;
    var tries: usize = 0;
    while (seen == 0 and tries < 200) : (tries += 1) {
        seen += drainCount(queue);
        if (seen == 0) _ = std.c.nanosleep(&.{ .sec = 0, .nsec = 10 * std.time.ns_per_ms }, null);
    }
    try std.testing.expectEqual(@as(usize, 1), seen);
}

const trickle_rounds = 1000;

/// FailingAllocator doubles as a byte counter: the arena side stands for the GUI
/// arena (never frees), the model side for the freeing allocator
fn trickleModelAndArena(prepend: bool) !void {
    var arena_counter = std.testing.FailingAllocator.init(std.testing.allocator, .{});
    var model_counter = std.testing.FailingAllocator.init(std.testing.allocator, .{});
    var arena = std.heap.ArenaAllocator.init(arena_counter.allocator());
    defer arena.deinit();
    const contents = arena.allocator();

    var queue = UpdateQueue.init(std.testing.allocator);
    defer {
        queue.reset();
        queue.items.deinit(std.testing.allocator);
    }
    const start = try model_counter.allocator().alloc(menu.MenuItem, 0);
    var model = try menu.Model.init(model_counter.allocator(), start, false);
    defer model.deinit(model_counter.allocator());

    var round: usize = 0;
    while (round < trickle_rounds) : (round += 1) {
        var line_buf: [32]u8 = undefined;
        const line = try std.fmt.bufPrint(&line_buf, "line {d}", .{round});
        queue.pushOwned(if (prepend) .prepend else .append, .stdin, try std.testing.allocator.dupe(u8, line), 0);
        const drained = queue.drain();
        defer std.testing.allocator.free(drained);
        _ = try applyDrained(&model, contents, std.testing.allocator, contents, drained);
    }
    try std.testing.expectEqual(@as(usize, trickle_rounds), model.items.len);
    // item contents are linear; the model's arrays are live-linear, not a copy per drain
    try std.testing.expect(arena_counter.allocated_bytes < trickle_rounds * 2048);
    try std.testing.expect(model_counter.allocated_bytes - model_counter.freed_bytes < trickle_rounds * 2048);
}

test "trickled appends keep memory linear" {
    try trickleModelAndArena(false);
}

test "trickled prepends keep memory linear" {
    try trickleModelAndArena(true);
}
