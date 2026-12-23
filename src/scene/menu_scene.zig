const std = @import("std");
const rl = @import("raylib");
const SceneContext = @import("context.zig").SceneContext;
const SceneId = @import("id.zig").SceneId;
const GlobalState = @import("../global_state.zig");
const platform = @import("../core/platform.zig");
const catalog = @import("../core/catalog.zig");
const theme = @import("../core/theme.zig");
const Camera = @import("../core/camera.zig").Camera;
const World = @import("../core/world.zig").World;
const Solver = @import("../core/solver.zig").Solver;
const Direction = @import("../core/direction.zig").Direction;

/// Level, die im Hintergrund vorgespielt werden
const Shows = [_]usize{ 11, 6, 8, 12, 3 };

pub const MenuScene = struct {
    allocator: std.mem.Allocator,
    world: World,
    camera: Camera,
    show: usize,
    route: []Direction,
    at: usize,
    wait: f32,

    pub fn onStartup(self: *MenuScene, context: *SceneContext) anyerror!void {
        self.allocator = context.allocator;
        self.show = 0;
        self.route = &.{};
        self.camera = .{};
        GlobalState.ui.colors = &theme.paper;
        GlobalState.ui.resetFocus();
        try self.startShow();
        self.camera.snap(self.cameraGoal());
    }

    /// Der Loeser spielt im Hintergrund echte Level vor.
    fn startShow(self: *MenuScene) !void {
        const level = catalog.levels[Shows[self.show]];
        self.world = .init(level, &theme.paper, null);
        self.at = 0;
        self.wait = 0.4;
        self.allocator.free(self.route);
        self.route = &.{};
        var solver: Solver = .{ .gpa = self.allocator };
        defer solver.deinit();
        if (try solver.solve(&level, 50_000)) |s| self.route = s.moves;
    }

    fn cameraGoal(self: *MenuScene) Camera.Goal {
        const ui = &GlobalState.ui;
        const l = &self.world.level;
        var target: rl.Vector3 = .{ .x = (@as(f32, @floatFromInt(l.width)) - 1) / 2, .y = 0, .z = (@as(f32, @floatFromInt(l.length)) - 1) / 2 };
        const span: f32 = @floatFromInt(@max(l.width, l.length));
        // Im Querformat steht das Level rechts, im Hochformat unten
        if (ui.portrait()) {
            target.x -= 0.2;
            target.z -= 0.6;
            return .{ .target = target, .distance = Camera.fit(span * 1.6, span * 2.0, ui.w / ui.h), .yaw = Camera.Default_Yaw };
        }
        target.x -= 1.2;
        target.z += span * 0.42;
        return .{ .target = target, .distance = Camera.fit(span * 2.5, span * 1.5, ui.w / ui.h), .yaw = Camera.Default_Yaw };
    }

    pub fn onUpdate(self: *MenuScene, context: *SceneContext, delta_time: f32) anyerror!void {
        const ui = &GlobalState.ui;
        self.world.update(delta_time);
        self.wait -= delta_time;
        if (self.world.finished and self.wait < -1.8) {
            self.show = (self.show + 1) % Shows.len;
            try self.startShow();
        } else if (self.world.idle() and self.wait <= 0 and self.at < self.route.len) {
            // Der Loeser kennt die echten Richtungen, move() dreht sie bei Verwirrung noch einmal um
            const d = self.route[self.at];
            self.world.move(if (self.world.state.confused > 0) d.inv() else d);
            self.at += 1;
            self.wait = 0.36;
        }
        self.camera.follow(self.cameraGoal(), delta_time);
        try self.world.draw(&GlobalState.renderer, &self.camera, rl.getScreenWidth(), rl.getScreenHeight());

        if (platform.escapePressed()) platform.leave();
        ui.navigate();
        ui.beginDraw();
        defer ui.endDraw();
        const portrait = ui.portrait();
        const bw: f32 = if (portrait) 700 else 560;
        const x: f32 = if (portrait) (ui.w - bw) / 2 else 130;
        var y: f32 = if (portrait) ui.h * 0.50 else 470;
        const title: f32 = if (portrait) 190 else 184;
        ui.text("Cubescape", if (portrait) ui.w / 2 else x - 8, if (portrait) ui.h * 0.075 else 170, title, ui.colors.ink, if (portrait) .center else .left);
        const total = GlobalState.progress.total();
        if (total > 0) {
            const cy: f32 = if (portrait) ui.h * 0.075 + 215 else 372;
            const cx = if (portrait) ui.w / 2 - 100 else x;
            ui.icon(.crown, cx, cy, 54, theme.gold);
            ui.print("{d} / {d}", .{ total, catalog.Count * 3 }, cx + 72, cy + 2, 50, ui.colors.ink, .left);
        }

        const h = 104;
        if (portrait) y = ui.h - 4 * (h + 34) - 90;
        if (ui.button(.{ .x = x, .y = y, .width = bw, .height = h }, "Spielen", .{ .fill = theme.sides[3], .size = 54 })) {
            GlobalState.audio.play(.click, 1);
            try context.switchTo(.levels);
        }
        y += h + 34;
        if (ui.button(.{ .x = x, .y = y, .width = bw, .height = h }, "Level bauen", .{})) {
            GlobalState.audio.play(.click, 1);
            try context.switchTo(.editor);
        }
        y += h + 34;
        if (ui.button(.{ .x = x, .y = y, .width = bw, .height = h }, "Steuerung", .{})) {
            GlobalState.audio.play(.click, 1);
            try context.switchTo(.controls);
        }
        y += h + 34;
        const sound = GlobalState.audio.enabled;
        if (ui.button(.{ .x = x, .y = y, .width = h, .height = h }, "", .{ .icon = if (sound) .sound else .mute })) {
            GlobalState.audio.enabled = !sound;
            GlobalState.progress.sound = !sound;
            GlobalState.progress.save();
            GlobalState.audio.play(.click, 1);
        }
        if (platform.is_desktop) {
            if (ui.button(.{ .x = x + h + 30, .y = y, .width = bw - h - 30, .height = h }, "Beenden", .{})) GlobalState.quit = true;
        }
    }

    pub fn onCleanup(self: *MenuScene, context: *SceneContext) anyerror!void {
        context.allocator.free(self.route);
        self.route = &.{};
    }
};
