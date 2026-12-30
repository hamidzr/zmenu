const std = @import("std");
const appconfig = @import("config.zig");
const pid = @import("pid.zig");
const menu = @import("menu.zig");
const search = @import("search.zig");
const accept = @import("accept.zig");
const cache = @import("cache.zig");
const test_env = @import("test_env.zig");
const time_compat = @import("time_compat.zig");
const exit_codes = @import("exit_codes.zig");
const io_compat = @import("io_compat.zig");
const usage = @import("usage.zig");

pub fn run(config: appconfig.Config, allocator: std.mem.Allocator) !void {
    const code = try session(config, allocator);
    if (code != exit_codes.no_error) std.process.exit(code);
}

/// owns the pid file, raw tty mode and the screen, so its defers run before run() exits
fn session(config: appconfig.Config, allocator: std.mem.Allocator) !u8 {
    const items = menu.readItems(allocator, config.unique) catch |err| {
        io_compat.stderrPrint("{s}\n", .{menu.readItemsErrorMessage(err)}) catch {};
        std.process.exit(exit_codes.unknown_error);
    };

    const pid_lock = pid.create(allocator, config.menu_id) catch |err| {
        var buf: [256]u8 = undefined;
        io_compat.stderrPrint("{s}\n", .{pid.createErrorMessage(&buf, err, config.menu_id)}) catch {};
        std.process.exit(exit_codes.unknown_error);
    };
    defer pid_lock.release();

    var tty = io_compat.openFileAbsolute("/dev/tty", .{ .mode = .read_write }) catch {
        io_compat.stderrPrint("zmenu: unable to open tty\n", .{}) catch {};
        return exit_codes.unknown_error;
    };
    defer io_compat.closeFile(tty);

    const original_term = std.posix.tcgetattr(tty.handle) catch {
        io_compat.stderrPrint("zmenu: unable to enter raw mode\n", .{}) catch {};
        return exit_codes.unknown_error;
    };
    // caught before the first change, so a kill at any point can undo it
    restore_fd = tty.handle;
    restore_term = original_term;
    const old_actions = catchKillSignals();
    defer releaseKillSignals(old_actions);
    defer restoreTty();
    enableRawMode(tty.handle, original_term) catch {
        io_compat.stderrPrint("zmenu: unable to enter raw mode\n", .{}) catch {};
        return exit_codes.unknown_error;
    };

    var ui = try Session.init(allocator, items, config);
    defer ui.deinit(allocator);

    // a singleton under --auto-accept (never on a restored query) accepts
    // before anything is drawn, like the GUI in classic mode
    const interactive = !ui.shouldAutoAccept();
    if (interactive) {
        try enterScreen(&tty);
        try render(&tty, config.placeholder, &ui);

        var source = TtySource{ .fd = tty.handle };
        while (true) {
            const key = decodeKey(&source) catch return exit_codes.unknown_error;
            switch (try ui.handle(allocator, key)) {
                .idle => {},
                .redraw => try render(&tty, config.placeholder, &ui),
                .accept => break,
                .cancel => {
                    // said on the restored screen, where it stays
                    restoreTty();
                    io_compat.filePrint(tty, "Input cancelled\n", .{}) catch {};
                    return exit_codes.user_canceled;
                },
            }
        }
    }

    // before anything is printed: stdout may be this terminal, and text written to
    // the alternate screen is gone once it closes. Cooked mode again, so a newline
    // returns the cursor
    restoreTty();
    const picked = ui.pick(allocator) orelse {
        io_compat.stderrPrint("zmenu: no matches\n", .{}) catch {};
        return exit_codes.unknown_error;
    };
    ui.saveCache(allocator, picked);
    io_compat.stdoutPrint("{s}\n", .{picked}) catch return exit_codes.unknown_error;
    usage.reportItemSelected();
    return exit_codes.no_error;
}

pub const Key = union(enum) {
    /// one typed code point
    char: u21,
    up,
    down,
    enter,
    backspace,
    cancel,
    /// Ctrl+L: clear the query (as in the GUI)
    clear_query,
    /// first row
    home,
    /// last row
    end,
    /// one window of rows up, clamped
    page_up,
    /// one window of rows down, clamped
    page_down,
    /// a byte or sequence with no binding
    none,
};

/// how long a lone Esc waits for the rest of an escape sequence
const escape_timeout_ms: i32 = 100;
/// longest CSI sequence read before giving up on it
const csi_max_len: usize = 16;

/// Reads one key from `source`, which has `byte() !u8`, `byteWithin(ms) !?u8`
/// (null when nothing arrived in time) and `unread(u8)` for one byte read ahead. Arrows, Tab, Shift-Tab and Ctrl-N/P
/// move; Home, End and PageUp/PageDown jump; Ctrl+L clears the query; a bare
/// Esc (nothing following within the timeout) or Ctrl-C cancels.
/// UTF-8 sequences arrive as one `.char`; invalid or truncated ones are `.none`.
pub fn decodeKey(source: anytype) !Key {
    const ch = try source.byte();
    return switch (ch) {
        '\r', '\n' => .enter,
        127, 8 => .backspace,
        3 => .cancel,
        12 => .clear_query,
        '\t', 14 => .down,
        16 => .up,
        0x1b => decodeEscape(source),
        32...126 => .{ .char = ch },
        0xc2...0xf4 => decodeUtf8(source, ch),
        else => .none,
    };
}

/// the rest of a multi-byte sequence arrives with its lead byte, so a gap ends
/// it; a byte that cannot continue it is put back to be read as its own key
fn decodeUtf8(source: anytype, lead: u8) !Key {
    var buf: [4]u8 = undefined;
    buf[0] = lead;
    const len = std.unicode.utf8ByteSequenceLength(lead) catch return .none;
    for (buf[1..len]) |*slot| {
        const next = try source.byteWithin(escape_timeout_ms) orelse return .none;
        if (next & 0xc0 != 0x80) {
            source.unread(next);
            return .none;
        }
        slot.* = next;
    }
    const cp = std.unicode.utf8Decode(buf[0..len]) catch return .none;
    return .{ .char = cp };
}

