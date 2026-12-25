const std = @import("std");

pub fn build(b: *std.Build) void {
    const dll_target = b.resolveTargetQuery(.{
        .cpu_arch = .x86,
        .os_tag = .windows,
    });
    const optimize = b.standardOptimizeOption(.{});

    const lib = b.addLibrary(.{
        .linkage = .dynamic,
        .name = "mosaic",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = dll_target,
            .optimize = optimize,
        }),
    });

    b.installArtifact(lib);

    // Sync release artifacts and config template into bin/
    const copy_dll = b.addInstallFile(lib.getEmittedBin(), "../bin/mosaic.dll");
    b.getInstallStep().dependOn(&copy_dll.step);

    const copy_pdb = b.addInstallFile(lib.getEmittedPdb(), "../bin/mosaic.pdb");
    b.getInstallStep().dependOn(&copy_pdb.step);

    const copy_ini = b.addInstallFile(b.path("mosaic.ini"), "../bin/mosaic.ini");
    b.getInstallStep().dependOn(&copy_ini.step);

    // Host-runnable unit & regression test suite for platform-independent modules
    const test_target = b.standardTargetOptions(.{});
    const test_step = b.step("test", "Run mosaic unit and regression tests");
    const test_files = [_][]const u8{
        "src/config.zig",
        "src/policy.zig",
        "src/nhd_table.zig",
        "src/patcher.zig",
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
