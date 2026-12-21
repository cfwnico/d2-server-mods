const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.resolveTargetQuery(.{
        .cpu_arch = .x86,
        .os_tag = .windows,
    });
    const optimize = b.standardOptimizeOption(.{});

    const lib = b.addLibrary(.{
        .linkage = .dynamic,
        .name = "rune_exchange",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    b.installArtifact(lib);

    // Sync both DLL and PDB to bin/ for deployment
    const copy_dll = b.addInstallFile(lib.getEmittedBin(), "../bin/rune_exchange.dll");
    const copy_pdb = b.addInstallFile(lib.getEmittedPdb(), "../bin/rune_exchange.pdb");
    b.getInstallStep().dependOn(&copy_dll.step);
    b.getInstallStep().dependOn(&copy_pdb.step);

    // Automated unit test suite (runs x86-windows test binary natively on Windows host)
    const test_step = b.step("test", "Run rune_exchange unit and regression tests");
    const test_files = [_][]const u8{
        "src/prng.zig",
        "src/logger.zig",
        "src/config.zig",
        "src/dc_core.zig",
        "src/d2engine.zig",
        "src/exchange.zig",
    };

    for (test_files) |file| {
        const unit_tests = b.addTest(.{
            .root_module = b.createModule(.{
                .root_source_file = b.path(file),
                .target = target,
                .optimize = .Debug,
            }),
        });
        const run_tests = b.addRunArtifact(unit_tests);
        test_step.dependOn(&run_tests.step);
    }
}
