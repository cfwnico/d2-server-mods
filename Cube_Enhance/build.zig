const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.resolveTargetQuery(.{
        .cpu_arch = .x86,
        .os_tag = .windows,
    });
    const optimize = b.standardOptimizeOption(.{});

    const lib = b.addLibrary(.{
        .linkage = .dynamic,
        .name = "Cube_Enhance",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    b.installArtifact(lib);

    // Also copy to bin/ for deployment
    const copy_dll = b.addInstallFile(lib.getEmittedBin(), "../bin/Cube_Enhance.dll");
    b.getInstallStep().dependOn(&copy_dll.step);

    // Copy INI config to bin/ for deployment convenience
    const copy_ini = b.addInstallFile(b.path("Cube_Enhance.ini"), "../bin/Cube_Enhance.ini");
    b.getInstallStep().dependOn(&copy_ini.step);
}

