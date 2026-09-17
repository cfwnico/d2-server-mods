const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.resolveTargetQuery(.{
        .cpu_arch = .x86,
        .os_tag = .windows,
    });
    const optimize = b.standardOptimizeOption(.{});

    const lib = b.addLibrary(.{
        .linkage = .dynamic,
        .name = "baal_waves",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    b.installArtifact(lib);

    // Also copy to bin/ for deployment
    const copy_dll = b.addInstallFile(lib.getEmittedBin(), "../bin/baal_waves.dll");
    b.getInstallStep().dependOn(&copy_dll.step);

    // Copy PDB debug symbols
    const copy_pdb = b.addInstallFile(lib.getEmittedPdb(), "../bin/baal_waves.pdb");
    b.getInstallStep().dependOn(&copy_pdb.step);

    // Copy INI config to bin/ for deployment convenience
    const copy_ini = b.addInstallFile(b.path("baal_waves.ini"), "../bin/baal_waves.ini");
    b.getInstallStep().dependOn(&copy_ini.step);
}