fn decodeEscape(source: anytype) !Key {
    const next = try source.byteWithin(escape_timeout_ms) orelse return .cancel;
    switch (next) {
        // Esc Esc: the second press is not the start of a sequence
        0x1b => return .cancel,
        // SS3 arrows (application cursor mode) and Home/End
        'O' => {
            const final = try source.byteWithin(escape_timeout_ms) orelse return .none;
            return switch (final) {
                'H' => .home,
                'F' => .end,
                else => arrowKey(final),
            };
        },
        // CSI: parameter and intermediate bytes, then one final byte in 0x40..0x7e
        '[' => return decodeCsi(source),
        // Alt+key and anything else: no binding
        else => return .none,
    }
}

/// parameter bytes kept for the `~` keys (Home/End/PageUp/PageDown/Delete);
/// more than this and the sequence is unbound
const csi_params_max: usize = 8;

fn decodeCsi(source: anytype) !Key {
    var params_buf: [csi_params_max]u8 = undefined;
    var params_len: usize = 0;
    var overflow = false;
    var len: usize = 0;
    while (len < csi_max_len) : (len += 1) {
        const b = try source.byteWithin(escape_timeout_ms) orelse return .none;
        if (b >= 0x40 and b <= 0x7e) {
            // on overflow a sentinel matches no plain form, but arrows still work
            const params: []const u8 = if (overflow) "?" else params_buf[0..params_len];
            return switch (b) {
                'Z' => if (params.len == 0) .up else .none,
                'H' => if (params.len == 0 or std.mem.eql(u8, params, "1")) .home else .none,
                'F' => if (params.len == 0 or std.mem.eql(u8, params, "1")) .end else .none,
                '~' => tildeKey(params),
                else => arrowKey(b),
            };
        }
        if (b >= 0x30 and b <= 0x3f) {
            if (params_len < params_buf.len) {
                params_buf[params_len] = b;
                params_len += 1;
            } else {
                overflow = true;
            }
        }
    }
    return .none;
}

/// plain `5~`/`6~` page, `1~`/`7~` Home, `4~`/`8~` End; modified or other keys unbound
fn tildeKey(params: []const u8) Key {
    if (std.mem.eql(u8, params, "5")) return .page_up;
    if (std.mem.eql(u8, params, "6")) return .page_down;
    if (std.mem.eql(u8, params, "1") or std.mem.eql(u8, params, "7")) return .home;
    if (std.mem.eql(u8, params, "4") or std.mem.eql(u8, params, "8")) return .end;
    return .none;
}

fn arrowKey(final: u8) Key {
    return switch (final) {
        'A' => .up,
        'B' => .down,
        else => .none,
    };
}

const TtySource = struct {
    fd: std.posix.fd_t,
    /// a byte read ahead and put back
    pending: ?u8 = null,

    fn unread(self: *TtySource, b: u8) void {
        self.pending = b;
    }

    fn byte(self: *TtySource) !u8 {
        if (self.pending) |b| {
            self.pending = null;
            return b;
        }
        return io_compat.readByte(self.fd);
    }

    /// macOS poll() answers POLLNVAL at once for /dev/tty, which left a bare Esc
    /// waiting for the next key; a VMIN=0/VTIME read times out on any tty
    fn byteWithin(self: *TtySource, timeout_ms: i32) !?u8 {
        if (self.pending) |b| {
            self.pending = null;
            return b;
        }
        const saved = try std.posix.tcgetattr(self.fd);
        var timed = saved;
        timed.cc[@backingInt(std.posix.V.MIN)] = 0;
        timed.cc[@backingInt(std.posix.V.TIME)] = vtimeDeciseconds(timeout_ms);
        try std.posix.tcsetattr(self.fd, .NOW, timed);
        defer std.posix.tcsetattr(self.fd, .NOW, saved) catch {};
        var buf: [1]u8 = undefined;
        if (try std.posix.read(self.fd, &buf) == 0) return null;
        return buf[0];
    }
};

/// VTIME counts tenths of a second, 1..255; round up so a short wait is not zero (no timeout)
fn vtimeDeciseconds(timeout_ms: i32) u8 {
    return @intCast(std.math.clamp(@divFloor(timeout_ms + 99, 100), 1, 255));
}

test vtimeDeciseconds {
    try std.testing.expectEqual(@as(u8, 1), vtimeDeciseconds(0));
    try std.testing.expectEqual(@as(u8, 1), vtimeDeciseconds(100));
    try std.testing.expectEqual(@as(u8, 2), vtimeDeciseconds(101));
    try std.testing.expectEqual(@as(u8, 255), vtimeDeciseconds(60_000));
}

