const std = @import("std");

pub fn build(b: *std.Build) void {
    const dll_target = b.resolveTargetQuery(.{
        .cpu_arch = .x86,
        .os_tag = .windows,
    });
    const optimize = b.standardOptimizeOption(.{});

    const lib = b.addLibrary(.{
        .linkage = .dynamic,
        .name = "infinite_ammo",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = dll_target,
            .optimize = optimize,
        }),
    });

    b.installArtifact(lib);

    // Copy to bin/ for deployment
    const copy_dll = b.addInstallFile(lib.getEmittedBin(), "../bin/infinite_ammo.dll");
    b.getInstallStep().dependOn(&copy_dll.step);

    // Copy PDB debug symbols
    const copy_pdb = b.addInstallFile(lib.getEmittedPdb(), "../bin/infinite_ammo.pdb");
    b.getInstallStep().dependOn(&copy_pdb.step);

    // Host-runnable unit & regression test suite for platform-independent modules
    const test_target = b.standardTargetOptions(.{});
    const test_step = b.step("test", "Run infinite_ammo unit and regression tests");
    const unit_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/patcher.zig"),
            .target = test_target,
            .optimize = .Debug,
        }),
    });
    const run_tests = b.addRunArtifact(unit_tests);
    test_step.dependOn(&run_tests.step);
}
