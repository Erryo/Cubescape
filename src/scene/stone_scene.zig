const std = @import("std");
const rl = @import("raylib");
const SceneContext = @import("context.zig").SceneContext;
const GlobalState = @import("../global_state.zig");
const platform = @import("../core/platform.zig");
const catalog = @import("../core/catalog.zig");
const skins = @import("../core/skins.zig");
const theme = @import("../core/theme.zig");
const Level = @import("../core/level.zig").Level;
const Camera = @import("../core/camera.zig").Camera;
const World = @import("../core/world.zig").World;

/// Steine anschauen und auswaehlen. Neue gibt es fuer Kronen.
pub const StoneScene = struct {
    world: World,
    camera: Camera,
    shown: usize,
    time: f32,
    spin: f32,
    swipe: ?f32,

    pub fn onStartup(self: *StoneScene, context: *SceneContext) anyerror!void {
        _ = context;
        const colors = catalog.stages[GlobalState.stage].theme;
        GlobalState.ui.colors = colors;
        GlobalState.ui.resetFocus();
        var level: Level = .{ .width = 3, .length = 3, .spawn = .{ .x = 1, .y = 1 } };
        for (0..3) |y| for (0..3) |x| level.set(.{ .x = @intCast(x), .y = @intCast(y) }, .simple);
        self.world = .init(level, colors, null);
        self.world.intro = 10;
        self.world.player.start(.none);
        self.shown = @min(GlobalState.progress.skin, skins.all.len - 1);
        self.time = 0;
        self.spin = 0;
        self.swipe = null;
        self.camera = .{};
        self.camera.snap(self.goal());
        self.camera.distance *= 1.6;
    }

    fn goal(self: *StoneScene) Camera.Goal {
        _ = self;
        const ui = &GlobalState.ui;
        const aspect = ui.w / ui.h;
        return .{
            .target = .{ .x = if (ui.portrait()) 1.5 else 1.3, .y = if (ui.portrait()) 0.6 else -0.1, .z = 1.2 },
            .distance = if (ui.portrait()) Camera.fit(5.6, 8, aspect) else Camera.fit(9, 6.6, aspect),
            .pitch = std.math.degreesToRadians(28.0),
        };
    }

    pub fn onUpdate(self: *StoneScene, context: *SceneContext, dt: f32) anyerror!void {
        const ui = &GlobalState.ui;
        const skin = &skins.all[self.shown];
        const total = GlobalState.progress.total();
        const open = total >= skin.needs;
        self.time += dt;
        self.spin *= @exp(-5 * dt);
        self.world.update(dt);
        self.world.skin = skin;
        const p = &self.world.player;
        const y = 1.35 + 0.12 * @sin(self.time * 1.6);
        p.center = .{ .x = 1, .y = y, .z = 1 };
        p.transform = rl.Matrix.rotateY(self.time * 0.7 + self.spin).multiply(.translate(1, y, 1));
        self.camera.follow(self.goal(), dt);
        try self.world.draw(&GlobalState.renderer, &self.camera, rl.getScreenWidth(), rl.getScreenHeight());

        ui.navigate();
        ui.beginDraw();
        defer ui.endDraw();
        const m: f32 = 48;
        if (ui.button(.{ .x = m, .y = m, .width = 104, .height = 104 }, "", .{ .icon = .back }) or platform.escapePressed()) try context.switchTo(.menu);
        ui.chip(.crown, theme.gold, total, catalog.Count * 3, ui.w - m, m + 10);
        const c = ui.w / 2;
        ui.shout("Steine", c, if (ui.portrait()) 200 else 44, 92, .center);

        const w = @min(940, ui.w - 2 * m);
        const h: f32 = 330;
        const r: rl.Rectangle = .{ .x = c - w / 2, .y = ui.h - h - if (ui.portrait()) @as(f32, 150) else 60, .width = w, .height = h };
        ui.panel(r);
        ui.text(skin.name, c, r.y + 34, 72, ui.colors.ink, .center);
        const used = GlobalState.progress.skin == self.shown;
        if (!open) {
            ui.icon(.crown, c - 170, r.y + 128, 46, theme.gold);
            ui.print("Ab {d} Kronen", .{skin.needs}, c - 108, r.y + 128, 46, theme.alpha(ui.colors.ink, 0.7), .left);
        } else ui.text(if (used) "Mit diesem Stein spielst du" else "Freigeschaltet", c, r.y + 128, 40, theme.alpha(ui.colors.ink, 0.7), .center);
        const n = skins.all.len;
        if (ui.button(.{ .x = r.x + 40, .y = r.y + h - 134, .width = 108, .height = 108 }, "", .{ .icon = .back })) self.turn(n - 1);
        if (ui.button(.{ .x = r.x + w - 148, .y = r.y + h - 134, .width = 108, .height = 108 }, "", .{ .icon = .next })) self.turn(1);
        if (ui.button(.{ .x = r.x + 178, .y = r.y + h - 134, .width = w - 356, .height = 108 }, if (used) "Gewählt" else if (open) "Nehmen" else "Gesperrt", .{ .fill = if (used) theme.goal else theme.sides[3], .disabled = !open or used, .icon = if (used) .check else if (open) null else .lock })) {
            GlobalState.audio.play(.pickup, 1);
            GlobalState.progress.skin = self.shown;
            GlobalState.progress.save();
            self.spin = 6;
        }

        if (ui.pointer.pressed) self.swipe = if (ui.pos.y < r.y) ui.pos.x else null;
        if (ui.pointer.released) if (self.swipe) |x| {
            if (@abs(ui.pos.x - x) > 160) self.turn(if (ui.pos.x < x) 1 else n - 1);
            self.swipe = null;
        };
    }

    fn turn(self: *StoneScene, by: usize) void {
        GlobalState.audio.play(.click, 1);
        self.shown = (self.shown + by) % skins.all.len;
        self.spin = 3;
    }

    pub fn onCleanup(self: *StoneScene, context: *SceneContext) anyerror!void {
        _ = self;
        _ = context;
    }
};