/// Query, rows and selection as plain state the key loop drives. Filtering and
/// ranking are the GUI's: `menu.Model` with the configured search options.
pub const Session = struct {
    model: menu.Model,
    query: std.ArrayList(u8),
    search: search.Options,
    numeric_selection_mode: appconfig.NumericSelectionMode,
    accept_custom_selection: bool,
    auto_accept: bool,
    /// the starting query came from the cache; cleared by the first edit
    restored: bool,
    /// borrowed from the config, for the cache save
    menu_id: []const u8,
    /// rows per PageUp/PageDown; render() refreshes it to the drawn window
    page_size: usize = 10,

    pub const Step = enum { idle, redraw, accept, cancel };

    /// takes ownership of `items`
    pub fn init(allocator: std.mem.Allocator, items: []menu.MenuItem, config: appconfig.Config) !Session {
        // readItems already dropped duplicates when `unique` is set
        var model = try menu.Model.init(allocator, items, false);
        errdefer model.deinit(allocator);
        const start = cache.startQuery(allocator, config.initial_query, config.menu_id, config.restore_query);
        var query: std.ArrayList(u8) = .empty;
        try query.appendSlice(allocator, start.query);
        var ui: Session = .{
            .model = model,
            .query = query,
            .search = config.searchOptions(),
            .numeric_selection_mode = config.numeric_selection_mode,
            .accept_custom_selection = config.accept_custom_selection,
            .auto_accept = config.auto_accept,
            .restored = start.restored,
            .menu_id = config.menu_id,
        };
        ui.refilter();
        return ui;
    }

    pub fn deinit(self: *Session, allocator: std.mem.Allocator) void {
        self.query.deinit(allocator);
        self.model.deinit(allocator);
    }

    fn refilter(self: *Session) void {
        self.model.applyFilter(self.query.items, self.search);
    }

    pub fn queryRestored(self: *const Session) bool {
        return self.restored;
    }

    /// --auto-accept on a singleton, but never on a typo suggestion or a query
    /// the user has not touched since it was restored from the cache (as in the GUI)
    pub fn shouldAutoAccept(self: *const Session) bool {
        return self.auto_accept and !self.restored and self.model.autoAcceptable();
    }

    /// remember query + selection for the next launch, as the GUI does on accept
    pub fn saveCache(self: *const Session, allocator: std.mem.Allocator, selection: []const u8) void {
        if (self.menu_id.len == 0) return;
        cache.save(allocator, self.menu_id, .{
            .last_query = self.query.items,
            .last_selection = selection,
            .last_selection_time = time_compat.unixTimestamp(),
        }) catch {};
    }

    /// an edit clears the restored flag, then may auto-accept
    fn edited(self: *Session) Session.Step {
        self.restored = false;
        self.refilter();
        return if (self.shouldAutoAccept()) .accept else .redraw;
    }

    /// digits pick a row only while the hints are drawn
    pub fn numericEnabled(self: *const Session) bool {
        return appconfig.numericSelectionEnabledForMode(self.numeric_selection_mode, self.model.rowCount(), self.query.items);
    }

    pub fn handle(self: *Session, allocator: std.mem.Allocator, key: Key) !Step {
        switch (key) {
            .none => return .idle,
            .enter => return .accept,
            .cancel => return .cancel,
            .up, .down => {
                if (self.model.rowCount() == 0) return .idle;
                self.model.moveSelection(if (key == .up) -1 else 1);
                return .redraw;
            },
            .home, .end, .page_up, .page_down => {
                if (self.model.rowCount() == 0) return .idle;
                const page: isize = @intCast(@min(self.page_size, 1000));
                switch (key) {
                    .home => self.model.selectFirst(),
                    .end => self.model.selectLast(),
                    .page_up => self.model.moveSelectionClamped(-page),
                    .page_down => self.model.moveSelectionClamped(page),
                    else => unreachable,
                }
                return .redraw;
            },
            .clear_query => {
                if (self.query.items.len == 0) return .idle;
                self.query.clearRetainingCapacity();
                return self.edited();
            },
            .backspace => {
                if (self.query.items.len == 0) return .idle;
                self.query.items.len = lastCodePointStart(self.query.items);
                return self.edited();
            },
            .char => |ch| {
                if (ch >= '1' and ch <= '9' and self.numericEnabled()) {
                    const n: usize = @intCast(ch - '0');
                    if (n <= @min(self.model.rowCount(), appconfig.numeric_shortcut_max)) {
                        self.model.selected = @intCast(n - 1);
                        return .accept;
                    }
                }
                var buf: [4]u8 = undefined;
                const len = std.unicode.utf8Encode(ch, &buf) catch return .idle;
                try self.query.appendSlice(allocator, buf[0..len]);
                return self.edited();
            },
        }
    }

    /// what accepting prints: the selected row, else the typed query when custom
    /// selection is on; null when there is nothing to accept
    pub fn pick(self: *Session, arena: std.mem.Allocator) ?[]const u8 {
        return switch (accept.decide(arena, &self.model, false, self.accept_custom_selection, self.query.items, .{})) {
            .ignore => null,
            .output => |out| if (out.output.len == 0) null else out.output,
        };
    }
};

/// where the last code point of non-empty `text` starts; a stray continuation byte counts as one
fn lastCodePointStart(text: []const u8) usize {
    var start = text.len - 1;
    while (start > 0 and text.len - start < 4 and text[start] & 0xc0 == 0x80) start -= 1;
    const len = std.unicode.utf8ByteSequenceLength(text[start]) catch return text.len - 1;
    return if (start + len == text.len) start else text.len - 1;
}

/// DECSET 1049, the alternate screen less and vim use: leaving it brings back
/// what was there before the menu
const screen_enter = "\x1b[?1049h";
/// also turns autowrap back on (a kill can land mid-render) and clears first, for
/// terminals with the alternate screen turned off
const screen_leave = autowrap_on ++ "\x1b[2J\x1b[H\x1b[?1049l";

/// what closing has to undo; globals so a signal handler can reach them
var restore_fd: std.posix.fd_t = -1;
var restore_term: std.posix.termios = undefined;
var on_alt_screen: std.atomic.Value(bool) = .init(false);

/// the flag and the screen change together: a kill in between would clear the
/// screen being preserved
fn enterScreen(tty: *std.Io.File) !void {
    const mask = blockKillSignals();
    defer setSignalMask(mask);
    on_alt_screen.store(true, .seq_cst);
    try io_compat.filePrint(tty, screen_enter, .{});
}

/// leaves the alternate screen if on it and puts the tty modes back. Only calls
/// that are safe in a signal handler; running it twice is harmless
fn restoreTty() void {
    // a second signal must not end the process while the first write is stuck
    const mask = blockKillSignals();
    defer setSignalMask(mask);
    if (on_alt_screen.swap(false, .seq_cst)) _ = std.c.write(restore_fd, screen_leave, screen_leave.len);
    std.posix.tcsetattr(restore_fd, .NOW, restore_term) catch {};
}

