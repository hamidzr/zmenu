const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const objc_dep = b.dependency("zig_objc", .{
        .target = target,
        .optimize = optimize,
    });

    // --version reports the release version from build.zig.zon, the same one scripts/release.sh tags
    const build_options = b.addOptions();
    build_options.addOption([]const u8, "version", @import("build.zig.zon").version);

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
