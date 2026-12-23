// Libary imports
const std = @import("std");
const Application = @import("core/application.zig").Application;
const platform = @import("core/platform.zig");
const catalog = @import("core/catalog.zig");
const GlobalState = @import("global_state.zig");

const SceneId = @import("scene/id.zig").SceneId;
const MenuScene = @import("scene/menu_scene.zig").MenuScene;
const LevelScene = @import("scene/level_scene.zig").LevelScene;
const GameScene = @import("scene/game_scene.zig").GameScene;
const EditorScene = @import("scene/level_editor.zig").EditorScene;
const StoneScene = @import("scene/stone_scene.zig").StoneScene;
const ControlsScene = @import("scene/controls_scene.zig").ControlsScene;

fn create(gpa: std.mem.Allocator) !*Application {
    // 0 heisst auf Android: so gross wie der Bildschirm
    var width: u32, var height: u32 = if (platform.is_android) .{ 0, 0 } else .{ 1920, 1080 };
    var first: SceneId = .menu;
    if (platform.is_desktop) {
        // Zum Ausprobieren: zig build run -- 3-2 startet Level 3-2, "3" die Karte von Welt 3,
        // editor, stones usw. eine andere Szene, und 540x1170 setzt die Fenstergroesse
        const args = try std.process.argsAlloc(gpa);
        defer std.process.argsFree(gpa, args);
        for (args[1..]) |arg| {
            if (std.mem.indexOfScalar(u8, arg, 'x')) |i| {
                width = try std.fmt.parseInt(u32, arg[0..i], 10);
                height = try std.fmt.parseInt(u32, arg[i + 1 ..], 10);
            } else if (std.meta.stringToEnum(SceneId, arg)) |scene| {
                first = scene;
            } else if (arg.len == 1 and arg[0] >= '1' and arg[0] - '1' < catalog.stages.len) {
                GlobalState.stage = arg[0] - '1';
                first = .levels;
            } else for (0..catalog.Count) |i| if (std.mem.eql(u8, arg, &catalog.id(i))) {
                GlobalState.stage = i / catalog.PerStage;
                GlobalState.playing = .{ .catalog = i };
                first = .game;
            };
        }
    }
    const app = try Application.init(gpa, .{ .title = "Cubescape", .width = width, .height = height });
    errdefer app.deinit();
    try app.pushScene(MenuScene, .menu, first == .menu);
    try app.pushScene(LevelScene, .levels, first == .levels);
    try app.pushScene(GameScene, .game, first == .game);
    try app.pushScene(EditorScene, .editor, first == .editor);
    try app.pushScene(ControlsScene, .controls, first == .controls);
    try app.pushScene(StoneScene, .stones, first == .stones);
    return app;
}

pub fn main() !void {
    if (platform.is_web) return web.start();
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

// Auf Android ist das Spiel eine Bibliothek. raylib ruft main() in einem eigenen Thread auf.
const android = struct {
    fn start(_: c_int, _: [*]const [*:0]const u8) callconv(.c) c_int {
        run() catch |err| std.log.err("{}", .{err});
        // Der Prozess ueberlebt das Ende der Activity. Ohne exit wuerde der naechste Start alte Variablen vorfinden.
        std.os.linux.exit_group(0);
    }

    fn run() !void {
        const app = try create(std.heap.c_allocator);
        try app.run();
    }

    extern fn cs_log(text: [*:0]const u8) void;
    fn log(comptime level: std.log.Level, comptime scope: @TypeOf(.enum_literal), comptime fmt: []const u8, args: anytype) void {
        _ = scope;
        var buf: [512]u8 = undefined;
        cs_log(std.fmt.bufPrintZ(&buf, level.asText() ++ ": " ++ fmt, args) catch "log zu lang");
    }

    fn panic(msg: []const u8, _: ?usize) noreturn {
        log(.err, .default, "panic: {s}", .{msg});
        std.process.abort();
    }
};

comptime {
    if (platform.is_android) @export(&android.start, .{ .name = "main" });
}

const custom = if (platform.is_web) web else android;
pub const std_options: std.Options = if (platform.is_desktop) .{} else .{ .logFn = custom.log };
pub const panic = if (platform.is_desktop) std.debug.FullPanic(std.debug.defaultPanic) else std.debug.FullPanic(custom.panic);

test {
    _ = @import("core/solver.zig");
    _ = @import("core/time.zig");
}
