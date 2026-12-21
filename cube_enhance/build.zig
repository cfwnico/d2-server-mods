const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.resolveTargetQuery(.{
        .cpu_arch = .x86,
        .os_tag = .windows,
    });
    const optimize = b.standardOptimizeOption(.{});

    const lib = b.addLibrary(.{
        .linkage = .dynamic,
        .name = "cube_enhance",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    b.installArtifact(lib);

    // Sync both DLL and PDB to bin/ for deployment & crash symbol resolution
    const copy_dll = b.addInstallFile(lib.getEmittedBin(), "../bin/cube_enhance.dll");
    const copy_pdb = b.addInstallFile(lib.getEmittedPdb(), "../bin/cube_enhance.pdb");
    b.getInstallStep().dependOn(&copy_dll.step);
    b.getInstallStep().dependOn(&copy_pdb.step);

    // Automated unit & regression test suite (root at src/dispatcher.zig so src/recipes/* can import ../ cleanly)
    const test_step = b.step("test", "Run cube_enhance unit and regression tests");
    const unit_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/dispatcher.zig"),
            .target = target,
            .optimize = .Debug,
        }),
    });
    const run_tests = b.addRunArtifact(unit_tests);
    test_step.dependOn(&run_tests.step);
}
