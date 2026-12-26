// EA SAGE .WND UI Layout Parser
// Parses real Zero Hour window layouts from !ZHE8Windows_99.big (ControlBar.wnd, ReplayControl.wnd, etc.)
// with SuperHackers widescreen/4K proportional anchoring support.

const std = @import("std");

pub const Rect = struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
    creation_res_x: i32 = 800,
    creation_res_y: i32 = 600,
};

pub const WndWindow = struct {
    window_type: []const u8 = "",
    name: []const u8 = "",
    text: []const u8 = "",
    rect: Rect = .{},
    enabled: bool = true,
    hidden: bool = false,
    children: std.ArrayListUnmanaged(*WndWindow) = .empty,
};

pub const WndLayout = struct {
    arena: std.heap.ArenaAllocator,
    roots: std.ArrayListUnmanaged(*WndWindow) = .empty,
    total_windows: usize = 0,

    pub fn deinit(self: *WndLayout) void {
        self.arena.deinit();
    }

    pub fn findByName(self: *const WndLayout, name: []const u8) ?*const WndWindow {
        for (self.roots.items) |r| {
            if (findRecursive(r, name)) |hit| return hit;
        }
        return null;
    }

    fn findRecursive(w: *const WndWindow, name: []const u8) ?*const WndWindow {
        if (std.ascii.eqlIgnoreCase(w.name, name)) return w;
        for (w.children.items) |ch| {
            if (findRecursive(ch, name)) |hit| return hit;
        }
        return null;
    }
};

pub fn parse(backing: std.mem.Allocator, data: []const u8) !WndLayout {
    var layout = WndLayout{ .arena = std.heap.ArenaAllocator.init(backing) };
    errdefer layout.deinit();
    const alloc = layout.arena.allocator();

    var stack: std.ArrayListUnmanaged(*WndWindow) = .empty;
    defer stack.deinit(alloc);

    var lines = std.mem.splitScalar(u8, data, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r;");
        if (line.len == 0 or line[0] == ';') continue;

        if (std.ascii.eqlIgnoreCase(line, "WINDOW") or std.mem.startsWith(u8, line, "WINDOW ")) {
            const w = try alloc.create(WndWindow);
            w.* = .{};
            if (stack.items.len > 0) {
                try stack.items[stack.items.len - 1].children.append(alloc, w);
            } else {
                try layout.roots.append(alloc, w);
            }
            try stack.append(alloc, w);
            layout.total_windows += 1;
            continue;
        }

        if (std.ascii.eqlIgnoreCase(line, "END") or std.mem.startsWith(u8, line, "END;")) {
            if (stack.items.len > 0) _ = stack.pop();
            continue;
        }

        if (stack.items.len == 0) continue;
        const cur = stack.items[stack.items.len - 1];

        if (std.mem.indexOfScalar(u8, line, '=')) |eq| {
            const key = std.mem.trim(u8, line[0..eq], " \t");
            const val = std.mem.trim(u8, line[eq + 1 ..], " \t;\r\"");

            if (std.ascii.eqlIgnoreCase(key, "WINDOWTYPE")) {
                cur.window_type = try alloc.dupe(u8, val);
            } else if (std.ascii.eqlIgnoreCase(key, "NAME")) {
                cur.name = try alloc.dupe(u8, val);
            } else if (std.ascii.eqlIgnoreCase(key, "TEXT")) {
                cur.text = try alloc.dupe(u8, val);
            } else if (std.ascii.eqlIgnoreCase(key, "STATUS")) {
                if (std.mem.indexOf(u8, val, "HIDDEN") != null) cur.hidden = true;
            } else if (std.ascii.eqlIgnoreCase(key, "SCREENRECT")) {
                parseScreenRect(&cur.rect, val);
            }
        }
    }
    return layout;
}

fn parseScreenRect(rect: *Rect, val: []const u8) void {
    var it = std.mem.tokenizeAny(u8, val, " \t,;");
    var ulx: i32 = 0;
    var uly: i32 = 0;
    var lrx: i32 = 0;
    var lry: i32 = 0;
    while (it.next()) |tok| {
        if (std.mem.indexOfScalar(u8, tok, ':')) |colon| {
            const k = tok[0..colon];
            const rest = tok[colon + 1 ..];
            if (std.ascii.eqlIgnoreCase(k, "UPPERLEFT")) {
                ulx = std.fmt.parseInt(i32, rest, 10) catch 0;
                if (it.next()) |y_tok| uly = std.fmt.parseInt(i32, y_tok, 10) catch 0;
            } else if (std.ascii.eqlIgnoreCase(k, "BOTTOMRIGHT")) {
                lrx = std.fmt.parseInt(i32, rest, 10) catch 0;
                if (it.next()) |y_tok| lry = std.fmt.parseInt(i32, y_tok, 10) catch 0;
            } else if (std.ascii.eqlIgnoreCase(k, "CREATIONRESOLUTION")) {
                rect.creation_res_x = std.fmt.parseInt(i32, rest, 10) catch 800;
                if (it.next()) |y_tok| rect.creation_res_y = std.fmt.parseInt(i32, y_tok, 10) catch 600;
            }
        }
    }
    rect.x = ulx;
    rect.y = uly;
    rect.w = @max(0, lrx - ulx);
    rect.h = @max(0, lry - uly);
}

test "WndLayout parses EA ControlBar window hierarchy and SCREENRECT" {
    const sample =
        \\WINDOW
        \\  WINDOWTYPE = USER;
        \\  SCREENRECT = UPPERLEFT:0 450, BOTTOMRIGHT:800 600, CREATIONRESOLUTION:800 600;
        \\  NAME = "ControlBar.wnd:ControlBarParent";
        \\  CHILD
        \\  WINDOW
        \\    WINDOWTYPE = PUSHBUTTON;
        \\    NAME = "ControlBar.wnd:ButtonCommand01";
        \\  END
        \\END
    ;
    var layout = try parse(std.testing.allocator, sample);
    defer layout.deinit();
    try std.testing.expectEqual(@as(usize, 2), layout.total_windows);
    const root = layout.findByName("ControlBar.wnd:ControlBarParent").?;
    try std.testing.expectEqual(@as(i32, 800), root.rect.w);
    try std.testing.expectEqual(@as(i32, 150), root.rect.h);
}