/// the catchable signals that end a terminal program: hangup, kill, and INT/QUIT
/// sent from outside (the keys arrive as bytes in raw mode)
const kill_signals = [_]std.posix.SIG{ .HUP, .INT, .QUIT, .TERM };

fn onKillSignal(sig: std.posix.SIG) callconv(.c) void {
    restoreTty();
    // die of the same signal, so the caller sees how the menu ended; it is
    // blocked until this handler returns
    std.posix.sigaction(sig, &signalAction(std.posix.SIG.DFL), null);
    _ = std.c.raise(sig);
}

/// returns the mask to restore
fn blockKillSignals() std.posix.sigset_t {
    var set = std.posix.sigemptyset();
    for (kill_signals) |sig| std.posix.sigaddset(&set, sig);
    var old: std.posix.sigset_t = undefined;
    std.posix.sigprocmask(std.posix.SIG.BLOCK, &set, &old);
    return old;
}

fn setSignalMask(mask: std.posix.sigset_t) void {
    std.posix.sigprocmask(std.posix.SIG.SETMASK, &mask, null);
}

fn signalAction(handler: ?std.posix.Sigaction.handler_fn) std.posix.Sigaction {
    return .{ .handler = .{ .handler = handler }, .mask = std.posix.sigemptyset(), .flags = 0 };
}

/// returns the previous actions; an ignored signal (nohup) stays ignored
fn catchKillSignals() [kill_signals.len]std.posix.Sigaction {
    var old: [kill_signals.len]std.posix.Sigaction = undefined;
    for (kill_signals, &old) |sig, *previous| {
        std.posix.sigaction(sig, null, previous);
        if (previous.handler.handler != std.posix.SIG.IGN) std.posix.sigaction(sig, &signalAction(onKillSignal), null);
    }
    return old;
}

fn releaseKillSignals(old: [kill_signals.len]std.posix.Sigaction) void {
    for (kill_signals, old) |sig, previous| std.posix.sigaction(sig, &previous, null);
}

fn enableRawMode(fd: std.posix.fd_t, term: std.posix.termios) !void {
    var raw = term;

    raw.iflag.BRKINT = false;
    raw.iflag.ICRNL = false;
    raw.iflag.INPCK = false;
    raw.iflag.ISTRIP = false;
    raw.iflag.IXON = false;
    raw.iflag.INLCR = false;
    raw.iflag.IGNCR = false;
    raw.iflag.PARMRK = false;

    raw.oflag.OPOST = false;

    raw.lflag.ECHO = false;
    raw.lflag.ECHONL = false;
    raw.lflag.ICANON = false;
    raw.lflag.ISIG = false;
    raw.lflag.IEXTEN = false;

    raw.cflag.PARENB = false;
    raw.cflag.CSIZE = .CS8;

    raw.cc[@backingInt(std.posix.V.MIN)] = 1;
    raw.cc[@backingInt(std.posix.V.TIME)] = 0;

    try std.posix.tcsetattr(fd, .NOW, raw);
}

/// DECAWM, understood by every terminal in use; it also copes with wide characters
const autowrap_off = "\x1b[?7l";
const autowrap_on = "\x1b[?7h";

fn render(tty: *std.Io.File, prompt: [:0]const u8, ui: *Session) !void {
    try io_compat.filePrint(tty, "\x1b[2J\x1b[H", .{});
    try io_compat.filePrint(tty, "{f}: {f}\r\n", .{ printable(prompt), printable(ui.query.items) });
    // rows are counted as one line each: cut long ones at the edge instead of
    // wrapping, which scrolled the query and selection off the screen
    try io_compat.filePrint(tty, autowrap_off, .{});
    defer io_compat.filePrint(tty, autowrap_on, .{}) catch {};
    try io_compat.filePrint(tty, "--------------------------------\r\n", .{});

    const numeric_enabled = ui.numericEnabled();
    const selected = ui.model.selectedRow();
    const count = ui.model.rowCount();
    // the header, two rules and the line after them; the rest shows the rows
    // around the selection
    const size = ttySize(tty.handle);
    const header = headerLines(prompt, ui.query.items, size.cols);
    const visible = @max(1, size.rows -| (header + 3));
    ui.page_size = @min(visible, 1000);
    const first = windowStart(selected, count, visible);
    for (first..@min(count, first + visible)) |row| {
        const marker = if (selected == row) "> " else "  ";
        const label = printable(ui.model.rowLabel(row));
        if (numeric_enabled and row < appconfig.numeric_shortcut_max) {
            try io_compat.filePrint(tty, "{s}{d}. {f}\r\n", .{ marker, row + 1, label });
        } else {
            try io_compat.filePrint(tty, "{s}{f}\r\n", .{ marker, label });
        }
    }

    if (ui.model.rowCount() == 0) {
        try io_compat.filePrint(tty, "(no matches)\r\n", .{});
    }
    try io_compat.filePrint(tty, "--------------------------------\r\n", .{});
}

const TtySize = struct { rows: usize, cols: usize };

/// terminal size, unbounded where the tty does not say
fn ttySize(fd: std.posix.fd_t) TtySize {
    const unbounded = std.math.maxInt(usize);
    var ws: std.posix.winsize = undefined;
    if (std.c.ioctl(fd, @intCast(std.c.T.IOCGWINSZ), &ws) != 0) return .{ .rows = unbounded, .cols = unbounded };
    return .{
        .rows = if (ws.row == 0) unbounded else ws.row,
        .cols = if (ws.col == 0) unbounded else ws.col,
    };
}

/// screen lines of the "prompt: query" header, which wraps so that typing stays
/// visible. Code points from U+1100 up count as two cells: too many only costs a row.
fn headerLines(prompt: []const u8, query: []const u8, cols: usize) usize {
    var cells: usize = 2; // ": "
    for ([_][]const u8{ prompt, query }) |text| {
        var i: usize = 0;
        while (i < text.len) {
            // an invalid byte prints as one '?'
            const len = std.unicode.utf8ByteSequenceLength(text[i]) catch 1;
            const sequence = text[i..@min(text.len, i + len)];
            const cp: u21 = if (sequence.len == len) std.unicode.utf8Decode(sequence) catch '?' else '?';
            cells += if (cp >= 0x1100) 2 else 1;
            i += sequence.len;
        }
    }
    return std.math.divCeil(usize, cells, cols) catch 1;
}

