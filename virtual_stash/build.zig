const std = @import("std");

pub fn build(b: *std.Build) void {
    const dll_target = b.resolveTargetQuery(.{
        .cpu_arch = .x86,
        .os_tag = .windows,
    });
    const optimize = b.standardOptimizeOption(.{});

    const lib = b.addLibrary(.{
        .linkage = .dynamic,
        .name = "virtual_stash",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = dll_target,
            .optimize = optimize,
        }),
    });
    lib.root_module.linkSystemLibrary("ws2_32", .{});

    b.installArtifact(lib);

    // Sync release artifacts and config template into bin/
    const copy_dll = b.addInstallFile(lib.getEmittedBin(), "../bin/virtual_stash.dll");
    b.getInstallStep().dependOn(&copy_dll.step);

    const copy_pdb = b.addInstallFile(lib.getEmittedPdb(), "../bin/virtual_stash.pdb");
    b.getInstallStep().dependOn(&copy_pdb.step);

    const copy_ini = b.addInstallFile(b.path("virtual_stash.ini"), "../bin/virtual_stash.ini");
    b.getInstallStep().dependOn(&copy_ini.step);

    // Host-runnable unit & regression test suite for platform-independent modules
    const test_target = b.standardTargetOptions(.{});
    const test_step = b.step("test", "Run virtual_stash host unit and regression tests");
    const test_files = [_][]const u8{
        "src/config.zig",
        "src/logger.zig",
        "src/envelope.zig",
        "src/wire_protocol.zig",
        "src/command.zig",
        "src/session.zig",
        "src/d2engine.zig",
        "src/patcher.zig",
        "src/swap_txn.zig",
        "src/token.zig",
        "src/safety.zig",
    };

    for (test_files) |file| {
        const unit_tests = b.addTest(.{
            .root_module = b.createModule(.{
                .root_source_file = b.path(file),
                .target = test_target,
                .optimize = .Debug,
            }),
        });
        const run_tests = b.addRunArtifact(unit_tests);
        test_step.dependOn(&run_tests.step);
    }
}
