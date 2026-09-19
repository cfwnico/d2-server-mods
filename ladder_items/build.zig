const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.resolveTargetQuery(.{
        .cpu_arch = .x86,
        .os_tag = .windows,
    });
    const optimize = b.standardOptimizeOption(.{});

    const lib = b.addLibrary(.{
        .linkage = .dynamic,
        .name = "ladder_items",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    b.installArtifact(lib);

    // Also copy to bin/ for deployment
    const copy_dll = b.addInstallFile(lib.getEmittedBin(), "../bin/ladder_items.dll");
    b.getInstallStep().dependOn(&copy_dll.step);

    const copy_pdb = b.addInstallFile(lib.getEmittedPdb(), "../bin/ladder_items.pdb");
    b.getInstallStep().dependOn(&copy_pdb.step);
}