test headerLines {
    try std.testing.expectEqual(@as(usize, 1), headerLines("Search", "", 40));
    try std.testing.expectEqual(@as(usize, 1), headerLines("Search", &@as([32]u8, @splat('a')), 40));
    try std.testing.expectEqual(@as(usize, 2), headerLines("Search", &@as([33]u8, @splat('a')), 40));
    try std.testing.expectEqual(@as(usize, 2), headerLines("Search", "\u{65E5}\u{65E5}\u{65E5}\u{65E5}\u{65E5}\u{65E5}\u{65E5}\u{65E5}\u{65E5}\u{65E5}\u{65E5}\u{65E5}\u{65E5}\u{65E5}\u{65E5}\u{65E5}\u{65E5}", 40));
    try std.testing.expectEqual(@as(usize, 1), headerLines("Search", &@as([99]u8, @splat('a')), std.math.maxInt(usize)));
}

/// first row drawn when `visible` rows fit: the top, or scrolled so the selection is the last drawn
pub fn windowStart(selected: ?usize, count: usize, visible: usize) usize {
    const row = selected orelse return 0;
    if (count <= visible or row < visible) return 0;
    return row + 1 - visible;
}

test windowStart {
    try std.testing.expectEqual(@as(usize, 0), windowStart(null, 100, 10));
    try std.testing.expectEqual(@as(usize, 0), windowStart(9, 100, 10));
    try std.testing.expectEqual(@as(usize, 1), windowStart(10, 100, 10));
    try std.testing.expectEqual(@as(usize, 90), windowStart(99, 100, 10));
    try std.testing.expectEqual(@as(usize, 0), windowStart(4, 5, 10));
}

/// labels come from stdin, so escape sequences in them must not reach the tty
/// as live control codes (cursor moves, title or clipboard writes)
fn printable(text: []const u8) std.fmt.Alt([]const u8, formatPrintable) {
    return .{ .data = text };
}

/// C0, DEL and C1 controls, and bytes that are not UTF-8, print as '?'
fn formatPrintable(text: []const u8, writer: *std.Io.Writer) std.Io.Writer.Error!void {
    var i: usize = 0;
    while (i < text.len) {
        const len = std.unicode.utf8ByteSequenceLength(text[i]) catch 0;
        const sequence = text[i..@min(text.len, i + len)];
        const cp = if (len == 0 or sequence.len < len) null else std.unicode.utf8Decode(sequence) catch null;
        if (cp == null) {
            try writer.writeByte('?');
            i += 1;
            continue;
        }
        if (cp.? < 0x20 or (cp.? >= 0x7f and cp.? < 0xa0)) {
            try writer.writeByte('?');
        } else {
            try writer.writeAll(sequence);
        }
        i += sequence.len;
    }
}

test printable {
    try std.testing.expectFmt("a?]52;c;eA==?b", "{f}", .{printable("a\x1b]52;c;eA==\x07b")});
    try std.testing.expectFmt("caf\xc3\xa9", "{f}", .{printable("caf\xc3\xa9")});
    // C1 controls (U+0080..U+009F) act like Esc sequences on some terminals: CSI, OSC, ST
    try std.testing.expectFmt("a?2Jb?52;c;eA==?", "{f}", .{printable("a\xc2\x9b2Jb\xc2\x9d52;c;eA==\xc2\x9c")});
    // bytes that are not UTF-8 are not passed through raw either
    try std.testing.expectFmt("?x??\xe6\x9d\xb1", "{f}", .{printable("\x9bx\xe6\x9d\xe6\x9d\xb1")});
    try std.testing.expectFmt("a?b??", "{f}", .{printable("a\xffb\xe9\xe6")});
}

/// bytes as they arrive; a gap (`timeout`) is where a timed read gets nothing
const FakeSource = struct {
    bytes: []const u8,
    pos: usize = 0,

    const timeout: u8 = 0xff;

    /// the byte just read goes back
    fn unread(self: *FakeSource, _: u8) void {
        self.pos -= 1;
    }

    fn byte(self: *FakeSource) !u8 {
        while (self.pos < self.bytes.len) {
            const b = self.bytes[self.pos];
            self.pos += 1;
            if (b != timeout) return b;
        }
        return error.EndOfStream;
    }

    fn byteWithin(self: *FakeSource, _: i32) !?u8 {
        if (self.pos >= self.bytes.len) return null;
        const b = self.bytes[self.pos];
        self.pos += 1;
        return if (b == timeout) null else b;
    }
};

fn expectKeys(bytes: []const u8, expected: []const Key) !void {
    var source = FakeSource{ .bytes = bytes };
    for (expected) |want| try std.testing.expectEqual(want, try decodeKey(&source));
    try std.testing.expectError(error.EndOfStream, decodeKey(&source));
}

test "decodeKey reads arrows instead of typing them" {
    try expectKeys("\x1b[A\x1b[B", &.{ .up, .down });
    try expectKeys("\x1bOA\x1bOB", &.{ .up, .down });
    // modified arrows still move; other CSI keys do nothing
    try expectKeys("\x1b[1;5A\x1b[3~\x1b[C", &.{ .up, .none, .none });
    try expectKeys("\t\x1b[Z\x0e\x10", &.{ .down, .up, .down, .up });
    try expectKeys("a\r\x7f", &.{ .{ .char = 'a' }, .enter, .backspace });
}

