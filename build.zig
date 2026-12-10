const std = @import("std");
const build_version = @import("src/build_version.zig");

/// Oldest macOS the binaries run on. Without it Zig stamps the build host's version, so a
/// tarball built on a new Mac refuses to start on older ones. Keep the formula's
/// `depends_on macos:` (scripts/release.sh) in step.
pub const macos_min: std.SemanticVersion = .{ .major = 13, .minor = 0, .patch = 0 };

pub fn build(b: *std.Build) void {
    var query = b.standardTargetOptionsQueryOnly(.{});
    if (query.os_version_min == null) query.os_version_min = .{ .semver = macos_min };
    const target = b.resolveTargetQuery(query);
    const optimize = b.standardOptimizeOption(.{});

    const objc_dep = b.dependency("zig_objc", .{
        .target = target,
        .optimize = optimize,
    });

    const build_options = b.addOptions();
    build_options.addOption([]const u8, "version", buildVersion(b));

    const exe = b.addExecutable(.{
        .name = "zmenu",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = &.{
                .{ .name = "objc", .module = objc_dep.module("objc") },
                .{ .name = "build_options", .module = build_options.createModule() },
            },
        }),
    });

    exe.root_module.linkFramework("AppKit", .{});
    exe.root_module.linkFramework("Foundation", .{});

    b.installArtifact(exe);

    const ctl = b.addExecutable(.{
        .name = "zmenuctl",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/zmenuctl.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = &.{
                .{ .name = "build_options", .module = build_options.createModule() },
            },
        }),
    });
    b.installArtifact(ctl);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();

    const run_step = b.step("run", "Run the app");
    run_step.dependOn(&run_cmd.step);

    const search_module = b.createModule(.{
        .root_source_file = b.path("src/search.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    const search_tests = b.addTest(.{
        .name = "search",
        .root_module = search_module,
    });
    const run_search_tests = b.addRunArtifact(search_tests);

    const test_step = b.step("test", "Run tests");
    test_step.dependOn(&run_search_tests.step);
    const search_bench = b.addExecutable(.{
        .name = "search-bench",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/search_bench.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        }),
    });
    const bench_step = b.step("search-bench", "Time 200k-item filters (use -Doptimize=ReleaseFast)");
    bench_step.dependOn(&b.addRunArtifact(search_bench).step);

    const update_tests = b.addTest(.{
        .name = "updates",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/updates_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        }),
    });
    test_step.dependOn(&b.addRunArtifact(update_tests).step);
}

// --version: the build.zig.zon release version (the one scripts/release.sh tags), plus git build
// metadata when this checkout is not exactly at that clean tag. Without a .git here (release
// tarball, Homebrew stable) git fails and the plain version is used.
fn buildVersion(b: *std.Build) []const u8 {
    const version = @import("build.zig.zon").version;
    // configure output is cached on build inputs; git state is not one, so reconfigure every build
    b.graph.poisonCache();
    const root = b.root.toString(b.allocator) catch @panic("OOM");
    var code: u8 = undefined;
    // -C plus an explicit .git keeps git from picking up a parent repository around a tarball
    const out = b.runAllowFail(&.{
        "git",                     "-C",     root,       "--git-dir=.git", "--work-tree=.", "describe", "--tags", "--match",
        b.fmt("v{s}", .{version}), "--long", "--always", "--dirty",        "--abbrev=7",
    }, &code, .ignore) catch return version;
    const describe = std.mem.trim(u8, out, " \r\n");
    return build_version.fromDescribe(b.allocator, version, describe) catch @panic("OOM");
}
