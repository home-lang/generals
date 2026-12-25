const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Main Generals game executable
    const generals_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });

    // Add platform-specific sources for macOS
    generals_mod.addCSourceFile(.{
        .file = b.path("src/platform/macos_window.m"),
        .flags = &[_][]const u8{"-fobjc-arc"},
    });
    generals_mod.addCSourceFile(.{
        .file = b.path("src/platform/macos_renderer.m"),
        .flags = &[_][]const u8{"-fobjc-arc"},
    });
    generals_mod.addCSourceFile(.{
        .file = b.path("src/platform/macos_sprite_renderer.m"),
        .flags = &[_][]const u8{"-fobjc-arc"},
    });
    generals_mod.addCSourceFile(.{
        .file = b.path("src/platform/macos_audio.m"),
        .flags = &[_][]const u8{"-fobjc-arc"},
    });

    // Link macOS frameworks
    generals_mod.linkFramework("Foundation", .{});
    generals_mod.linkFramework("AppKit", .{});
    generals_mod.linkFramework("Metal", .{});
    generals_mod.linkFramework("QuartzCore", .{});
    generals_mod.linkFramework("AVFoundation", .{});
    generals_mod.linkSystemLibrary("objc", .{});

    const generals = b.addExecutable(.{
        .name = "generals",
        .root_module = generals_mod,
    });

    b.installArtifact(generals);

    const run_generals = b.addRunArtifact(generals);
    run_generals.step.dependOn(b.getInstallStep());

    const run_step = b.step("run", "Run Generals");
    run_step.dependOn(&run_generals.step);

    // Game logic & UI unit tests
    const game_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/game/game.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const font_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/ui/font.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const run_game_tests = b.addRunArtifact(game_tests);
    const run_font_tests = b.addRunArtifact(font_tests);
    const test_step_all = b.step("test", "Run unit tests");
    test_step_all.dependOn(&run_game_tests.step);
    test_step_all.dependOn(&run_font_tests.step);

    // Test INI parser executable
    const test_ini = b.addExecutable(.{
        .name = "test_ini_parser",
        .root_module = b.createModule(.{
            .root_source_file = b.path("test_ini_parser.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    const test_step = b.step("test-ini", "Test INI parser");
    const run_test = b.addRunArtifact(test_ini);
    test_step.dependOn(&run_test.step);

    // Test Window executable (macOS only)
    const test_window_mod = b.createModule(.{
        .root_source_file = b.path("test_window.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_window_mod.addCSourceFile(.{
        .file = b.path("src/platform/macos_window.m"),
        .flags = &[_][]const u8{"-fobjc-arc"},
    });
    test_window_mod.addCSourceFile(.{
        .file = b.path("src/platform/macos_renderer.m"),
        .flags = &[_][]const u8{"-fobjc-arc"},
    });
    test_window_mod.linkFramework("Foundation", .{});
    test_window_mod.linkFramework("AppKit", .{});
    test_window_mod.linkFramework("Metal", .{});
    test_window_mod.linkFramework("QuartzCore", .{});

    const test_window = b.addExecutable(.{
        .name = "test_window",
        .root_module = test_window_mod,
    });

    const test_window_step = b.step("test-window", "Test window creation");
    const run_test_window = b.addRunArtifact(test_window);
    test_window_step.dependOn(&run_test_window.step);

    // Test Texture loading executable
    const test_texture = b.addExecutable(.{
        .name = "test_texture",
        .root_module = b.createModule(.{
            .root_source_file = b.path("test_texture.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    const test_texture_step = b.step("test-texture", "Test TGA texture loading");
    const run_test_texture = b.addRunArtifact(test_texture);
    test_texture_step.dependOn(&run_test_texture.step);

    // Test Sprite rendering executable
    const test_sprite_mod = b.createModule(.{
        .root_source_file = b.path("test_sprite.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_sprite_mod.addCSourceFile(.{
        .file = b.path("src/platform/macos_window.m"),
        .flags = &[_][]const u8{"-fobjc-arc"},
    });
    test_sprite_mod.addCSourceFile(.{
        .file = b.path("src/platform/macos_sprite_renderer.m"),
        .flags = &[_][]const u8{"-fobjc-arc"},
    });
    test_sprite_mod.linkFramework("Foundation", .{});
    test_sprite_mod.linkFramework("AppKit", .{});
    test_sprite_mod.linkFramework("Metal", .{});
    test_sprite_mod.linkFramework("QuartzCore", .{});

    const test_sprite = b.addExecutable(.{
        .name = "test_sprite",
        .root_module = test_sprite_mod,
    });

    const test_sprite_step = b.step("test-sprite", "Test sprite rendering");
    const run_test_sprite = b.addRunArtifact(test_sprite);
    test_sprite_step.dependOn(&run_test_sprite.step);

    // Test W3D loader executable
    const test_w3d = b.addExecutable(.{
        .name = "test_w3d",
        .root_module = b.createModule(.{
            .root_source_file = b.path("test_w3d.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    const test_w3d_step = b.step("test-w3d", "Test W3D model loading");
    const run_test_w3d = b.addRunArtifact(test_w3d);
    test_w3d_step.dependOn(&run_test_w3d.step);

    // Compile-check all executables (main game + all standalone test tools)
    const check_step = b.step("check", "Compile-check all targets");
    check_step.dependOn(&generals.step);
    check_step.dependOn(&test_ini.step);
    check_step.dependOn(&test_texture.step);
    check_step.dependOn(&test_w3d.step);
    check_step.dependOn(&test_window.step);
    check_step.dependOn(&test_sprite.step);
}