test "decodeKey reads Ctrl+L, Home, End and PageUp/PageDown" {
    // Ctrl+L clears the query, like the GUI
    try expectKeys("\x0c", &.{.clear_query});
    // CSI 1~/4~/7~/8~ and H/F are Home/End; modified forms do nothing
    try expectKeys("\x1b[1~\x1b[4~\x1b[7~\x1b[8~\x1b[H\x1b[F", &.{ .home, .end, .home, .end, .home, .end });
    try expectKeys("\x1bOH\x1bOF", &.{ .home, .end });
    try expectKeys("\x1b[5~\x1b[6~\x1b[1;5H", &.{ .page_up, .page_down, .none });
    // Delete/Insert and other tilde keys have no binding (append-only query)
    try expectKeys("\x1b[3~\x1b[2~\x1b[200~", &.{ .none, .none, .none });
    // more parameter bytes than kept: arrows still work, the rest is unbound
    try expectKeys("\x1b[000000000A\x1b[000000000H\x1b[0000000005~", &.{ .up, .none, .none });
}

test "decodeKey cancels on a bare Esc and Ctrl-C" {
    try expectKeys("\x1b", &.{.cancel});
    try expectKeys("\x1b\xffa", &.{ .cancel, .{ .char = 'a' } });
    try expectKeys("\x1b\x1b", &.{.cancel});
    try expectKeys("\x03", &.{.cancel});
    // Alt+key has no binding and is not typed
    try expectKeys("\x1bx", &.{.none});
    // a truncated sequence is dropped, not typed
    try expectKeys("\x1b[\xff1", &.{ .none, .{ .char = '1' } });
    try expectKeys("\x1bO\xffA", &.{ .none, .{ .char = 'A' } });
    // an endless CSI stops at its cap; the rest arrives as keys
    try expectKeys("\x1b[0000000000000000A", &.{ .none, .{ .char = 'A' } });
}

fn testSession(allocator: std.mem.Allocator, labels: []const [:0]const u8, config: appconfig.Config) !Session {
    const items = try allocator.alloc(menu.MenuItem, labels.len);
    for (labels, 0..) |label, idx| items[idx] = .{ .label = label, .index = idx, .icon = null };
    return Session.init(allocator, items, config);
}

fn typeText(ui: *Session, allocator: std.mem.Allocator, text: []const u8) !void {
    for (text) |ch| try std.testing.expectEqual(Session.Step.redraw, try ui.handle(allocator, .{ .char = ch }));
}

test "render keeps every row on one screen line" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const scratch = try test_env.Scratch.init(allocator, "terminal-render");
    defer scratch.deinit();
    var ui = try testSession(allocator, &.{"long"}, appconfig.defaults());
    defer ui.deinit(allocator);

    const path = try scratch.path("/tty");
    var out = try io_compat.createFileAbsolute(path, .{});
    try render(&out, "Search", &ui);
    io_compat.closeFile(out);

    const file = try io_compat.openFileAbsolute(path, .{});
    defer io_compat.closeFile(file);
    const drawn = try io_compat.readAllFile(allocator, file, 4096);
    const off = std.mem.indexOf(u8, drawn, autowrap_off).?;
    const row = std.mem.indexOf(u8, drawn, "long").?;
    try std.testing.expect(off < row);
    try std.testing.expect(std.mem.endsWith(u8, drawn, autowrap_on));
}

test "Session arrows move the selection and Enter prints it" {
    const allocator = std.testing.allocator;
    var ui = try testSession(allocator, &.{ "alpha", "beta", "gamma" }, appconfig.defaults());
    defer ui.deinit(allocator);

    try std.testing.expectEqual(Session.Step.redraw, try ui.handle(allocator, .down));
    try std.testing.expectEqual(Session.Step.redraw, try ui.handle(allocator, .down));
    try std.testing.expectEqualStrings("gamma", ui.pick(allocator).?);
    // wraps like the GUI
    _ = try ui.handle(allocator, .down);
    try std.testing.expectEqualStrings("alpha", ui.pick(allocator).?);
    _ = try ui.handle(allocator, .up);
    try std.testing.expectEqualStrings("gamma", ui.pick(allocator).?);
    try std.testing.expectEqual(Session.Step.accept, try ui.handle(allocator, .enter));
    try std.testing.expectEqual(Session.Step.cancel, try ui.handle(allocator, .cancel));
    try std.testing.expectEqual(Session.Step.idle, try ui.handle(allocator, .none));
}

test "Session digits pick while hints show and type otherwise" {
    const allocator = std.testing.allocator;
    var ui = try testSession(allocator, &.{ "one", "two", "three" }, appconfig.defaults());
    defer ui.deinit(allocator);

    try std.testing.expect(ui.numericEnabled());
    try std.testing.expectEqual(Session.Step.accept, try ui.handle(allocator, .{ .char = '2' }));
    try std.testing.expectEqualStrings("two", ui.pick(allocator).?);

    // past the last row the digit is typed
    try std.testing.expectEqual(Session.Step.redraw, try ui.handle(allocator, .{ .char = '7' }));
    try std.testing.expectEqualStrings("7", ui.query.items);
    // a query ending in a digit turns the hints off, so the next digit types too
    try std.testing.expect(!ui.numericEnabled());
    try std.testing.expectEqual(Session.Step.redraw, try ui.handle(allocator, .{ .char = '1' }));
    try std.testing.expectEqualStrings("71", ui.query.items);
}

test "Session digits type when numeric selection is off" {
    const allocator = std.testing.allocator;
    var config = appconfig.defaults();
    config.numeric_selection_mode = .off;
    var ui = try testSession(allocator, &.{ "a1", "b2" }, config);
    defer ui.deinit(allocator);

    try typeText(&ui, allocator, "2");
    try std.testing.expectEqualStrings("b2", ui.pick(allocator).?);
}

