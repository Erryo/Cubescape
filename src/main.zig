// Libary imports
const std = @import("std");
const builtin = @import("builtin");
const Application = @import("core/application.zig").Application;

const SceneId = @import("scene/id.zig").SceneId;
const MenuScene = @import("scene/menu_scene.zig").MenuScene;
const LevelScene = @import("scene/level_scene.zig").LevelScene;
const GameScene = @import("scene/game_scene.zig").GameScene;
const EditorScene = @import("scene/level_editor.zig").EditorScene;
const ControlsScene = @import("scene/controls_scene.zig").ControlsScene;

fn create(gpa: std.mem.Allocator) !*Application {
    const app = try Application.init(gpa, .{ .title = "Cubescape", .width = 1920, .height = 1080 });
    errdefer app.deinit();
    try app.pushScene(MenuScene, SceneId.menu, true);
    try app.pushScene(LevelScene, SceneId.levels, false);
    try app.pushScene(GameScene, SceneId.game, false);
    try app.pushScene(EditorScene, SceneId.editor, false);
    try app.pushScene(ControlsScene, SceneId.controls, false);
    return app;
}

pub fn main() !void {
    if (is_web) return web.start();
    var gpa_impl = std.heap.GeneralPurposeAllocator(.{}){};
    defer if (gpa_impl.deinit() == .leak) @panic("leaked");

    const app = try create(gpa_impl.allocator());
    defer app.deinit();
    try app.run();
}

// Im Browser gibt es keine Endlosschleife, dort wird `frame` bei jedem Bild aufgerufen.
const web = struct {
    var app: *Application = undefined;

    extern fn emscripten_set_main_loop(func: *const fn () callconv(.c) void, fps: c_int, simulate_infinite_loop: c_int) void;

    fn start() !void {
        app = try create(std.heap.c_allocator);
        try app.start();
        emscripten_set_main_loop(frame, 0, 0);
    }

    fn frame() callconv(.c) void {
        app.frame();
    }

    extern fn emscripten_console_log(text: [*:0]const u8) void;
    fn log(comptime level: std.log.Level, comptime scope: @TypeOf(.enum_literal), comptime fmt: []const u8, args: anytype) void {
        _ = level;
        _ = scope;
        var buf: [512]u8 = undefined;
        emscripten_console_log(std.fmt.bufPrintZ(&buf, fmt, args) catch "log zu lang");
    }

    fn panic(msg: []const u8, _: ?usize) noreturn {
        log(.err, .default, "panic: {s}", .{msg});
        @trap();
    }
};

const is_web = builtin.os.tag == .emscripten;
pub const std_options: std.Options = if (is_web) .{ .logFn = web.log } else .{};
pub const panic = if (is_web) std.debug.FullPanic(web.panic) else std.debug.FullPanic(std.debug.defaultPanic);

test {
    _ = @import("core/solver.zig");
    _ = @import("core/time.zig");
}
