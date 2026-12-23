const std = @import("std");
const rl = @import("raylib");
const SceneContext = @import("context.zig").SceneContext;
const SceneId = @import("id.zig").SceneId;
const GlobalState = @import("../global_state.zig");
const catalog = @import("../core/catalog.zig");
const platform = @import("../core/platform.zig");
const theme = @import("../core/theme.zig");
const rules = @import("../core/rules.zig");
const Direction = rules.Direction;
const player_mod = @import("../core/player.zig");
const Icon = @import("../core/icons.zig").Icon;
const Camera = @import("../core/camera.zig").Camera;
const World = @import("../core/world.zig").World;
const Ui = @import("../ui/ui.zig").Ui;

const Mode = enum { playing, paused, done };

/// So weit muss man wischen, damit der Stein kippt
const SwipeLength = 70.0;

pub const GameScene = struct {
    world: World,
    camera: Camera,
    mode: Mode,
    /// Freie Kamera: Verschiebung gegenueber dem Spieler
    free: bool,
    pan: rl.Vector3,
    queued: ?Direction,
    queued_for: f32,
    swipe: ?rl.Vector2,
    /// Zeit seit dem Gewinnen
    done_time: f32,
    crowns: u8,
    crown_sounds: u8,
    record: bool,

    pub fn onStartup(self: *GameScene, context: *SceneContext) anyerror!void {
        _ = context;
        self.camera = .{};
        self.load();
        var goal = self.cameraGoal();
        goal.distance *= 1.5;
        self.camera.snap(goal);
    }

    fn load(self: *GameScene) void {
        const level = switch (GlobalState.playing) {
            .catalog => |i| &catalog.levels[i],
            .custom => &GlobalState.custom_level,
        };
        const colors = switch (GlobalState.playing) {
            .catalog => |i| catalog.stages[i / catalog.PerStage].theme,
            .custom => &theme.paper,
        };
        GlobalState.ui.colors = colors;
        GlobalState.ui.resetFocus();
        self.world = .init(level.*, colors, &GlobalState.audio);
        self.mode = .playing;
        self.free = false;
        self.pan = .{ .x = 0, .y = 0, .z = 0 };
        self.queued = null;
        self.queued_for = 0;
        self.swipe = null;
        self.done_time = 0;
        self.crown_sounds = 0;
        self.crowns = 0;
        self.record = false;
    }

    pub fn onUpdate(self: *GameScene, context: *SceneContext, delta_time: f32) anyerror!void {
        const ui = &GlobalState.ui;
        const keys = &GlobalState.game_binds;
        if (platform.escapePressed()) {
            if (self.mode == .done) try context.switchTo(if (GlobalState.playing == .custom) .editor else .levels) else self.setPaused(self.mode == .playing);
        }
        if (self.mode == .playing) {
            if (keys.check(.to_menu, .isPressed)) try context.switchTo(.levels);
            if (keys.check(.restart, .isPressed)) self.load();
            if (keys.check(.free_look, .isPressed)) self.toggleFree();
        }

        if (self.mode != .paused) {
            self.world.update(delta_time);
            if (self.mode == .playing) self.play(delta_time);
        }
        self.world.player.see_through = keys.check(.hide_player, .isDown) and self.mode == .playing;
        self.camera.shake = @max(self.camera.shake, self.world.shake);
        self.camera.follow(self.cameraGoal(), delta_time);
        if (self.world.finished) try self.finish(delta_time);

        try self.world.draw(&GlobalState.renderer, &self.camera, rl.getScreenWidth(), rl.getScreenHeight());

        ui.beginDraw();
        defer ui.endDraw();
        switch (self.mode) {
            .playing => self.drawHud(ui),
            .paused => {
                ui.navigate();
                try self.drawPause(ui, context);
            },
            .done => {
                if (self.done_time > 0.9) {
                    ui.navigate();
                    try self.drawDone(ui, context);
                }
            },
        }
    }

    pub fn onCleanup(self: *GameScene, context: *SceneContext) anyerror!void {
        _ = self;
        _ = context;
    }

    // ------------------------------------------------------------ Eingabe

    fn play(self: *GameScene, dt: f32) void {
        if (self.free) return self.look(dt);
        const pressed = self.keyDirection(.isPressed);
        if (pressed) |d| self.queue(d);
        if (self.swipeDirection()) |d| self.queue(d);
        self.queued_for -= dt;
        if (self.queued_for <= 0) self.queued = null;

        if (!self.world.idle()) return;
        if (self.queued) |d| {
            self.queued = null;
            self.world.move(d);
        } else if (self.keyDirection(.isDown)) |d| self.world.move(d);
    }

    /// Ein Zug waehrend der Animation wird kurz gemerkt.
    fn queue(self: *GameScene, d: Direction) void {
        self.queued = d;
        self.queued_for = 0.3;
    }

    fn keyDirection(self: *GameScene, how: @import("keybinds.zig").DetectionType) ?Direction {
        _ = self;
        const keys = &GlobalState.game_binds;
        if (keys.check(.roll_north, how)) return .north;
        if (keys.check(.roll_south, how)) return .south;
        if (keys.check(.roll_east, how)) return .east;
        if (keys.check(.roll_west, how)) return .west;
        return null;
    }

    fn swipeDirection(self: *GameScene) ?Direction {
        const ui = &GlobalState.ui;
        if (ui.pointer.pressed) self.swipe = if (self.onHud(ui.pos)) null else ui.pos;
        const from = self.swipe orelse return null;
        // Beim Loslassen noch einmal pruefen, ein schneller Wisch passt zwischen zwei Bilder
        if (!ui.pointer.down) self.swipe = null;
        const d = ui.pos.subtract(from);
        if (d.length() < SwipeLength) return null;
        // Weiterziehen kippt noch einmal
        if (ui.pointer.down) self.swipe = ui.pos;
        return self.screenDirection(d);
    }

    /// Welche Kipprichtung zeigt auf dem Bildschirm am ehesten dorthin?
    fn screenDirection(self: *GameScene, swipe: rl.Vector2) Direction {
        const c = self.camera.target;
        const origin = rl.getWorldToScreen(c, self.camera.camera);
        var best: Direction = .north;
        var best_dot: f32 = -2;
        for (std.enums.values(Direction)) |dir| {
            const d = dir.delta();
            const p = rl.getWorldToScreen(.{ .x = c.x + @as(f32, @floatFromInt(d[0])), .y = c.y, .z = c.z + @as(f32, @floatFromInt(d[1])) }, self.camera.camera);
            const dot = p.subtract(origin).normalize().dotProduct(swipe.normalize());
            if (dot > best_dot) {
                best_dot = dot;
                best = dir;
            }
        }
        return best;
    }

    fn onHud(self: *GameScene, p: rl.Vector2) bool {
        _ = self;
        return p.y < 180 and p.x > GlobalState.ui.w - 470;
    }

    fn toggleFree(self: *GameScene) void {
        self.free = !self.free;
        self.pan = .{ .x = 0, .y = 0, .z = 0 };
    }

    fn look(self: *GameScene, dt: f32) void {
        const ui = &GlobalState.ui;
        var move: rl.Vector2 = .{ .x = 0, .y = 0 };
        const speed = 9 * dt;
        if (self.keyDirection(.isDown)) |d| {
            const v = d.delta();
            move = .{ .x = @as(f32, @floatFromInt(v[0])) * speed, .y = @as(f32, @floatFromInt(v[1])) * speed };
        }
        if (ui.pointer.pressed) self.swipe = if (self.onHud(ui.pos)) null else ui.pos;
        if (!ui.pointer.down) self.swipe = null;
        if (self.swipe) |last| {
            const d = ui.pos.subtract(last).scale(self.camera.distance / 1500);
            self.swipe = ui.pos;
            const s = @sin(self.camera.yaw);
            const c = @cos(self.camera.yaw);
            // rechts auf dem Bildschirm ist (cos, -sin), nach unten ist (sin, cos)
            move.x -= d.x * c + d.y * s * 1.3;
            move.y -= -d.x * s + d.y * c * 1.3;
        }
        self.pan.x = std.math.clamp(self.pan.x + move.x, -14, 14);
        self.pan.z = std.math.clamp(self.pan.z + move.y, -14, 14);
    }

    fn cameraGoal(self: *GameScene) Camera.Goal {
        const ui = &GlobalState.ui;
        const aspect = ui.w / ui.h;
        const p = &self.world.player;
        // Beim Fallen und Gewinnen bleibt die Kamera stehen
        var target = switch (p.animation) {
            .falling, .won, .dropping => player_mod.centerOf(&self.world.shown),
            else => p.center,
        };
        target.y = 0.3;
        // Bei kleinen Leveln ist alles im Bild, bei grossen folgt die Kamera dem Stein
        const level = &self.world.level;
        const wide: f32 = @floatFromInt(@max(level.width, level.length));
        const span = std.math.clamp(wide, 6, 9);
        const follow = std.math.clamp((wide - 5) * 0.1, 0.25, 0.55);
        const middle: rl.Vector3 = .{ .x = (@as(f32, @floatFromInt(level.width)) - 1) / 2, .y = 0.3, .z = (@as(f32, @floatFromInt(level.length)) - 1) / 2 };
        target = middle.lerp(target, follow);
        var goal: Camera.Goal = .{ .target = target, .distance = Camera.fit(span * 1.42, span * 1.36, aspect) };
        if (self.mode == .done) goal.distance *= 0.85;
        if (self.free) {
            goal.target = target.add(self.pan);
            goal.distance *= 1.35;
        }
        if (GlobalState.game_binds.check(.topdown_view, .isDown) and self.mode == .playing) {
            const l = &self.world.level;
            goal.target = .{ .x = (@as(f32, @floatFromInt(l.width)) - 1) / 2, .y = 0, .z = (@as(f32, @floatFromInt(l.length)) - 1) / 2 };
            goal.pitch = Camera.Top_Pitch;
            const all: f32 = @floatFromInt(@max(l.width, l.length));
            goal.distance = Camera.fit(all * 1.6, all * 1.6, aspect);
        }
        return goal;
    }

    fn setPaused(self: *GameScene, paused: bool) void {
        GlobalState.audio.play(.click, 1);
        self.mode = if (paused) .paused else .playing;
        self.swipe = null;
        GlobalState.ui.resetFocus();
    }

    fn finish(self: *GameScene, dt: f32) !void {
        if (self.mode != .done) {
            self.mode = .done;
            self.free = false;
            GlobalState.ui.resetFocus();
            self.crowns = self.world.level.crowns(self.world.state.moves);
            switch (GlobalState.playing) {
                .catalog => |i| self.record = GlobalState.progress.record(i, self.world.state.moves),
                .custom => {},
            }
        }
        self.done_time += dt;
        const n = self.shownCrowns();
        if (n > self.crown_sounds) {
            self.crown_sounds = n;
            GlobalState.audio.play(.crown, 0.9 + 0.13 * @as(f32, @floatFromInt(n)));
        }
    }

    /// Die Kronen erscheinen nacheinander.
    fn shownCrowns(self: *const GameScene) u8 {
        const t = (self.done_time - 1.15) / 0.24;
        if (t < 0) return 0;
        return @min(self.crowns, @as(u8, @intFromFloat(@min(t, 9))) + 1);
    }

    // ------------------------------------------------------------ Oberflaeche

    fn drawHud(self: *GameScene, ui: *Ui) void {
        const m: f32 = 48;
        const level = &self.world.level;
        const moves = self.world.state.moves;
        switch (GlobalState.playing) {
            .catalog => |i| ui.print("{s}  {s}", .{ catalog.id(i), level.name() }, m, m - 6, 44, theme.alpha(ui.colors.ink, 0.7), .left),
            .custom => ui.text("Eigenes Level", m, m - 6, 44, theme.alpha(ui.colors.ink, 0.7), .left),
        }
        ui.print("{d}", .{moves}, m, m + 38, 104, ui.colors.ink, .left);
        var buf: [16]u8 = undefined;
        const w = ui.textWidth(std.fmt.bufPrintZ(&buf, "{d}", .{moves}) catch "", 104);
        if (level.route > 0) {
            // Verrate nicht, dass es noch kuerzer geht: ueber 3 Kronen steht hier nichts
            const possible = @min(3, level.crowns(@max(moves, level.route)));
            ui.crowns(possible, m + w + 26, m + 56, 38, .left);
            const limit = if (possible == 3) level.route else if (possible == 2) level.two_crowns else 0;
            if (limit > 0) ui.print("bis {d} Züge", .{limit}, m + w + 26, m + 100, 34, theme.alpha(ui.colors.ink, 0.7), .left);
        } else ui.text("Züge", m + w + 20, m + 84, 40, theme.alpha(ui.colors.ink, 0.7), .left);

        const b: f32 = 108;
        const gap: f32 = 28;
        const x = ui.w - m - b;
        if (ui.button(.{ .x = x, .y = m, .width = b, .height = b }, "", .{ .icon = .pause })) self.setPaused(true);
        if (ui.button(.{ .x = x - b - gap, .y = m, .width = b, .height = b }, "", .{ .icon = .restart })) {
            GlobalState.audio.play(.click, 1);
            self.load();
            return;
        }
        if (ui.button(.{ .x = x - 2 * (b + gap), .y = m, .width = b, .height = b }, "", .{ .icon = .eye, .active = self.free })) self.toggleFree();

        self.drawNet(ui, m, ui.h - m);
        if (self.world.state.confused > 0) self.drawConfusion(ui);
        if (self.free) {
            const y: f32 = if (ui.portrait()) 230 else 60;
            ui.text("Kamera frei: ziehen zum Umschauen", ui.w / 2, y, 42, ui.colors.ink, .center);
        } else self.drawHint(ui);
    }

    /// Aufgeklappter Spielstein: Mitte ist der Boden, rundherum die Seiten, rechts aussen die Oberseite.
    fn drawNet(self: *GameScene, ui: *Ui, left: f32, bottom: f32) void {
        const s: f32 = 86;
        const g: f32 = 8;
        ui.block(.{ .x = left - 22, .y = bottom - 3 * (s + g) - 14, .width = 4 * (s + g) + 36, .height = 3 * (s + g) + 36 }, 12, theme.alpha(ui.colors.panel, 0.8));
        const places = [6][2]f32{ .{ 1, 1 }, .{ 1, 0 }, .{ 2, 1 }, .{ 1, 2 }, .{ 0, 1 }, .{ 3, 1 } };
        for (places, 0..) |p, i| {
            const x = left + p[0] * (s + g);
            const y = bottom - (3 - p[1]) * (s + g) + g;
            const color = theme.sides[self.world.player.faces[i]];
            if (i == 0) ui.block(.{ .x = x - 7, .y = y - 7, .width = s + 14, .height = s + 14 }, 8, ui.colors.ink);
            if (i != 0) ui.block(.{ .x = x - 3, .y = y - 3, .width = s + 6, .height = s + 6 }, 7, theme.mix(color, .black, 0.28));
            ui.block(.{ .x = x, .y = y, .width = s, .height = s }, 7, color);
            if (Icon.ofEffect(self.world.shown.sides[i])) |ic| {
                ui.block(.{ .x = x + 7, .y = y + 7, .width = s - 14, .height = s - 14 }, 5, .{ .r = 24, .g = 26, .b = 34, .a = 255 });
                ui.icon(ic, x + 14, y + 14, s - 28, theme.mix(player_mod.effectColor(self.world.shown.sides[i]), .white, 0.25));
            }
        }
    }

    fn drawConfusion(self: *GameScene, ui: *Ui) void {
        const n = self.world.state.confused;
        const w: f32 = 560;
        const y: f32 = if (ui.portrait()) 250 else 48;
        const wobble = 6 * @sin(ui.time * 14);
        const r: rl.Rectangle = .{ .x = (ui.w - w) / 2 + wobble, .y = y, .width = w, .height = 96 };
        ui.block(r, 10, theme.confusion);
        ui.icon(.confusion, r.x + 24, r.y + 16, 64, .white);
        ui.print("Verdreht! Noch {d}", .{n}, r.x + 110, r.y + 24, 48, .white, .left);
    }

    fn drawHint(self: *GameScene, ui: *Ui) void {
        const hint = self.world.level.hint();
        const moves = self.world.state.moves;
        if (hint.len == 0 or moves > 5 or GlobalState.game_binds.check(.topdown_view, .isDown)) return;
        const portrait = ui.portrait();
        const w: f32 = if (portrait) ui.w - 96 else @min(900, ui.w - 2 * 500);
        const size: f32 = 40;
        const first = GlobalState.playing == .catalog and GlobalState.playing.catalog == 0;
        const how: []const u8 = if (ui.pointer.touch) "Wische in die Richtung, in die der Stein kippen soll." else "Pfeiltasten oder ziehen mit der Maus.";
        const h1 = ui.paragraph(hint, 0, 0, w - 80, size, .white, .center, false);
        const h2 = if (first) ui.paragraph(how, 0, 0, w - 80, size, .white, .center, false) + 12 else 0;
        const h = h1 + h2 + 48;
        // Oben, damit das Level frei bleibt; bei Verwirrung ist dort schon die Warnung
        if (self.world.state.confused > 0) return;
        const r: rl.Rectangle = .{ .x = (ui.w - w) / 2, .y = if (portrait) 236 else 40, .width = w, .height = h };
        ui.panel(r);
        _ = ui.paragraph(hint, ui.w / 2, r.y + 28, w - 80, size, ui.colors.ink, .center, true);
        if (first) _ = ui.paragraph(how, ui.w / 2, r.y + 40 + h1, w - 80, size, theme.alpha(ui.colors.ink, 0.65), .center, true);
    }

    fn drawPause(self: *GameScene, ui: *Ui, context: *SceneContext) !void {
        ui.dim(0.72);
        const saved = self.world.checkpoint.cell != null;
        const rows: f32 = if (saved) 5 else 4;
        const w: f32 = 700;
        const bh: f32 = 100;
        const gap: f32 = 32;
        const h = 170 + rows * (bh + gap) + 20;
        const r: rl.Rectangle = .{ .x = (ui.w - w) / 2, .y = (ui.h - h) / 2, .width = w, .height = h };
        ui.panel(r);
        ui.text("Pause", ui.w / 2, r.y + 44, 84, ui.colors.ink, .center);
        const x = r.x + 60;
        var y = r.y + 170;
        if (ui.button(.{ .x = x, .y = y, .width = w - 120, .height = bh }, "Weiter", .{ .fill = theme.sides[3] })) self.setPaused(false);
        y += bh + gap;
        if (saved) {
            if (ui.button(.{ .x = x, .y = y, .width = w - 120, .height = bh }, "Zur letzten Fahne", .{ .icon = .checkpoint })) {
                self.setPaused(false);
                self.world.returnToCheckpoint();
            }
            y += bh + gap;
        }
        if (ui.button(.{ .x = x, .y = y, .width = w - 120, .height = bh }, "Neustart", .{ .icon = .restart })) return self.load();
        y += bh + gap;
        const custom = GlobalState.playing == .custom;
        if (ui.button(.{ .x = x, .y = y, .width = w - 120, .height = bh }, if (custom) "Zurück zum Bauen" else "Levelauswahl", .{}))
            try context.switchTo(if (custom) SceneId.editor else SceneId.levels);
        y += bh + gap;
        if (ui.button(.{ .x = x, .y = y, .width = w - 120, .height = bh }, "Hauptmenü", .{})) try context.switchTo(.menu);
    }

    fn drawDone(self: *GameScene, ui: *Ui, context: *SceneContext) !void {
        const t = std.math.clamp((self.done_time - 0.9) / 0.35, 0, 1);
        const e = 1 - (1 - t) * (1 - t) * (1 - t);
        ui.dim(0.6 * t);
        const w: f32 = 860;
        const h: f32 = 690;
        const r: rl.Rectangle = .{ .x = (ui.w - w) / 2, .y = (ui.h - h) / 2 + (1 - e) * 500, .width = w, .height = h };
        ui.panel(r);
        const c = ui.w / 2;
        const moves = self.world.state.moves;
        const title: [:0]const u8 = switch (self.crowns) {
            5 => "Kürzer als wir!",
            3 => "Unsere Route!",
            2 => "Stark!",
            else => "Geschafft!",
        };
        ui.text(title, c, r.y + 46, 88, ui.colors.ink, .center);

        const total = @max(3, self.crowns);
        const size: f32 = if (total == 5) 128 else 150;
        const gap: f32 = 26;
        const shown = self.shownCrowns();
        // Die 4. und 5. Krone sind geheim, bis man sie bekommt
        const slots: u8 = if (shown > 3) 5 else 3;
        const row = @as(f32, @floatFromInt(slots)) * (size + gap) - gap;
        for (0..slots) |i| {
            const on = i < shown;
            const since = self.done_time - 1.15 - 0.24 * @as(f32, @floatFromInt(i));
            const pop: f32 = if (on) 1 + 0.45 * @max(0, 1 - since * 5) else 1;
            const s = size * pop;
            const x = c - row / 2 + @as(f32, @floatFromInt(i)) * (size + gap) + (size - s) / 2;
            ui.icon(.crown, x, r.y + 178 + (size - s) / 2, s, if (on) theme.gold else theme.alpha(ui.colors.ink, 0.15));
        }
        if (moves == 1) ui.text("1 Zug", c, r.y + 352, 56, ui.colors.ink, .center) else ui.print("{d} Züge", .{moves}, c, r.y + 352, 56, ui.colors.ink, .center);
        const level = &self.world.level;
        if (level.route > 0) {
            if (self.crowns == 5) {
                ui.print("Unsere Route braucht {d}.", .{level.route}, c, r.y + 420, 42, theme.alpha(ui.colors.ink, 0.7), .center);
            } else if (self.crowns < 3) {
                ui.print("3 Kronen gibt es bei {d} Zügen.", .{level.route}, c, r.y + 420, 42, theme.alpha(ui.colors.ink, 0.7), .center);
            } else if (self.record) ui.text("Neuer Rekord", c, r.y + 420, 42, theme.alpha(ui.colors.ink, 0.7), .center);
        }

        const y = r.y + h - 160;
        const custom = GlobalState.playing == .custom;
        const side: f32 = 110;
        if (ui.button(.{ .x = r.x + 60 + 2 * (side + 30), .y = y, .width = w - 120 - 2 * (side + 30), .height = side }, if (custom) "Weiter bauen" else "Weiter", .{ .fill = theme.sides[3], .size = 54 })) {
            GlobalState.audio.play(.click, 1);
            if (custom) return context.switchTo(.editor);
            const i = GlobalState.playing.catalog;
            const last_of_stage = (i + 1) % catalog.PerStage == 0;
            if (last_of_stage) {
                if (i + 1 < catalog.Count) GlobalState.stage = (i + 1) / catalog.PerStage;
                return context.switchTo(.levels);
            }
            GlobalState.playing = .{ .catalog = i + 1 };
            return self.load();
        }
        if (ui.button(.{ .x = r.x + 60, .y = y, .width = side, .height = side }, "", .{ .icon = .back })) try context.switchTo(if (custom) SceneId.editor else SceneId.levels);
        if (ui.button(.{ .x = r.x + 60 + side + 30, .y = y, .width = side, .height = side }, "", .{ .icon = .restart })) self.load();
    }
};
