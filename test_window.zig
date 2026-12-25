// Window Test
// Tests macOS window creation and basic rendering

const std = @import("std");

// External C functions from Objective-C
const MacOSWindow = extern struct {
    ns_app: ?*anyopaque,
    ns_window: ?*anyopaque,
    should_close: bool,
    key_up: bool,
    key_down: bool,
    key_left: bool,
    key_right: bool,
    key_w: bool,
    key_a: bool,
    key_s: bool,
    key_d: bool,
    key_1: bool,
    key_2: bool,
    key_3: bool,
    key_4: bool,
    key_5: bool,
    key_6: bool,
    key_7: bool,
    key_8: bool,
    key_9: bool,
    key_0: bool,
    key_ctrl: bool,
    key_shift: bool,
    key_alt: bool,
    number_key_pressed: i8,
    key_space_pressed: bool,
    key_escape_pressed: bool,
    key_tab_pressed: bool,
    key_delete_pressed: bool,
    key_p_pressed: bool,
    key_f_pressed: bool,
    key_m_pressed: bool,
    key_h_pressed: bool,
    key_g_pressed: bool,
    key_x_pressed: bool,
    key_r_pressed: bool,
    key_q_pressed: bool,
    key_e_pressed: bool,
    key_z_pressed: bool,
    key_c_pressed: bool,
    key_v_pressed: bool,
    key_b_pressed: bool,
    key_n_pressed: bool,
    key_k_pressed: bool,
    key_i_pressed: bool,
    key_t_pressed: bool,
    key_l_pressed: bool,
    key_u_pressed: bool,
    key_j_pressed: bool,
    key_slash_pressed: bool,
    key_f1_pressed: bool,
    key_f2_pressed: bool,
    key_f3_pressed: bool,
    key_f4_pressed: bool,
    key_plus_pressed: bool,
    key_minus_pressed: bool,
    key_lbracket_pressed: bool,
    key_rbracket_pressed: bool,
    key_enter_pressed: bool,
    mouse_left_down: bool,
    mouse_right_down: bool,
    mouse_middle_down: bool,
    mouse_left_clicked: bool,
    mouse_right_clicked: bool,
    mouse_left_double_clicked: bool,
    scroll_delta_x: f32,
    scroll_delta_y: f32,
    width: f32,
    height: f32,
};

const MacOSRenderer = extern struct {
    metal_device: ?*anyopaque,
    metal_command_queue: ?*anyopaque,
    metal_layer: ?*anyopaque,
};

extern fn macos_window_create(title: [*:0]const u8, width: u32, height: u32, resizable: bool) MacOSWindow;
extern fn macos_window_show(window: *MacOSWindow) void;
extern fn macos_window_poll_events(window: *MacOSWindow) bool;
extern fn macos_window_destroy(window: *MacOSWindow) void;
extern fn macos_window_get_native_handle(window: *MacOSWindow) ?*anyopaque;

extern fn macos_renderer_create(ns_window: ?*anyopaque) MacOSRenderer;
extern fn macos_renderer_render_frame(renderer: *MacOSRenderer, r: f32, g: f32, b: f32, a: f32) bool;
extern fn macos_renderer_destroy(renderer: *MacOSRenderer) void;

pub fn main() !void {
    const print = std.debug.print;

    print("================================================================================\n", .{});
    print("  C&C Generals Window Test\n", .{});
    print("================================================================================\n\n", .{});

    // Create window
    print("Creating window...\n", .{});
    var window = macos_window_create("C&C Generals - Window Test", 800, 600, true);

    if (window.ns_window == null) {
        print("ERROR: Failed to create window\n", .{});
        return;
    }
    print("Window created successfully\n", .{});

    // Show window
    macos_window_show(&window);
    print("Window shown\n", .{});

    // Create renderer
    print("Creating Metal renderer...\n", .{});
    var renderer = macos_renderer_create(window.ns_window);

    if (renderer.metal_device == null) {
        print("ERROR: Failed to create Metal renderer\n", .{});
        macos_window_destroy(&window);
        return;
    }
    print("Metal renderer created successfully\n", .{});

    print("\nRunning render loop (Cmd+Q to quit)...\n", .{});
    print("Window should display cycling colors.\n\n", .{});

    // Animation state
    var frame_count: u32 = 0;
    var hue: f32 = 0.0;

    // Main loop
    while (macos_window_poll_events(&window)) {
        // Cycle through hue for color animation
        hue += 0.01;
        if (hue > 1.0) hue = 0.0;

        // Convert HSV to RGB (simplified)
        const h = hue * 6.0;
        const c: f32 = 1.0;
        const x = c * (1.0 - @abs(@mod(h, 2.0) - 1.0));

        var r: f32 = 0;
        var g: f32 = 0;
        var b: f32 = 0;

        if (h < 1.0) {
            r = c;
            g = x;
        } else if (h < 2.0) {
            r = x;
            g = c;
        } else if (h < 3.0) {
            g = c;
            b = x;
        } else if (h < 4.0) {
            g = x;
            b = c;
        } else if (h < 5.0) {
            r = x;
            b = c;
        } else {
            r = c;
            b = x;
        }

        // Render frame with animated color
        if (!macos_renderer_render_frame(&renderer, r, g, b, 1.0)) {
            print("Warning: Failed to render frame\n", .{});
        }

        frame_count += 1;

        // Print progress every 60 frames
        if (frame_count % 60 == 0) {
            print("Rendered {d} frames\n", .{frame_count});
        }

        // Frame rate limiting (~60 FPS)
        const req = std.c.timespec{ .sec = 0, .nsec = 16_666_667 };
        _ = std.c.nanosleep(&req, null);
    }

    // Cleanup
    print("\nCleaning up...\n", .{});
    macos_renderer_destroy(&renderer);
    macos_window_destroy(&window);

    print("Window test completed. Total frames: {d}\n", .{frame_count});
}
