//! Version string for `--version`, computed by build.zig from the build.zig.zon version and
//! `git describe --tags --match v<version> --long --always --dirty --abbrev=7`.
//! A clean checkout at the release tag (or a tarball with no git) prints the plain release
//! version; anything else gets semver build metadata so post-release builds are distinguishable.
const std = @import("std");

/// `describe` is git's trimmed stdout, or empty when git is unavailable or failed.
pub fn fromDescribe(allocator: std.mem.Allocator, version: []const u8, describe: []const u8) ![]const u8 {
    if (describe.len == 0) return version;

    const dirty_suffix = "-dirty";
    const dirty = std.mem.endsWith(u8, describe, dirty_suffix);
    const rest = if (dirty) describe[0 .. describe.len - dirty_suffix.len] else describe;
    const dirty_meta: []const u8 = if (dirty) ".dirty" else "";

    // "v<version>-<count>-g<sha>": the release tag is an ancestor of HEAD
    if (rest.len > version.len + 1 and rest[0] == 'v' and std.mem.startsWith(u8, rest[1..], version) and
        rest[1 + version.len] == '-')
    {
        const tail = rest[2 + version.len ..];
        if (std.mem.indexOf(u8, tail, "-g")) |sep| {
            const count = tail[0..sep];
            const sha = tail[sep + 2 ..];
            if (std.mem.eql(u8, count, "0") and !dirty) return version;
            return std.fmt.allocPrint(allocator, "{s}+{s}.g{s}{s}", .{ version, count, sha, dirty_meta });
        }
    }

    // "<sha>": no matching release tag yet (for example .version bumped before tagging)
    return std.fmt.allocPrint(allocator, "{s}+g{s}{s}", .{ version, rest, dirty_meta });
}

fn expectVersion(expected: []const u8, describe: []const u8) !void {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualStrings(expected, try fromDescribe(arena.allocator(), "0.1.0", describe));
}

test "release tag or no git prints the plain version" {
    try expectVersion("0.1.0", "");
    try expectVersion("0.1.0", "v0.1.0-0-g5afd330");
}

test "commits after the release tag add count and sha" {
    try expectVersion("0.1.0+19.g5afd330", "v0.1.0-19-g5afd330");
    try expectVersion("0.1.0+19.g5afd330.dirty", "v0.1.0-19-g5afd330-dirty");
    try expectVersion("0.1.0+0.g5afd330.dirty", "v0.1.0-0-g5afd330-dirty");
}

test "no matching release tag adds the sha" {
    try expectVersion("0.1.0+g5afd330", "5afd330");
    try expectVersion("0.1.0+g5afd330.dirty", "5afd330-dirty");
}
