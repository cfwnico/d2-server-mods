const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.resolveTargetQuery(.{
        .cpu_arch = .x86,
        .os_tag = .windows,
    });
    const optimize = b.standardOptimizeOption(.{});

    const lib = b.addLibrary(.{
        .linkage = .dynamic,
        .name = "mana_burn_fix",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    b.installArtifact(lib);

    // Copy to bin/ for deployment
    const copy_dll = b.addInstallFile(lib.getEmittedBin(), "../bin/mana_burn_fix.dll");
    b.getInstallStep().dependOn(&copy_dll.step);

    // Copy PDB debug symbols
    const copy_pdb = b.addInstallFile(lib.getEmittedPdb(), "../bin/mana_burn_fix.pdb");
    b.getInstallStep().dependOn(&copy_pdb.step);
}
