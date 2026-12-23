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
const lvl = @import("../core/level.zig");
const sceneries = @import("../core/scenery.zig");
const Checkpoint = @import("../core/world.zig").Checkpoint;
const World = @import("../core/world.zig").World;
const skins = @import("../core/skins.zig");
const Skin = skins.Skin;
const Solver = @import("../core/solver.zig").Solver;
const Ui = @import("../ui/ui.zig").Ui;

const Mode = enum { playing, paused, done };

/// So weit muss man wischen, damit der Stein kippt
const SwipeLength = 60.0;
/// Kuerzester Abstand zwischen zwei Wischern, falls der Bildschirm beim Loslassen prellt
const SwipePause = 0.12;
/// So viele Zuege merkt sich der Tipp fuer den Weg aus einer Sackgasse
const MaxHistory = 400;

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
    swipe_pause: f32,
    history: [MaxHistory]Checkpoint,
    history_len: usize,
    /// Mitte und Groesse des Levels, so wie es auf dem Bildschirm liegt
    middle: rl.Vector3,
    extent: [2]f32,
    /// Zeit seit dem Gewinnen
    done_time: f32,
    crowns: u8,
    crown_sounds: u8,
    record: bool,
    /// Tipp benutzt: hoechstens zwei Kronen
    helped: bool,
    notice: [:0]const u8,
    notice_time: f32,
    /// Stein, den es durch diesen Sieg neu gibt
    new_skin: ?*const Skin,
    allocator: std.mem.Allocator,

    pub fn onStartup(self: *GameScene, context: *SceneContext) anyerror!void {
        self.allocator = context.allocator;
        GlobalState.returning = true;
        self.camera = .{};
        self.load();
        // Anflug: von weiter weg und flacher, dann schwenkt die Kamera ein
        var goal = self.cameraGoal();
        goal.distance *= 1.9;
        goal.pitch *= 0.62;
        goal.yaw -= 0.35;
        self.camera.snap(goal);
    }

    fn load(self: *GameScene) void {
        const level = switch (GlobalState.playing) {
            .catalog => |i| &catalog.levels[i],
            .custom => &GlobalState.custom_level,
        };
        const colors = switch (GlobalState.playing) {
            .catalog => |i| catalog.stages[i / catalog.PerStage].theme,
            .custom => &theme.meadow,
        };
        GlobalState.ui.colors = colors;
        GlobalState.ui.resetFocus();
        GlobalState.audio.setMusic(colors.look);
        self.world = .init(level.*, colors, &GlobalState.audio);
        self.world.skin = GlobalState.skin();
        self.helped = false;
        self.notice_time = 0;
        self.new_skin = null;
        self.mode = .playing;
        self.free = false;
        self.pan = .{ .x = 0, .y = 0, .z = 0 };
        self.queued = null;
        self.queued_for = 0;
        self.swipe = null;
        self.swipe_pause = 0;
        self.history_len = 0;
        self.measure();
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
            self.notice_time -= delta_time;
            // Im allerersten Level zeigen Pfeile, was zu tun ist
            if (self.mode == .playing and self.isFirst() and self.world.hint == null and self.world.idle()) self.world.hint = self.solveNext(&self.world.state) catch null;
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

    fn isFirst(self: *const GameScene) bool {
        _ = self;
        return GlobalState.playing == .catalog and GlobalState.playing.catalog == 0;
    }

    /// Der naechste Zug auf dem kuerzesten Weg vom Stand `from` zum Ziel, null = Sackgasse
    fn solveNext(self: *GameScene, from: *const rules.State) !?Direction {
        var solver: Solver = .{ .gpa = self.allocator };
        defer solver.deinit();
        const s = (try solver.solveFrom(&self.world.level, from, 600_000)) orelse return null;
        defer self.allocator.free(s.moves);
        if (s.moves.len == 0) return null;
        const d = s.moves[0];
        return if (from.confused > 0) d.inv() else d;
    }

    fn giveHint(self: *GameScene) void {
        if (!self.world.idle() or self.world.hint != null) return;
        GlobalState.audio.play(.click, 1);
        const next = self.solveNext(&self.world.state) catch return self.say("Das ist gerade selbst mir zu knifflig.");
        if (next) |d| {
            self.world.hint = d;
            if (!self.helped) self.say("Mit Tipp gibt es höchstens 2 Kronen.");
            self.helped = true;
        } else self.rescue();
    }

    /// Aus einer Sackgasse zurueck an die letzte Stelle, von der aus es noch einen Weg gibt.
    /// Wer einmal in einer Sackgasse ist, bleibt drin, deshalb reicht eine Suche durch Halbieren.
    fn rescue(self: *GameScene) void {
        const now = self.world.state.moves;
        while (self.history_len > 0 and self.history[self.history_len - 1].state.moves >= now) self.history_len -= 1;
        var good: usize = 0;
        var bad: usize = self.history_len;
        while (good + 1 < bad) {
            const k = (good + bad) / 2;
            if ((self.solveNext(&self.history[k].state) catch null) != null) good = k else bad = k;
        }
        if (self.history_len == 0) return self.load();
        self.world.restore(self.history[good]);
        self.history_len = good;
        self.helped = true;
        self.say("Sackgasse! Zurück, wo es noch weiterging.");
    }

    /// Wie breit und tief das Level auf dem Bildschirm ist, von der Kamera aus gesehen
    fn measure(self: *GameScene) void {
        var buf: [lvl.MaxCells]rl.Vector3 = undefined;
        const s = @sin(Camera.Default_Yaw);
        const c = @cos(Camera.Default_Yaw);
        var lo = [2]f32{ 1e9, 1e9 };
        var hi = [2]f32{ -1e9, -1e9 };
        for (sceneries.footprint(&self.world.level, &buf)) |p| {
            const at = [2]f32{ p.x * c - p.z * s, p.x * s + p.z * c };
            for (0..2) |k| {
                lo[k] = @min(lo[k], at[k]);
                hi[k] = @max(hi[k], at[k]);
            }
        }
        const right = (lo[0] + hi[0]) / 2;
        const near = (lo[1] + hi[1]) / 2;
        self.middle = .{ .x = right * c + near * s, .y = 0.3, .z = -right * s + near * c };
        self.extent = .{ hi[0] - lo[0] + 1.4, hi[1] - lo[1] + 1.4 };
    }

    fn say(self: *GameScene, text: [:0]const u8) void {
        self.notice = text;
        self.notice_time = 2.6;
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
        self.swipe_pause -= dt;
        self.queued_for -= dt;
        if (self.queued_for <= 0) self.queued = null;

        if (!self.world.idle()) return;
        if (self.queued) |d| {
            self.queued = null;
            self.tumble(d);
        } else if (self.keyDirection(.isDown)) |d| self.tumble(d);
    }

    fn tumble(self: *GameScene, d: Direction) void {
        const now = self.world.snapshot();
        // Nach einem Sturz oder an der Fahne sind spaetere Staende ungueltig
        while (self.history_len > 0 and self.history[self.history_len - 1].state.moves >= now.state.moves) self.history_len -= 1;
        if (self.history_len < MaxHistory) {
            self.history[self.history_len] = now;
            self.history_len += 1;
        }
        self.world.move(d);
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
        // Ein Wisch ist genau ein Zug, fuer den naechsten muss der Finger hoch
        self.swipe = null;
        if (self.swipe_pause > 0) return null;
        self.swipe_pause = SwipePause;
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
        const ui = &GlobalState.ui;
        if (p.y < 190 and p.x > ui.w - 470) return true;
        return p.y > ui.h - 210 and p.x > ui.w - 220;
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
        // Das ganze Level bleibt im Bild, die Kamera geht nur ein kleines Stueck mit
        target = self.middle.lerp(target, 0.12);
        const wide = @max(7.6, self.extent[0]) + 0.9;
        const high = @max(5.5, self.extent[1]) * @sin(Camera.Default_Pitch) + 2.6;
        var goal: Camera.Goal = .{ .target = target, .distance = Camera.fit(wide * 1.1, high * 1.2, aspect) };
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
            const level = &self.world.level;
            // Mit Tipp zaehlt das Ergebnis hoechstens so viel wie knapp neben unserer Route
            const moves = if (self.helped) @max(self.world.state.moves, level.route + 1) else self.world.state.moves;
            self.crowns = level.crowns(moves);
            switch (GlobalState.playing) {
                .catalog => |i| {
                    const before = GlobalState.progress.total();
                    self.record = GlobalState.progress.record(i, moves);
                    const after = GlobalState.progress.total();
                    for (&skins.all) |*s| if (s.needs > before and s.needs <= after) {
                        self.new_skin = s;
                    };
                },
                .custom => {},
            }
        }
        self.done_time += dt;
        const n = self.shownCrowns();
        if (n > self.crown_sounds) {
            self.crown_sounds = n;
            // Dreiklang nach oben
            const steps = [_]f32{ 1, 1.25, 1.5, 1.68, 2 };
            GlobalState.audio.play(.crown, 0.75 * steps[n - 1]);
            platform.vibrate(15);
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
        var name_buf: [64]u8 = undefined;
        const name = switch (GlobalState.playing) {
            .catalog => |i| std.fmt.bufPrintZ(&name_buf, "{s}  {s}", .{ catalog.id(i), level.name() }) catch "",
            .custom => "Eigenes Level",
        };
        const left_w = @max(400, ui.textWidth(name, 42) + 48);
        ui.block(.{ .x = m - 24, .y = m - 22, .width = left_w, .height = 180 }, 12, theme.alpha(ui.colors.panel, 0.88));
        ui.text(name, m, m - 6, 42, theme.alpha(ui.colors.ink, 0.75), .left);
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

        // Unten rechts, gut mit dem Daumen zu erreichen
        const s: f32 = 132;
        const tip = !self.isFirst() and ui.button(.{ .x = ui.w - m - s, .y = ui.h - m - s - 12, .width = s, .height = s }, "", .{ .icon = .hint, .fill = theme.mix(theme.gold, .black, 0.08), .active = self.world.hint != null });
        if ((tip or rl.isKeyPressed(.h)) and !self.isFirst()) self.giveHint();

        self.drawNet(ui, m, ui.h - m);
        if (self.notice_time > 0) {
            const w2 = @min(ui.w - 2 * m, ui.textWidth(self.notice, 40) + 80);
            const y2 = ui.h - if (ui.portrait()) @as(f32, 500) else 150;
            ui.block(.{ .x = (ui.w - w2) / 2, .y = y2, .width = w2, .height = 90 }, 10, theme.alpha(ui.colors.panel, 0.94));
            ui.text(self.notice, ui.w / 2, y2 + 25, @min(40, 40 * (w2 - 60) / @max(1, ui.textWidth(self.notice, 40))), ui.colors.ink, .center);
        }
        if (self.world.state.confused > 0) self.drawConfusion(ui);
        if (self.free) {
            const y: f32 = if (ui.portrait()) 230 else 60;
            ui.text("Kamera frei: ziehen zum Umschauen", ui.w / 2, y, 42, ui.colors.ink, .center);
        } else self.drawHint(ui, m + left_w);
    }

    /// Der Stein, aufgeklappt und genauso gedreht wie der Boden im Level: In der Mitte liegt die Seite,
    /// auf der er steht. Rundherum liegt in jeder Richtung die Seite, auf die er dort kippt.
    fn drawNet(self: *GameScene, ui: *Ui, left: f32, bottom: f32) void {
        const w: f32 = 430;
        const h: f32 = 310;
        ui.block(.{ .x = left - 24, .y = bottom - h + 22, .width = w, .height = h }, 12, theme.alpha(ui.colors.panel, 0.88));
        const o: rl.Vector2 = .{ .x = left - 24 + w / 2 + 26, .y = bottom - h / 2 + 24 };
        const places = [5][2]f32{ .{ 0, 0 }, .{ -1, 0 }, .{ 0, -1 }, .{ 1, 0 }, .{ 0, 1 } };
        const size: f32 = 112;
        const pulse = 0.5 + 0.5 * @sin(ui.time * 4);
        for (0..6) |i| {
            const small = i == 5;
            const s: f32 = if (small) 74 else size;
            const c: rl.Vector2 = if (small) .{ .x = left + 40, .y = bottom - h + 72 } else tilt(o, places[i][0] * s, places[i][1] * s);
            const color = theme.sides[self.world.player.faces[i]];
            const effect = self.world.shown.sides[i];
            const dark: rl.Color = .{ .r = 24, .g = 26, .b = 34, .a = 255 };
            if (i == 0) tiltedRect(c, -s * 0.56, -s * 0.56, s * 1.12, s * 1.12, ui.colors.ink);
            tiltedRect(c, -s * 0.46, -s * 0.46, s * 0.92, s * 0.92, theme.mix(color, .black, 0.3));
            tiltedRect(c, -s * 0.42, -s * 0.42, s * 0.84, s * 0.84, color);
            if (Icon.ofEffect(effect)) |ic| {
                const glow = player_mod.effectColor(effect);
                tiltedRect(c, -s * 0.36, -s * 0.36, s * 0.72, s * 0.72, theme.mix(glow, .white, 0.5 * pulse));
                tiltedRect(c, -s * 0.31, -s * 0.31, s * 0.62, s * 0.62, dark);
                tiltedIcon(ic, c, s * 0.54, theme.mix(glow, .white, 0.35));
            } else {
                const rune: Icon = @enumFromInt(@intFromEnum(Icon.rune0) + @as(u8, self.world.player.faces[i]));
                tiltedIcon(rune, c, s * 0.42, theme.mix(color, if (self.world.player.faces[i] == 0) .black else .white, 0.55));
            }
        }
        ui.text("oben", left + 40, bottom - h + 108, 28, theme.alpha(ui.colors.ink, 0.7), .center);
    }

    /// Punkt auf einer Ebene, die so liegt wie der Boden im Level. u zeigt nach Sueden, v nach Westen.
    fn tilt(o: rl.Vector2, u: f32, v: f32) rl.Vector2 {
        const s = @sin(Camera.Default_Yaw);
        const c = @cos(Camera.Default_Yaw);
        const flat = @sin(Camera.Default_Pitch);
        return .{ .x = o.x + u * c - v * s, .y = o.y + (u * s + v * c) * flat };
    }

    fn tiltedRect(o: rl.Vector2, u: f32, v: f32, w: f32, h: f32, color: rl.Color) void {
        const a = tilt(o, u, v);
        const b = tilt(o, u, v + h);
        const c = tilt(o, u + w, v + h);
        const d = tilt(o, u + w, v);
        rl.drawTriangle(a, b, c, color);
        rl.drawTriangle(a, c, d, color);
    }

    fn tiltedIcon(ic: Icon, c: rl.Vector2, size: f32, color: rl.Color) void {
        const px = size / 11;
        for (ic.rows(), 0..) |row, j| for (row, 0..) |ch, i| {
            if (ch != '#') continue;
            // Spalten laufen nach Osten, Zeilen nach Sueden, etwas groesser gegen Luecken
            const u = -size / 2 + @as(f32, @floatFromInt(j)) * px;
            const v = size / 2 - @as(f32, @floatFromInt(i + 1)) * px;
            tiltedRect(c, u, v, px * 1.08, px * 1.08, color);
        };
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

    fn drawHint(self: *GameScene, ui: *Ui, left: f32) void {
        const hint = self.world.level.hint();
        const moves = self.world.state.moves;
        if (hint.len == 0 or moves > 5 or GlobalState.game_binds.check(.topdown_view, .isDown)) return;
        const portrait = ui.portrait();
        const w: f32 = if (portrait) ui.w - 48 else @min(860, ui.w - left - 510);
        const size: f32 = 40;
        const first = self.isFirst();
        const how: []const u8 = if (ui.pointer.touch) "Wische in die Richtung, in die der Stein kippen soll." else "Pfeiltasten oder ziehen mit der Maus.";
        const h1 = ui.paragraph(hint, 0, 0, w - 80, size, .white, .center, false);
        const h2 = if (first) ui.paragraph(how, 0, 0, w - 80, size, .white, .center, false) + 12 else 0;
        const h = h1 + h2 + 48;
        // Oben, damit das Level frei bleibt; bei Verwirrung ist dort schon die Warnung
        if (self.world.state.confused > 0) return;
        const cx = if (portrait) ui.w / 2 else (left + ui.w - 470) / 2;
        const r: rl.Rectangle = .{ .x = cx - w / 2, .y = if (portrait) 232 else 26, .width = w, .height = h };
        ui.block(r, 12, theme.alpha(ui.colors.panel, 0.92));
        _ = ui.paragraph(hint, cx, r.y + 28, w - 80, size, ui.colors.ink, .center, true);
        if (first) _ = ui.paragraph(how, cx, r.y + 40 + h1, w - 80, size, theme.alpha(ui.colors.ink, 0.65), .center, true);
    }

    fn drawPause(self: *GameScene, ui: *Ui, context: *SceneContext) !void {
        ui.dim(0.5);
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
        if (ui.button(.{ .x = x, .y = y, .width = w - 120, .height = bh }, "Weiter", .{ .fill = theme.sides[3], .size = 54 })) self.setPaused(false);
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
        ui.dim(0.35 * t);
        const w: f32 = 860;
        const h: f32 = if (self.new_skin == null) 690 else 770;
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
            } else if (self.new_skin == null and self.record) ui.text("Neuer Rekord", c, r.y + 420, 42, theme.alpha(ui.colors.ink, 0.7), .center);
        }

        if (self.new_skin) |s| {
            ui.icon(.stone, r.x + 70, r.y + h - 250, 54, theme.sides[5]);
            ui.print("Neuer Stein: {s}!", .{s.name}, r.x + 140, r.y + h - 246, 46, ui.colors.ink, .left);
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
                GlobalState.returning = false;
                if (i + 1 < catalog.Count) GlobalState.stage = (i + 1) / catalog.PerStage;
                return context.switchTo(.levels);
            }
            GlobalState.playing = .{ .catalog = i + 1 };
            return context.switchTo(.game);
        }
        if (ui.button(.{ .x = r.x + 60, .y = y, .width = side, .height = side }, "", .{ .icon = .back })) try context.switchTo(if (custom) SceneId.editor else SceneId.levels);
        if (ui.button(.{ .x = r.x + 60 + side + 30, .y = y, .width = side, .height = side }, "", .{ .icon = .restart })) self.load();
    }
};
