const std = @import("std");

const SceneId = @import("../scene/id.zig").SceneId;
const SceneManager = @import("../scene/manager.zig").SceneManager;
const GlobalState = @import("../global_state.zig");
const Keybinds = @import("../scene/keybinds.zig");

const Time = @import("time.zig").Time;
const win = @import("window.zig");
const platform = @import("platform.zig");
const catalog = @import("catalog.zig");
const Renderer = @import("renderer.zig").Renderer;
const Audio = @import("audio.zig").Audio;
const Progress = @import("progress.zig").Progress;
const Ui = @import("../ui/ui.zig").Ui;
const rl = @import("raylib");

const WindowParams = win.WindowParams;
const Window = win.Window;

pub const Application = struct {
    scene_manager: *SceneManager,
    window: *Window,
    allocator: std.mem.Allocator,
    time: Time,
    frames: u32 = 0,

    pub fn init(allocator: std.mem.Allocator, params: WindowParams) !*Application {
        const window = try Window.init(allocator, params);
        errdefer window.deinit();

        try catalog.loadAll();
        GlobalState.renderer = try .init();
        errdefer GlobalState.renderer.deinit();
        GlobalState.ui = try .init();
        errdefer GlobalState.ui.deinit();
        GlobalState.audio = try .init();
        errdefer GlobalState.audio.deinit();
        GlobalState.progress = .load();
        GlobalState.audio.enabled = GlobalState.progress.sound;
        GlobalState.audio.music.playing = GlobalState.progress.music;
        GlobalState.game_binds = try .import_init("game_binds", allocator);
        errdefer GlobalState.game_binds.deinit();

        const manager = try SceneManager.init(allocator, window);
        errdefer manager.deinit();
        const app = try allocator.create(Application);
        app.* = .{ .scene_manager = manager, .allocator = allocator, .window = window, .time = .init() };
        return app;
    }

    /// Ein Bild. Der Browser ruft das selbst auf, auf dem Desktop macht es run().
    pub fn frame(app: *Application) void {
        platform.beginFrame();
        app.window.syncSize();
        app.time.update(@floatCast(app.window.getTime()));
        // Nach einer Pause (Tab im Hintergrund) nicht alles auf einmal nachholen
        const dt = @min(app.time.delta_time, 0.05);

        GlobalState.renderer.tune(dt);
        GlobalState.ui.begin(dt);
        rl.beginDrawing();
        defer rl.endDrawing();
        app.scene_manager.updateScene(dt) catch |err| std.log.err("Error updating Scene: {}", .{err});
        GlobalState.ui.drawCover();
        GlobalState.audio.update();

        app.frames +|= 1;
        if (app.frames == 2) platform.ready();
    }

    pub fn start(app: *Application) !void {
        try app.scene_manager.initScene();
    }

    pub fn run(app: *Application) !void {
        try app.start();
        while (!app.window.shouldClose() and !GlobalState.quit) app.frame();
    }

    pub fn deinit(self: *Application) void {
        self.scene_manager.deinit();
        GlobalState.game_binds.deinit();
        GlobalState.audio.deinit();
        GlobalState.ui.deinit();
        GlobalState.renderer.deinit();
        self.window.deinit();
        self.allocator.destroy(self);
    }

    pub fn pushScene(self: *Application, comptime scene: type, scene_id: SceneId, is_active: bool) !void {
        try self.scene_manager.addScene(scene, scene_id, is_active);
    }
};