test "Session ranks with the configured search method" {
    const allocator = std.testing.allocator;
    const labels = [_][:0]const u8{ "xbrowser", "Brave" };

    var fuzzy = try testSession(allocator, &labels, appconfig.defaults());
    defer fuzzy.deinit(allocator);
    try typeText(&fuzzy, allocator, "brv");
    try std.testing.expectEqual(@as(usize, 1), fuzzy.model.rowCount());
    try std.testing.expectEqualStrings("Brave", fuzzy.pick(allocator).?);

    var config = appconfig.defaults();
    config.search.method = .direct;
    var direct = try testSession(allocator, &labels, config);
    defer direct.deinit(allocator);
    try typeText(&direct, allocator, "brv");
    try std.testing.expectEqual(@as(usize, 0), direct.model.rowCount());
}

test "Session backspace, initial query and custom selection" {
    const allocator = std.testing.allocator;
    var config = appconfig.defaults();
    config.initial_query = "zz";
    var ui = try testSession(allocator, &.{ "Alpha", "beta" }, config);
    defer ui.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 0), ui.model.rowCount());
    try std.testing.expectEqualStrings("zz", ui.pick(allocator).?);
    ui.accept_custom_selection = false;
    try std.testing.expect(ui.pick(allocator) == null);

    _ = try ui.handle(allocator, .backspace);
    _ = try ui.handle(allocator, .backspace);
    try std.testing.expectEqual(Session.Step.idle, try ui.handle(allocator, .backspace));
    try std.testing.expectEqualStrings("Alpha", ui.pick(allocator).?);
    try typeText(&ui, allocator, "ET");
    try std.testing.expectEqualStrings("beta", ui.pick(allocator).?);
}

test "Session Home, End, PageUp/Down and Ctrl+L mirror the GUI keys" {
    const allocator = std.testing.allocator;
    const labels = [_][:0]const u8{ "r1", "r2", "r3", "r4", "r5", "r6" };
    var ui = try testSession(allocator, &labels, appconfig.defaults());
    defer ui.deinit(allocator);
    ui.page_size = 2;

    _ = try ui.handle(allocator, .end);
    try std.testing.expectEqualStrings("r6", ui.pick(allocator).?);
    _ = try ui.handle(allocator, .page_up);
    try std.testing.expectEqualStrings("r4", ui.pick(allocator).?);
    _ = try ui.handle(allocator, .page_up);
    _ = try ui.handle(allocator, .page_up);
    // clamped at the first row, like the GUI page moves
    try std.testing.expectEqualStrings("r1", ui.pick(allocator).?);
    try std.testing.expect(ui.model.moved);
    _ = try ui.handle(allocator, .home);
    try std.testing.expectEqual(@as(isize, 0), ui.model.selected);
    _ = try ui.handle(allocator, .page_down);
    try std.testing.expectEqualStrings("r3", ui.pick(allocator).?);

    // Ctrl+L clears the query and re-filters; on an empty query it idles
    try typeText(&ui, allocator, "r");
    try std.testing.expectEqual(Session.Step.redraw, try ui.handle(allocator, .clear_query));
    try std.testing.expectEqualStrings("", ui.query.items);
    try std.testing.expectEqual(@as(usize, 6), ui.model.rowCount());
    try std.testing.expectEqual(Session.Step.idle, try ui.handle(allocator, .clear_query));
    try std.testing.expectEqual(Session.Step.idle, try ui.handle(allocator, .clear_query));
}

test "Session paging keys idle on an empty list" {
    const allocator = std.testing.allocator;
    var ui = try testSession(allocator, &.{}, appconfig.defaults());
    defer ui.deinit(allocator);
    for ([_]Key{ .home, .end, .page_up, .page_down }) |key| {
        try std.testing.expectEqual(Session.Step.idle, try ui.handle(allocator, key));
    }
    try std.testing.expect(!ui.model.moved);
}

test "Session restores the cached query and auto-accept waits for an edit" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const scratch = try test_env.Scratch.init(allocator, "terminal-cache");
    defer scratch.deinit();
    const guard = try test_env.Guard.init(allocator, &.{"XDG_CACHE_HOME"});
    defer guard.restore();
    test_env.set("XDG_CACHE_HOME", scratch.root);
    try cache.save(allocator, "work", .{ .last_query = "alph", .last_selection = "alpha", .last_selection_time = 1 });

    var config = appconfig.defaults();
    config.menu_id = "work";
    config.auto_accept = true;
    var ui = try testSession(allocator, &.{ "alpha", "beta" }, config);
    defer ui.deinit(allocator);
    try std.testing.expectEqualStrings("alph", ui.query.items);
    try std.testing.expect(ui.queryRestored());
    // a restored singleton never auto-accepts until the user edits
    try std.testing.expect(!ui.shouldAutoAccept());
    _ = try ui.handle(allocator, .backspace);
    try std.testing.expect(!ui.queryRestored());
    try std.testing.expect(ui.shouldAutoAccept());
    // the edit itself accepts when the match stays a singleton
    var ui2 = try testSession(allocator, &.{ "alpha", "beta" }, config);
    defer ui2.deinit(allocator);
    try std.testing.expectEqual(Session.Step.accept, try ui2.handle(allocator, .backspace));
}

test "Session auto-accepts a singleton from a typed query and saves cache on accept" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const scratch = try test_env.Scratch.init(allocator, "terminal-auto");
    defer scratch.deinit();
    const guard = try test_env.Guard.init(allocator, &.{"XDG_CACHE_HOME"});
    defer guard.restore();
    test_env.set("XDG_CACHE_HOME", scratch.root);

    var config = appconfig.defaults();
    config.menu_id = "work";
    config.auto_accept = true;
    var ui = try testSession(allocator, &.{ "alpha", "beta" }, config);
    defer ui.deinit(allocator);
    try std.testing.expect(!ui.shouldAutoAccept());
    try std.testing.expectEqual(Session.Step.redraw, try ui.handle(allocator, .{ .char = 'a' }));
    // "al" leaves a singleton: the edit itself accepts
    try std.testing.expectEqual(Session.Step.accept, try ui.handle(allocator, .{ .char = 'l' }));
    try std.testing.expectEqual(@as(usize, 1), ui.model.rowCount());

    ui.saveCache(allocator, ui.pick(allocator).?);
    const loaded = (try cache.load(allocator, "work")).?;
    try std.testing.expectEqualStrings("al", loaded.last_query);
    try std.testing.expectEqualStrings("alpha", loaded.last_selection);
}

