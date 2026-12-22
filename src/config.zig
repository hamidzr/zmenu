const std = @import("std");
const search = @import("search.zig");

pub const Color = struct {
    r: f64,
    g: f64,
    b: f64,
    a: f64,
};

pub const numeric_shortcut_max: usize = 9;

pub const NumericSelectionMode = enum {
    off,
    on,
    auto,
};

fn queryEndsWithDigit(query: []const u8) bool {
    if (query.len == 0) return false;
    return std.ascii.isDigit(query[query.len - 1]);
}

pub fn numericSelectionEnabledForMode(mode: NumericSelectionMode, filtered_count: usize, query: []const u8) bool {
    if (queryEndsWithDigit(query)) return false;
    return switch (mode) {
        .off => false,
        .on => true,
        .auto => filtered_count <= numeric_shortcut_max,
    };
}

pub const Config = struct {
    title: [:0]const u8,
    placeholder: [:0]const u8,
    menu_id: [:0]const u8,
    initial_query: [:0]const u8,
    /// with a menu id and no initial query, start from the cached last query
    restore_query: bool,
    search: search.Options,
    terminal_mode: bool,
    follow_stdin: bool,
    ipc_only: bool,
    unique: bool,
    auto_accept: bool,
    accept_custom_selection: bool,
    window_width: f64,
    window_height: f64,
    max_width: f64,
    max_height: f64,
    field_height: f64,
    padding: f64,
    numeric_selection_mode: NumericSelectionMode,
    numeric_column_width: f64,
    show_icons: bool,
    icon_column_width: f64,
    row_height: f64,
    alternate_rows: bool,
    background_color: ?Color,
    list_background_color: ?Color,
    field_background_color: ?Color,
    text_color: ?Color,
    secondary_text_color: ?Color,
    selection_color: ?Color,
    corner_radius: f64,
    vibrancy: bool,
    render_bench: bool,
    startup_profile: bool,
    /// opt-in anonymous usage counts, see usage.zig
    share_usage: bool,

    pub fn hasNumericSelectionColumn(self: Config) bool {
        return self.numeric_selection_mode != .off;
    }

    /// GUI shortcuts are Cmd+digit, which never collide with typing, so `auto`
    /// behaves like `on` there; the count and trailing-digit rules only apply to
    /// terminal mode, where plain digits select
    /// Typed text is a selection of its own unless custom selection is off, and
    /// queries of several words are usually meant as typed.
    pub fn searchOptions(self: Config) search.Options {
        var options = self.search;
        options.phrase_suggestions = self.ipc_only or !self.accept_custom_selection;
        return options;
    }

    pub fn commandShortcutsEnabled(self: Config) bool {
        return self.numeric_selection_mode != .off;
    }
};

test "gui command shortcuts are on unless the mode is off" {
    var config = defaults();
    config.numeric_selection_mode = .auto;
    try std.testing.expect(config.commandShortcutsEnabled());
    config.numeric_selection_mode = .on;
    try std.testing.expect(config.commandShortcutsEnabled());
    config.numeric_selection_mode = .off;
    try std.testing.expect(!config.commandShortcutsEnabled());
}

pub fn defaults() Config {
    return .{
        .title = "gmenu",
        .placeholder = "Search",
        .menu_id = "",
        .initial_query = "",
        .restore_query = true,
        .search = .{
            .method = .fuzzy,
            .preserve_order = false,
            .limit = 0,
            .levenshtein_fallback = true,
        },
        .terminal_mode = false,
        .follow_stdin = false,
        .ipc_only = false,
        .unique = false,
        .auto_accept = false,
        .accept_custom_selection = true,
        .window_width = 800,
        .window_height = 450,
        .max_width = 1920,
        .max_height = 1080,
        .field_height = 44,
        .padding = 14,
        .numeric_selection_mode = .auto,
        .numeric_column_width = 40,
        .show_icons = false,
        .icon_column_width = 46,
        .row_height = 34,
        .alternate_rows = false,
        // null means a dynamic system color that follows Light/Dark and the accent
        .background_color = null,
        .list_background_color = null,
        .field_background_color = null,
        .text_color = null,
        .secondary_text_color = null,
        .selection_color = null,
        .corner_radius = 14.0,
        .vibrancy = true,
        .render_bench = false,
        .startup_profile = false,
        .share_usage = false,
    };
}
