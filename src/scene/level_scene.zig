const std = @import("std");
const rl = @import("raylib");
const SceneContext = @import("context.zig").SceneContext;
const GlobalState = @import("../global_state.zig");
const catalog = @import("../core/catalog.zig");
const platform = @import("../core/platform.zig");
const theme = @import("../core/theme.zig");
const lvl = @import("../core/level.zig");
const Level = lvl.Level;
const Cell = lvl.Cell;
const player_mod = @import("../core/player.zig");
const Camera = @import("../core/camera.zig").Camera;
const world_mod = @import("../core/world.zig");
const World = world_mod.World;
const Ui = @import("../ui/ui.zig").Ui;

/// Weltkarte: ein Pfad durch die Landschaft, jedes Level ist eine Station.
/// Der Stein huepft zu der Station, die man antippt.
pub const LevelScene = struct {
    camera: Camera,
    map: World,
    selected: usize,
    /// Station, zu der der Stein gerade unterwegs ist
    at: usize,
    from: usize,
    hop: f32,
    swipe: ?f32,
    next_stage: ?usize,
    /// Im Demo darf man gesperrte Welten trotzdem oeffnen
    open_all: bool,

    /// Stationen in der Reihenfolge der Level, dazwischen gerade Wege
    const Stops = [catalog.PerStage]Cell{
        .{ .x = 8, .y = 4 }, .{ .x = 8, .y = 0 }, .{ .x = 4, .y = 0 },
        .{ .x = 4, .y = 4 }, .{ .x = 0, .y = 4 }, .{ .x = 0, .y = 0 },
    };

    pub fn onStartup(self: *LevelScene, context: *SceneContext) anyerror!void {
        _ = context;
        self.open_all = false;
        self.next_stage = null;
        self.swipe = null;
        self.camera = .{};
        GlobalState.ui.resetFocus();
        self.showStage();
    }

    fn path(stage: usize) Level {
        var level: Level = .{ .width = 9, .length = 5, .size = .{ .w = 1, .l = 1, .h = 2 } };
        level.setName(catalog.stages[stage].name);
        for (Stops[0 .. Stops.len - 1], Stops[1..]) |a, b| {
            var c = a;
            while (true) {
                level.set(c, .simple);
                if (c.eql(b)) break;
                c.x += std.math.sign(b.x - c.x);
                c.y += std.math.sign(b.y - c.y);
            }
        }
        level.spawn = Stops[0];
        return level;
    }

    fn showStage(self: *LevelScene) void {
        const stage = GlobalState.stage;
        const colors = catalog.stages[stage].theme;
        GlobalState.ui.colors = colors;
        GlobalState.audio.setMusic(colors.look);
        // Der Stein wartet beim naechsten Level, das noch nicht geschafft ist
        self.selected = 0;
        for (0..catalog.PerStage) |i| {
            if (GlobalState.progress.best[stage * catalog.PerStage + i] == 0) {
                self.selected = i;
                break;
            }
        }
        if (GlobalState.playing == .catalog and GlobalState.playing.catalog / catalog.PerStage == stage and GlobalState.returning)
            self.selected = GlobalState.playing.catalog % catalog.PerStage;
        GlobalState.returning = false;
        self.at = self.selected;
        self.hop = 1;
        self.map = .init(path(stage), colors, null);
        self.map.still = true;
        self.map.skin = GlobalState.skin();
        self.map.player.start(.none);
        self.camera.snap(self.goal());
        self.camera.distance *= 1.35;
        self.camera.yaw -= 0.25;
    }

    fn goal(self: *LevelScene) Camera.Goal {
        _ = self;
        const ui = &GlobalState.ui;
        const aspect = ui.w / ui.h;
        var g: Camera.Goal = .{ .target = .{ .x = 4, .y = 0, .z = 2 }, .distance = 0, .pitch = std.math.degreesToRadians(if (ui.portrait()) @as(f32, 40) else 34) };
        g.distance = if (ui.portrait()) Camera.fit(9.8, 13.5, aspect) else Camera.fit(18, 9.6, aspect);
        // Im Hochformat braucht unten die Karte Platz, im Querformat rechts
        if (ui.portrait()) {
            g.target.x += 1.1;
            g.target.z += 0.65;
        } else {
            g.target.x += 1.5 + 0.4;
            g.target.z -= 2.6 - 0.25;
        }
        return g;
    }

    fn stop(i: usize) rl.Vector3 {
        return world_mod.cellPos(Stops[i], 1);
    }

    fn moveStone(self: *LevelScene, dt: f32) void {
        const p = &self.map.player;
        if (self.at != self.selected and self.hop >= 1) {
            self.at = if (self.selected > self.at) self.at + 1 else self.at - 1;
            self.hop = 0;
            GlobalState.audio.play(.dash, 1);
        }
        if (self.hop < 1) {
            self.hop = @min(1, self.hop + dt / 0.30);
            if (self.hop >= 1) {
                self.map.hit_at = stop(self.at);
                self.map.hit_time = self.map.time;
                GlobalState.audio.play(.roll, 1);
                self.from = self.at;
            }
        }
        const t = self.hop * self.hop * (3 - 2 * self.hop);
        var c = stop(self.from).lerp(stop(self.at), t);
        c.y += 1.5 * @sin(std.math.pi * self.hop);
        const spin = rl.Matrix.rotateY(std.math.pi / 2.0 * t);
        p.center = c;
        p.transform = spin.multiply(.translate(c.x, c.y, c.z));
    }

    pub fn onUpdate(self: *LevelScene, context: *SceneContext, delta_time: f32) anyerror!void {
        const ui = &GlobalState.ui;
        const progress = &GlobalState.progress;
        if (self.next_stage) |s| if (ui.close()) {
            GlobalState.stage = s;
            self.next_stage = null;
            self.open_all = false;
            self.showStage();
        };
        if (self.hop >= 1) self.from = self.at;
        const stage = GlobalState.stage;
        const info = catalog.stages[stage];
        const open = progress.unlocked(stage) or self.open_all;

        self.map.update(delta_time);
        self.moveStone(delta_time);
        self.camera.follow(self.goal(), delta_time);
        try self.map.draw(&GlobalState.renderer, &self.camera, rl.getScreenWidth(), rl.getScreenHeight());

        ui.beginDraw();
        defer ui.endDraw();
        const portrait = ui.portrait();
        const m: f32 = 48;
        // Tasten: links und rechts waehlt das Level, Bild auf/ab die Welt
        if (rl.isKeyPressed(.right) or rl.isKeyPressed(.up)) self.choose(@min(self.selected + 1, catalog.PerStage - 1));
        if (rl.isKeyPressed(.left) or rl.isKeyPressed(.down)) self.choose(self.selected -| 1);
        if (rl.isKeyPressed(.page_down) and stage + 1 < catalog.stages.len) self.changeStage(stage + 1);
        if (rl.isKeyPressed(.page_up) and stage > 0) self.changeStage(stage - 1);

        if (ui.button(.{ .x = m, .y = m, .width = 104, .height = 104 }, "", .{ .icon = .back }) or platform.escapePressed())
            try context.switchTo(.menu);
        const total = progress.total();
        ui.chip(.crown, theme.gold, total, catalog.Count * 3, ui.w - m, m + 10);

        // Name der Welt
        const cx = if (portrait) ui.w / 2 else ui.w - m - 330;
        const head: f32 = if (portrait) 190 else 176;
        var buf: [16]u8 = undefined;
        ui.shout(std.fmt.bufPrintZ(&buf, "Welt {d}", .{stage + 1}) catch "", cx, head, 40, .center);
        ui.shout(info.name, cx, head + 42, 92, .center);
        ui.shout(info.about, cx, head + 142, 42, .center);

        // Nummern ueber den Stationen
        if (open) for (0..catalog.PerStage) |k| {
            const i = stage * catalog.PerStage + k;
            const done = progress.crowns(i);
            var p = rl.getWorldToScreen(world_mod.cellPos(Stops[k], if (self.at == k) 2.35 else 0.5), self.camera.camera).scale(1 / ui.scale);
            const active = self.selected == k;
            const s: f32 = if (active) 116 else 100;
            p.y -= s / 2;
            const r: rl.Rectangle = .{ .x = p.x - s / 2, .y = p.y - s / 2, .width = s, .height = s };
            const hit = ui.touch(.{ .x = r.x - 20, .y = r.y - 20, .width = s + 40, .height = s + 130 }, false);
            const fill = if (active) theme.sides[3] else if (done > 0) theme.goal else ui.colors.panel;
            const lift: f32 = if (active) 5 * @sin(ui.time * 4) else 0;
            ui.block(.{ .x = r.x, .y = r.y + 10 + lift, .width = s, .height = s }, 12, theme.mix(fill, .black, 0.4));
            ui.block(.{ .x = r.x, .y = r.y + lift, .width = s, .height = s }, 12, fill);
            ui.print("{d}", .{k + 1}, p.x, r.y + s / 2 - 34 + lift, 68, if (active or done > 0) .white else ui.colors.ink, .center);
            if (done > 0) ui.crowns(done, p.x, r.y + s + 16 + lift, 30, .center);
            if (hit.clicked) {
                if (active) try self.play(context) else self.choose(k);
            }
        };

        // Karte mit dem ausgewaehlten Level
        const w: f32 = if (portrait) ui.w - 2 * m else 660;
        const h: f32 = 430;
        const r: rl.Rectangle = .{ .x = if (portrait) m else ui.w - w - m, .y = if (portrait) ui.h - h - 160 else ui.h - h - 200, .width = w, .height = h };
        ui.panel(r);
        const c = r.x + w / 2;
        if (open) {
            const i = stage * catalog.PerStage + self.selected;
            const level = &catalog.levels[i];
            ui.print("Level {s}", .{catalog.id(i)}, c, r.y + 36, 38, theme.alpha(ui.colors.ink, 0.6), .center);
            _ = ui.paragraph(level.name(), c, r.y + 80, w - 60, 66, ui.colors.ink, .center, true);
            ui.crowns(progress.crowns(i), c - 10, r.y + 178, 60, .center);
            if (progress.best[i] > 0) {
                ui.print("Bestes Ergebnis: {d} Züge", .{progress.best[i]}, c, r.y + 250, 36, theme.alpha(ui.colors.ink, 0.6), .center);
            } else ui.print("3 Kronen bei {d} Zügen", .{level.route}, c, r.y + 250, 36, theme.alpha(ui.colors.ink, 0.6), .center);
            if (ui.button(.{ .x = r.x + 50, .y = r.y + h - 128, .width = w - 100, .height = 100 }, "Spielen", .{ .fill = theme.sides[3], .size = 54 }) or rl.isKeyPressed(.enter) or rl.isKeyPressed(.space))
                try self.play(context);
        } else {
            ui.icon(.lock, c - 45, r.y + 36, 90, ui.colors.ink);
            ui.print("Noch {d} Kronen", .{info.needs - total}, c, r.y + 142, 60, ui.colors.ink, .center);
            ui.print("Ab {d} Kronen geht es hier weiter.", .{info.needs}, c, r.y + 216, 38, theme.alpha(ui.colors.ink, 0.7), .center);
            if (ui.button(.{ .x = r.x + 50, .y = r.y + h - 128, .width = w - 100, .height = 100 }, "Demo: trotzdem öffnen", .{ .size = 42 })) self.open_all = true;
        }

        // Punkte und Pfeile fuer die Welten
        const py = r.y + h + 66;
        const n: f32 = @floatFromInt(catalog.stages.len);
        for (catalog.stages, 0..) |s, i| {
            const x = c + (@as(f32, @floatFromInt(i)) - (n - 1) / 2) * 62;
            const now = i == stage;
            const size: f32 = if (now) 44 else 28;
            ui.block(.{ .x = x - size / 2 - 4, .y = py - size / 2 - 4, .width = size + 8, .height = size + 8 }, 6, ui.colors.panel);
            ui.block(.{ .x = x - size / 2, .y = py - size / 2, .width = size, .height = size }, 6, if (progress.unlocked(i)) s.theme.side else theme.mix(.gray, .black, 0.3));
        }
        if (ui.button(.{ .x = c - 340, .y = py - 46, .width = 92, .height = 92 }, "", .{ .icon = .back, .disabled = stage == 0 })) self.changeStage(stage - 1);
        if (ui.button(.{ .x = c + 248, .y = py - 46, .width = 92, .height = 92 }, "", .{ .icon = .next, .disabled = stage + 1 == catalog.stages.len })) self.changeStage(stage + 1);

        // Wischen wechselt die Welt
        if (ui.pointer.pressed) self.swipe = ui.pos.x;
        if (ui.pointer.released) {
            if (self.swipe) |x| {
                if (ui.pos.x - x < -220 and stage + 1 < catalog.stages.len) self.changeStage(stage + 1);
                if (ui.pos.x - x > 220 and stage > 0) self.changeStage(stage - 1);
            }
            self.swipe = null;
        }
    }

    fn play(self: *LevelScene, context: *SceneContext) !void {
        if (self.next_stage != null) return;
        if (!GlobalState.progress.unlocked(GlobalState.stage) and !self.open_all) return;
        GlobalState.audio.play(.click, 1);
        GlobalState.playing = .{ .catalog = GlobalState.stage * catalog.PerStage + self.selected };
        try context.switchTo(.game);
    }

    fn choose(self: *LevelScene, k: usize) void {
        if (k == self.selected) return;
        GlobalState.audio.play(.click, 1);
        self.selected = k;
    }

    fn changeStage(self: *LevelScene, stage: usize) void {
        if (self.next_stage != null) return;
        GlobalState.audio.play(.click, 1);
        self.next_stage = stage;
    }

    pub fn onCleanup(self: *LevelScene, context: *SceneContext) anyerror!void {
        _ = self;
        _ = context;
    }
};