test "Session never auto-accepts a typo suggestion" {
    const allocator = std.testing.allocator;
    var config = appconfig.defaults();
    config.auto_accept = true;
    config.initial_query = "safarj";
    var ui = try testSession(allocator, &.{ "Safari", "Notes" }, config);
    defer ui.deinit(allocator);
    // the suggestion is listed, and Enter still takes it
    try std.testing.expectEqual(@as(usize, 1), ui.model.rowCount());
    try std.testing.expect(!ui.shouldAutoAccept());
    try std.testing.expectEqualStrings("Safari", ui.pick(allocator).?);
    // correcting the typo makes it a real match
    try std.testing.expectEqual(Session.Step.accept, try ui.handle(allocator, .backspace));
}

test "Session pick prints the raw label bytes, NUL included" {
    const allocator = std.testing.allocator;
    var ui = try testSession(allocator, &.{"a\x00b"}, appconfig.defaults());
    defer ui.deinit(allocator);
    try std.testing.expectEqualStrings("a\x00b", ui.pick(allocator).?);
}

test "Session with no rows ignores arrows and has nothing to accept" {
    const allocator = std.testing.allocator;
    var ui = try testSession(allocator, &.{}, appconfig.defaults());
    defer ui.deinit(allocator);

    try std.testing.expectEqual(Session.Step.idle, try ui.handle(allocator, .down));
    try std.testing.expectEqual(Session.Step.idle, try ui.handle(allocator, .up));
    // custom selection is on, but an empty query is not a pick
    try std.testing.expect(ui.pick(allocator) == null);
}

test "Session numeric mode on caps digit picks at nine rows" {
    const allocator = std.testing.allocator;
    var config = appconfig.defaults();
    config.numeric_selection_mode = .on;
    var ui = try testSession(allocator, &.{ "r1", "r2", "r3", "r4", "r5", "r6", "r7", "r8", "r9", "r10", "r11" }, config);
    defer ui.deinit(allocator);

    try std.testing.expect(ui.numericEnabled());
    try std.testing.expectEqual(Session.Step.accept, try ui.handle(allocator, .{ .char = '9' }));
    try std.testing.expectEqualStrings("r9", ui.pick(allocator).?);
}

test "decodeKey assembles UTF-8 into code points" {
    try expectKeys("caf\xc3\xa9", &.{ .{ .char = 'c' }, .{ .char = 'a' }, .{ .char = 'f' }, .{ .char = 0xe9 } });
    try expectKeys("\xe6\x9d\xb1\xf0\x9f\x98\x80", &.{ .{ .char = 0x6771 }, .{ .char = 0x1f600 } });
    // stray continuation, invalid leads, overlong and surrogate forms are dropped
    try expectKeys("\x80\xc0\xf5a", &.{ .none, .none, .none, .{ .char = 'a' } });
    try expectKeys("\xe0\x80\x80\xed\xa0\x80", &.{ .none, .none });
    // a lead byte cut off by a gap is dropped; what follows is read normally
    try expectKeys("\xc3\xffb", &.{ .none, .{ .char = 'b' } });
    // a lead byte followed by a non-continuation byte keeps that byte as its own key
    try expectKeys("\xc3b\xe6\x9d\x1b", &.{ .none, .{ .char = 'b' }, .none, .cancel });
}

fn typeBytes(ui: *Session, allocator: std.mem.Allocator, bytes: []const u8) !void {
    var source = FakeSource{ .bytes = bytes };
    while (source.pos < bytes.len) _ = try ui.handle(allocator, try decodeKey(&source));
}

test "Session types non-ASCII queries" {
    const allocator = std.testing.allocator;
    var ui = try testSession(allocator, &.{ "caf\xc3\xa9", "na\xc3\xafve", "\xe6\x9d\xb1\xe4\xba\xac" }, appconfig.defaults());
    defer ui.deinit(allocator);

    try typeBytes(&ui, allocator, "\xe6\x9d\xb1");
    try std.testing.expectEqualStrings("\xe6\x9d\xb1", ui.query.items);
    try std.testing.expectEqual(@as(usize, 1), ui.model.rowCount());
    try std.testing.expectEqualStrings("\xe6\x9d\xb1\xe4\xba\xac", ui.pick(allocator).?);

    _ = try ui.handle(allocator, .backspace);
    try typeBytes(&ui, allocator, "\xc3\xa9");
    try std.testing.expectEqualStrings("caf\xc3\xa9", ui.pick(allocator).?);
}

test "Session backspace removes a whole code point" {
    const allocator = std.testing.allocator;
    var config = appconfig.defaults();
    config.initial_query = "na\xc3\xaf";
    var ui = try testSession(allocator, &.{"na\xc3\xafve"}, config);
    defer ui.deinit(allocator);

    _ = try ui.handle(allocator, .backspace);
    try std.testing.expectEqualStrings("na", ui.query.items);
}

test "lastCodePointStart steps over whole code points" {
    try std.testing.expectEqual(@as(usize, 3), lastCodePointStart("\xe6\x9d\xb1\xe4\xba\xac"));
    try std.testing.expectEqual(@as(usize, 1), lastCodePointStart("a\xf0\x9f\x98\x80"));
    try std.testing.expectEqual(@as(usize, 1), lastCodePointStart("ab"));
    // invalid UTF-8 (stray continuation, cut-off sequence) goes a byte at a time
    try std.testing.expectEqual(@as(usize, 1), lastCodePointStart("a\x80"));
    try std.testing.expectEqual(@as(usize, 2), lastCodePointStart("a\xe6\x9d"));
    try std.testing.expectEqual(@as(usize, 0), lastCodePointStart("\x80"));
}
