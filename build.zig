const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Local ~/Code/Libraries/zig-* dependencies ONLY (zero external third-party deps)
    const zig_config_dep = b.dependency("zig_config", .{ .target = target, .optimize = optimize });
    const zig_cli_dep = b.dependency("zig_cli", .{ .target = target, .optimize = optimize });
    const zig_err_dep = b.dependency("zig_error_handling", .{ .target = target, .optimize = optimize });
    const zig_audio_dep = b.dependency("zig_audio", .{ .target = target, .optimize = optimize });

    // Core SAGE Engine module (headless, deterministic, zero platform/Metal coupling)
    const sage_mod = b.createModule(.{
        .root_source_file = b.path("src/sage/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    sage_mod.addImport("zig_config", zig_config_dep.module("zig_config"));
    sage_mod.addImport("result", zig_err_dep.module("result"));
    sage_mod.addImport("audio", zig_audio_dep.module("audio"));

    // Main Generals Zero Hour native macOS executable
    const generals_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    generals_mod.addImport("sage", sage_mod);
    generals_mod.addImport("zig_config", zig_config_dep.module("zig_config"));

    generals_mod.addCSourceFile(.{
        .file = b.path("src/platform/macos_window.m"),
        .flags = &[_][]const u8{"-fobjc-arc"},
    });
    generals_mod.addCSourceFile(.{
        .file = b.path("src/platform/macos_metal3d.m"),
        .flags = &[_][]const u8{"-fobjc-arc"},
    });
    generals_mod.addCSourceFile(.{
        .file = b.path("src/platform/macos_audio_out.m"),
        .flags = &[_][]const u8{"-fobjc-arc"},
    });

    generals_mod.linkFramework("Foundation", .{});
    generals_mod.linkFramework("AppKit", .{});
    generals_mod.linkFramework("Metal", .{});
    generals_mod.linkFramework("QuartzCore", .{});
    generals_mod.linkFramework("AudioToolbox", .{});
    generals_mod.linkSystemLibrary("objc", .{});

    const generals = b.addExecutable(.{
        .name = "generals",
        .root_module = generals_mod,
    });
    b.installArtifact(generals);

    const run_generals = b.addRunArtifact(generals);
    run_generals.step.dependOn(b.getInstallStep());
    b.step("run", "Run Generals Zero Hour").dependOn(&run_generals.step);

    // SAGE CLI diagnostics tool (powered by zig-cli)
    const cli_mod = b.createModule(.{
        .root_source_file = b.path("src/tools/sage_cli.zig"),
        .target = target,
        .optimize = optimize,
    });
    cli_mod.addImport("sage", sage_mod);
    cli_mod.addImport("zig_cli", zig_cli_dep.module("zig_cli"));

    const sage_cli = b.addExecutable(.{
        .name = "sage-cli",
        .root_module = cli_mod,
    });
    b.installArtifact(sage_cli);

    const run_cli = b.addRunArtifact(sage_cli);
    run_cli.step.dependOn(b.getInstallStep());
    b.step("cli", "Run sage-cli asset and VFS diagnostics").dependOn(&run_cli.step);

    // Unit tests (SAGE core + UI font)
    const sage_tests = b.addTest(.{ .root_module = sage_mod });
    const font_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/ui/font.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const test_step = b.step("test", "Run all unit tests");
    test_step.dependOn(&b.addRunArtifact(sage_tests).step);
    test_step.dependOn(&b.addRunArtifact(font_tests).step);

    // Legacy standalone parser/hardware check tools
    const test_ini = b.addExecutable(.{
        .name = "test_ini_parser",
        .root_module = b.createModule(.{
            .root_source_file = b.path("test_ini_parser.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const test_texture = b.addExecutable(.{
        .name = "test_texture",
        .root_module = b.createModule(.{
            .root_source_file = b.path("test_texture.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const test_w3d = b.addExecutable(.{
        .name = "test_w3d",
        .root_module = b.createModule(.{
            .root_source_file = b.path("test_w3d.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    const check_step = b.step("check", "Compile-check all targets");
    check_step.dependOn(&generals.step);
    check_step.dependOn(&sage_cli.step);
    check_step.dependOn(&test_ini.step);
    check_step.dependOn(&test_texture.step);
    check_step.dependOn(&test_w3d.step);
}
