const std = @import("std");

const rl = @import("raylib");
const platform = @import("platform.zig");

pub const WindowParams = struct {
    width: ?u32 = null,
    height: ?u32 = null,
    title: [:0]const u8,
};

fn getDefaultWidth() u32 {
    return @intCast(@divTrunc(rl.getMonitorWidth(0), 2));
}

fn getDefaultHeight() u32 {
    return @intCast(@divTrunc(rl.getMonitorHeight(0), 2));
}

pub const Window = struct {
    width: u32,
    height: u32,
    initial_width: u32,
    initial_height: u32,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator, params: WindowParams) !*Window {
        const width = params.width orelse getDefaultWidth();
        const height = params.height orelse getDefaultHeight();

        rl.setTraceLogLevel(.warning);
        rl.setConfigFlags(.{
            .vsync_hint = true,
            .window_resizable = platform.is_desktop,
        });

        rl.initWindow(@intCast(width), @intCast(height), params.title);

        if (!rl.isWindowReady()) {
            return error.InitFailed;
        }

        platform.init();
        // Im Browser und auf Android gibt der Bildschirm den Takt vor
        if (platform.is_desktop) rl.setTargetFPS(60);
        // Esc soll pausieren und nicht das Spiel beenden
        rl.setExitKey(.null);

        const self = try allocator.create(Window);
        self.* = Window{
            .width = width,
            .height = height,
            .initial_width = width,
            .initial_height = height,
            .allocator = allocator,
        };
        return self;
    }

    pub fn beginFrame(self: *Window) void {
        _ = self;
        rl.beginDrawing();
    }

    pub fn endFrame(self: *Window) void {
        _ = self;
        rl.endDrawing();
    }

    pub fn shouldClose(self: *Window) bool {
        _ = self;
        return rl.windowShouldClose();
    }

    pub fn getTime(self: *Window) f64 {
        _ = self;
        return rl.getTime();
    }

    pub fn syncSize(self: *Window) void {
        self.width = @intCast(rl.getScreenWidth());
        self.height = @intCast(rl.getScreenHeight());
    }

    pub fn getWidth(self: *const Window) u32 {
        return self.width;
    }

    pub fn getHeight(self: *const Window) u32 {
        return self.height;
    }

    pub fn getInitialWidth(self: *const Window) u32 {
        return self.initial_width;
    }

    pub fn getInitialHeight(self: *const Window) u32 {
        return self.initial_height;
    }

    pub fn isResized(self: *Window) bool {
        _ = self;
        return rl.isWindowResized();
    }

    pub fn deinit(self: *Window) void {
        rl.closeWindow();
        const alloc = self.allocator;
        alloc.destroy(self);
    }
};
