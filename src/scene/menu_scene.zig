const std = @import("std");
const rl = @import("raylib");
const SceneContext = @import("context.zig").SceneContext;
const SceneId = @import("id.zig").SceneId;
const GlobalState = @import("../global_state.zig");
const platform = @import("../core/platform.zig");
const catalog = @import("../core/catalog.zig");
const theme = @import("../core/theme.zig");
const Icon = @import("../core/icons.zig").Icon;
const Camera = @import("../core/camera.zig").Camera;
const World = @import("../core/world.zig").World;
const Solver = @import("../core/solver.zig").Solver;
const Direction = @import("../core/direction.zig").Direction;

/// Level, die im Hintergrund vorgespielt werden, aus jeder Welt eins
const Shows = [_]usize{ 3, 9, 14, 18, 26, 31 };

pub const MenuScene = struct {
    allocator: std.mem.Allocator,
    world: World,
    camera: Camera,
    show: usize,
    route: []Direction,
    at: usize,
    wait: f32,
    time: f32,

    pub fn onStartup(self: *MenuScene, context: *SceneContext) anyerror!void {
        self.allocator = context.allocator;
        // Die Welt, in der man zuletzt war
        self.show = GlobalState.stage;
        self.route = &.{};
        self.camera = .{};
        self.time = 0;
        GlobalState.ui.resetFocus();
        try self.startShow();
    }

    /// Der Loeser spielt im Hintergrund echte Level vor.
    fn startShow(self: *MenuScene) !void {
        const i = Shows[self.show];
        const level = catalog.levels[i];
        const colors = catalog.stages[i / catalog.PerStage].theme;
        GlobalState.ui.colors = colors;
        GlobalState.audio.setMusic(colors.look);
        self.world = .init(level, colors, null);
        self.world.skin = GlobalState.skin();
        self.at = 0;
        self.wait = 1.4;
        self.allocator.free(self.route);
        self.route = &.{};
        var solver: Solver = .{ .gpa = self.allocator };
        defer solver.deinit();
        if (try solver.solve(&level, 50_000)) |s| self.route = s.moves;
        self.camera.snap(self.cameraGoal());
        self.camera.distance *= 1.3;
    }

    /// Tiefer Blick in die Landschaft, der langsam hin und her schwenkt
    fn cameraGoal(self: *MenuScene) Camera.Goal {
        const ui = &GlobalState.ui;
        const l = &self.world.level;
        var target: rl.Vector3 = .{ .x = (@as(f32, @floatFromInt(l.width)) - 1) / 2, .y = 0.5, .z = (@as(f32, @floatFromInt(l.length)) - 1) / 2 };
        const span = @max(7.5, @as(f32, @floatFromInt(@max(l.width, l.length))));
        const yaw = Camera.Default_Yaw + 0.16 * @sin(self.time * 0.13);
        if (ui.portrait()) {
            target.x += 0.6;
            target.z += 0.3;
            return .{ .target = target, .distance = Camera.fit(span * 1.45, span * 2.1, ui.w / ui.h), .pitch = std.math.degreesToRadians(30.0), .yaw = yaw };
        }
        // Im Querformat steht das Level rechts
        target.x -= 1.4;
        target.z += span * 0.36;
        return .{ .target = target, .distance = Camera.fit(span * 2.3, span * 1.5, ui.w / ui.h), .pitch = std.math.degreesToRadians(25.0), .yaw = yaw };
    }

    pub fn onUpdate(self: *MenuScene, context: *SceneContext, delta_time: f32) anyerror!void {
        const ui = &GlobalState.ui;
        self.time += delta_time;
        self.world.update(delta_time);
        self.wait -= delta_time;
        if (self.world.finished and self.wait < -1.4) {
            if (ui.close()) {
                self.show = (self.show + 1) % Shows.len;
                try self.startShow();
            }
        } else if (self.world.idle() and self.wait <= 0 and self.at < self.route.len) {
            // Der Loeser kennt die echten Richtungen, move() dreht sie bei Verwirrung noch einmal um
            const d = self.route[self.at];
            self.world.move(if (self.world.state.confused > 0) d.inv() else d);
            self.at += 1;
            self.wait = 0.42;
        }
        self.camera.follow(self.cameraGoal(), delta_time * 0.5);
        try self.world.draw(&GlobalState.renderer, &self.camera, rl.getScreenWidth(), rl.getScreenHeight());

        if (platform.escapePressed()) platform.leave();
        ui.navigate();
        ui.beginDraw();
        defer ui.endDraw();
        const portrait = ui.portrait();
        const bw: f32 = if (portrait) 860 else 640;
        const x: f32 = if (portrait) (ui.w - bw) / 2 else 110;
        const h = 112;
        const gap = 32;
        const half = (bw - gap) / 2;
        const cx = x + bw / 2;
        const title_y: f32 = if (portrait) ui.h * 0.075 else 130;
        ui.shout("Cubescape", cx, title_y + 5 * @sin(self.time * 1.2), if (portrait) 196 else 158, .center);
        const total = GlobalState.progress.total();
        ui.icon(.crown, cx - 118, title_y + if (portrait) @as(f32, 216) else 178, 54, theme.gold);
        var buf: [32]u8 = undefined;
        ui.shout(std.fmt.bufPrintZ(&buf, "{d} / {d}", .{ total, catalog.Count * 3 }) catch "", cx - 48, title_y + if (portrait) @as(f32, 218) else 180, 50, .left);

        var y: f32 = if (portrait) ui.h - 3 * h - 2 * gap - 24 - 110 else 500;
        if (ui.button(.{ .x = x, .y = y, .width = bw, .height = h + 24 }, "Spielen", .{ .fill = theme.sides[3], .size = 66 })) try self.go(context, .levels);
        y += h + 24 + gap;
        if (ui.button(.{ .x = x, .y = y, .width = half, .height = h }, "Steine", .{ .icon = .stone })) try self.go(context, .stones);
        if (ui.button(.{ .x = x + half + gap, .y = y, .width = half, .height = h }, "Bauen", .{ .icon = .spawn })) try self.go(context, .editor);
        y += h + gap;
        const p = &GlobalState.progress;
        if (ui.button(.{ .x = x, .y = y, .width = h, .height = h }, "", .{ .icon = if (p.sound) .sound else .mute, .active = !p.sound })) {
            p.sound = !p.sound;
            GlobalState.audio.enabled = p.sound;
            p.save();
            GlobalState.audio.play(.click, 1);
        }
        if (ui.button(.{ .x = x + h + gap, .y = y, .width = h, .height = h }, "", .{ .icon = .music, .active = !p.music })) {
            p.music = !p.music;
            GlobalState.audio.music.playing = p.music;
            p.save();
            GlobalState.audio.play(.click, 1);
        }
        const rest = x + 2 * (h + gap);
        if (platform.is_desktop) {
            const w = (bw - 2 * (h + gap) - gap) / 2;
            if (ui.button(.{ .x = rest, .y = y, .width = w, .height = h }, "Tasten", .{ .size = 40 })) try self.go(context, .controls);
            if (ui.button(.{ .x = rest + w + gap, .y = y, .width = w, .height = h }, "Ende", .{ .size = 40 })) GlobalState.quit = true;
        } else if (ui.button(.{ .x = rest, .y = y, .width = bw - 2 * (h + gap), .height = h }, "Steuerung", .{})) try self.go(context, .controls);
    }

    fn go(self: *MenuScene, context: *SceneContext, scene: SceneId) !void {
        _ = self;
        GlobalState.audio.play(.click, 1);
        try context.switchTo(scene);
    }

    pub fn onCleanup(self: *MenuScene, context: *SceneContext) anyerror!void {
        context.allocator.free(self.route);
        self.route = &.{};
    }
};
