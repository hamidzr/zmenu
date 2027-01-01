pub const SearchMethod = enum {
    direct,
    fuzzy,
    fuzzy1,
    fuzzy3,
    default,
};

pub const Options = struct {
    method: SearchMethod = .fuzzy,
    preserve_order: bool = false,
    limit: usize = 0,
    levenshtein_fallback: bool = true,
    /// suggest for a typo in a query of several words too; off where the typed
    /// text has a use of its own, which a suggestion would take Enter from
    phrase_suggestions: bool = true,
};

pub const Match = struct {
    index: usize,
    score: i32,
    /// a typo suggestion: a guess, not text the query matched
    suggested: bool = false,
    /// a status row to list after the other matches (`isNotice`)
    notice: bool = false,
};

/// What an item's kind means for ranking: a window's subtitle names its app,
/// and a client's status or warning row is a notice, not something to open.
pub const Role = enum { plain, window, notice };

/// The text an item is searched by, all folded (see fold.zig). Subtitle and
/// keywords are empty when the item has none.
pub const Doc = struct {
    label: []const u8,
    subtitle: []const u8 = "",
    keywords: []const u8 = "",
    role: Role = .plain,
    /// label, subtitle and keywords in one string, for the methods that match
    /// a single text (everything but the default fuzzy one)
    haystack: []const u8,
};
