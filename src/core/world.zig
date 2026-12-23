//! Ein laufendes Level: Spielstand, Spielstein, Partikel und wie alles gezeichnet wird.
//! Wird vom Spiel, vom Hintergrund im Menue und vom Level-Editor benutzt.
const std = @import("std");
const rl = @import("raylib");
const Vector3 = rl.Vector3;
const Matrix = rl.Matrix;
const lvl = @import("level.zig");
const Level = lvl.Level;
const Cell = lvl.Cell;
const rules = @import("rules.zig");
const State = rules.State;
const Direction = rules.Direction;
const Solver = @import("solver.zig").Solver;
const Player = @import("player.zig").Player;
const player_mod = @import("player.zig");
const Effect = @import("block.zig").Effect;
const Icon = @import("icons.zig").Icon;
const voxel = @import("voxel.zig");
const theme = @import("theme.zig");
const Theme = theme.Theme;
const ren = @import("renderer.zig");
const Renderer = ren.Renderer;
const Camera = @import("camera.zig").Camera;
const Audio = @import("audio.zig").Audio;

const CellSet = std.StaticBitSet(lvl.MaxCells);
const IntroTime = 0.7;
const Never: f32 = 1e9;
const sceneries = @import("scenery.zig");
const Skin = @import("skins.zig").Skin;

const Particle = struct { pos: Vector3, vel: Vector3, size: f32, life: f32, color: rl.Color };

/// Ein kompletter Stand, zu dem man zurueck kann
pub const Checkpoint = struct { state: State, turn: Matrix, faces: [6]u3, cell: ?Cell };

pub const World = struct {
    level: Level,
    colors: *const Theme,
    audio: ?*Audio,
    /// Stand nach dem letzten Zug
    state: State,
    /// Stand, der gerade zu sehen ist: Effekte verschwinden erst, wenn man wirklich landet
    shown: State,
    step: rules.Step = .{},
    dashing: bool = false,
    player: Player,
    checkpoint: Checkpoint,
    /// Verwirrungssteine, die man schon entdeckt hat
    found: CellSet = .initEmpty(),
    broke_at: [lvl.MaxCells]f32 = @splat(Never),
    particles: [160]Particle = undefined,
    particle_len: usize = 0,
    rng: std.Random.DefaultPrng = .init(3),
    time: f32 = 0,
    /// Zeit seit dem Aufbau, laesst die Steine einfliegen
    intro: f32 = 0,
    mover_from: u32 = 0,
    mover_t: f32 = 1,
    finished: bool = false,
    shake: f32 = 0,
    /// Wo und wann der Stein zuletzt aufgesetzt hat, daraus entsteht die Welle im Boden
    hit_at: Vector3 = .{ .x = 0, .y = 0, .z = 0 },
    hit_time: f32 = -10,
    /// 0: Bruecken wie am Anfang, 1: vertauscht
    bridges: f32 = 0,
    skin: *const Skin = &@import("skins.zig").all[0],
    /// Auf der Weltkarte steht der Stein nur da
    still: bool = false,
    /// Tipp: in diese Richtung soll man als Naechstes ziehen
    hint: ?Direction = null,
    editing: bool = false,

    pub fn init(level: Level, colors: *const Theme, audio: ?*Audio) World {
        const state = State.init(&level);
        const p = Player.init(level.size);
        var w: World = .{
            .level = level,
            .colors = colors,
            .audio = audio,
            .state = state,
            .shown = state,
            .player = p,
            .checkpoint = .{ .state = state, .turn = p.turn, .faces = p.faces, .cell = null },
        };
        w.player.start(.dropping);
        w.player.time = -0.45;
        w.player.update(&w.shown, 0);
        return w;
    }

    fn sound(self: *World, sfx: @import("audio.zig").Sfx, pitch: f32) void {
        if (self.audio) |a| a.play(sfx, pitch);
    }

    fn buzz(self: *World, ms: u32) void {
        if (self.audio != null) @import("platform.zig").vibrate(ms);
    }

    pub fn idle(self: *const World) bool {
        return self.player.animation == .none and !self.finished;
    }

    /// Ein Zug des Spielers. `input` ist die gedrueckte Richtung.
    pub fn move(self: *World, input: Direction) void {
        if (!self.idle()) return;
        self.hint = null;
        const dir = rules.steer(&self.state, input);
        const from = self.state;
        self.step = rules.step(&self.level, &self.state, dir);
        if (!self.step.moved) {
            self.player.start(.{ .bumping = .{ .dir = dir } });
            self.sound(.bump, 1);
            self.buzz(12);
            return;
        }
        self.mover_from = from.moves;
        self.mover_t = 0;
        self.dashing = false;
        // Der Boden bricht schon beim Loskippen weg, alles andere erst beim Landen
        self.breakFloor(&self.step.after_roll);
        self.player.start(.{ .rolling = .{ .from = from, .dir = dir } });
    }

    fn breakFloor(self: *World, after: *const State) void {
        for (self.level.blocks, 0..) |b, i| {
            if (b != .weak or !after.used.isSet(i) or self.broke_at[i] < Never) continue;
            self.broke_at[i] = self.time;
            self.shown.used.set(i);
            self.sound(.crack, 1);
            const c: Cell = .{ .x = @intCast(i % lvl.MaxSide), .y = @intCast(i / lvl.MaxSide) };
            self.burst(cellPos(c, -0.1), 5, theme.weak, 1.4, 0.16);
        }
    }

    fn land(self: *World, landing: rules.Landing, after: State, dir: Direction) void {
        self.shown = after;
        self.breakFloor(&after);
        const feet = blk: {
            var p = player_mod.centerOf(&after);
            p.y = 0;
            break :blk p;
        };
        if (landing.picked != .none) {
            self.burst(feet, 12, player_mod.effectColor(landing.picked), 3, 0.14);
            self.sound(.pickup, 1);
        }
        if (landing.armor_broke) {
            self.burst(feet, 12, theme.armor_once, 3.5, 0.16);
            self.sound(.crack, 1.3);
        } else if (landing.outcome == .ok and self.touchesSpikes(&after)) {
            self.sound(.armor, 1);
            self.burst(feet, 6, theme.armor, 3, 0.1);
        }
        if (landing.confused) {
            var it = after.cells();
            while (it.next()) |c| if (self.level.get(c) == .confusion) self.found.set(self.level.index(c).?);
            self.burst(feet, 12, theme.confusion, 3, 0.14);
            self.sound(.confuse, 1);
        }
        if (landing.switched) {
            self.burst(feet, 8, theme.switched, 2.5, 0.12);
            self.sound(.button, 1);
            self.buzz(18);
        }
        if (landing.checkpoint) |c| {
            const same = if (self.checkpoint.cell) |old| old.eql(c) else false;
            if (!same and hopeful(&self.level, &after)) {
                self.sound(.checkpoint, 1);
                self.burst(feet, 12, theme.checkpoint, 3, 0.14);
            }
            // Auch beim zweiten Mal wird gespeichert, sonst verliert man neue Effekte.
            // Aber nie in einer Sackgasse, sonst kaeme man nach jedem Sturz dorthin zurueck.
            if (hopeful(&self.level, &after)) self.checkpoint = .{ .state = after, .turn = self.player.turn, .faces = self.player.faces, .cell = c };
        }
        switch (landing.outcome) {
            .ok => {},
            .fell => {
                self.player.start(.{ .falling = .{ .dir = dir } });
                self.sound(.fall, 1);
            },
            .spiked => {
                self.player.start(.shattered);
                self.shake = 0.25;
                self.buzz(60);
                self.sound(.spike, 1);
                for (theme.sides) |c| self.burst(player_mod.centerOf(&after), 6, c, 5, 0.26);
            },
            .won => {
                self.player.start(.won);
                self.finished = true;
                self.sound(.win, 1);
                self.buzz(35);
                for (theme.sides) |c| self.burst(feet, 16, c, 7.5, 0.17);
            },
        }
    }

    fn touchesSpikes(self: *const World, s: *const State) bool {
        var it = s.cells();
        while (it.next()) |c| if (rules.blockAt(&self.level, s, c) == .spikes) return true;
        return false;
    }

    pub fn snapshot(self: *const World) Checkpoint {
        return .{ .state = self.state, .turn = self.player.turn, .faces = self.player.faces, .cell = self.checkpoint.cell };
    }

    /// Setzt den Stein auf einen frueheren Stand. Die Fahne bleibt, wie sie ist.
    pub fn restore(self: *World, to: Checkpoint) void {
        const flag = self.checkpoint;
        self.checkpoint = to;
        self.respawn();
        self.checkpoint = flag;
        self.player.update(&self.shown, 0);
    }

    pub fn returnToCheckpoint(self: *World) void {
        if (self.finished) return;
        self.respawn();
        self.player.update(&self.shown, 0);
    }

    fn respawn(self: *World) void {
        const c = self.checkpoint;
        self.state = c.state;
        self.shown = c.state;
        self.player.turn = c.turn;
        self.player.faces = c.faces;
        self.mover_from = c.state.moves;
        self.mover_t = 1;
        for (&self.broke_at, 0..) |*b, i| if (!c.state.used.isSet(i)) {
            b.* = Never;
        };
        self.player.start(.dropping);
    }

    pub fn update(self: *World, dt: f32) void {
        self.time += dt;
        self.intro += dt;
        self.mover_t = @min(1, self.mover_t + dt / player_mod.RollTime);
        self.shake = 0;
        const target: f32 = if (self.shown.switched) 1 else 0;
        self.bridges += std.math.clamp(target - self.bridges, -dt * 4.5, dt * 4.5);
        const p = &self.player;
        p.update(&self.shown, dt);
        if (p.progress() >= 1) switch (p.animation) {
            .none, .won => {},
            .rolling => |a| {
                p.turned(a.dir);
                p.start(.none);
                self.sound(.roll, 1);
                self.buzz(8);
                self.shake = 0.03;
                self.touchdown(&self.step.after_roll, 1);
                const before = player_mod.centerOf(&self.step.after_roll);
                self.land(self.step.roll, self.step.after_roll, a.dir);
                if (self.step.dash > 0) {
                    p.start(.{ .dashing = .{ .from = before, .to = player_mod.centerOf(&self.state) } });
                    p.dash_time = player_mod.DashTime * (0.55 + 0.225 * @as(f32, @floatFromInt(self.step.dash)));
                    p.sliding = self.step.slid;
                    self.sound(if (self.step.slid) .slide else .dash, 1);
                    self.dashing = true;
                }
                p.update(&self.shown, 0);
            },
            .dashing => |a| {
                p.start(.none);
                const d = a.to.subtract(a.from);
                const dir: Direction = if (d.x < -0.1) .north else if (d.x > 0.1) .south else if (d.z < 0) .east else .west;
                self.land(self.step.after_dash, self.state, dir);
                p.update(&self.shown, 0);
            },
            .falling, .shattered => {
                self.respawn();
                p.update(&self.shown, 0);
            },
            .dropping => {
                p.start(.none);
                self.sound(.roll, 0.8);
                self.shake = 0.05;
                self.touchdown(&self.shown, 1.6);
                p.update(&self.shown, 0);
            },
            .bumping => {
                p.start(.none);
                p.update(&self.shown, 0);
            },
        };
        if (p.animation == .dashing) self.trail();
        self.updateParticles(dt);
    }

    /// Der Boden federt, und an den Kanten staubt es.
    fn touchdown(self: *World, s: *const State, force: f32) void {
        var it = s.cells();
        var ground = false;
        while (it.next()) |c| if (rules.blockAt(&self.level, s, c) != .empty) {
            ground = true;
        };
        if (!ground) return;
        self.hit_at = player_mod.centerOf(s);
        self.hit_at.y = 0;
        self.hit_time = self.time;
        const c = theme.mix(self.colors.ground, .white, 0.35);
        self.burst(self.hit_at, @intFromFloat(5 * force), c, 1.7 * force, 0.10);
    }

    /// Hoehe der Welle an einem Ort
    fn wave(self: *const World, x: f32, z: f32) f32 {
        const d = std.math.hypot(x - self.hit_at.x, z - self.hit_at.z);
        const t = self.time - self.hit_time - d * 0.045;
        if (t < 0 or t > 0.8 or d > 3.4) return 0;
        return -0.10 * @exp(-6.5 * t) * @sin(t * 15) * (1 - d / 3.4);
    }

    fn trail(self: *World) void {
        const c = self.player.center;
        self.burst(.{ .x = c.x, .y = 0.1, .z = c.z }, 1, if (self.player.sliding) theme.mix(theme.ice, .white, 0.5) else theme.dash, 0.9, 0.12);
    }

    fn burst(self: *World, at: Vector3, count: usize, color: rl.Color, speed: f32, size: f32) void {
        const r = self.rng.random();
        for (0..count) |_| {
            if (self.particle_len == self.particles.len) return;
            const angle = r.float(f32) * std.math.tau;
            const out = (0.3 + 0.7 * r.float(f32)) * speed;
            self.particles[self.particle_len] = .{
                .pos = .{ .x = at.x + @cos(angle) * 0.2, .y = at.y + 0.1, .z = at.z + @sin(angle) * 0.2 },
                .vel = .{ .x = @cos(angle) * out * 0.6, .y = speed * (0.5 + 0.8 * r.float(f32)), .z = @sin(angle) * out * 0.6 },
                .size = size * (0.6 + 0.7 * r.float(f32)),
                .life = 0.5 + 0.5 * r.float(f32),
                .color = color,
            };
            self.particle_len += 1;
        }
    }

    fn updateParticles(self: *World, dt: f32) void {
        var i: usize = 0;
        while (i < self.particle_len) {
            const p = &self.particles[i];
            p.life -= dt;
            if (p.life <= 0) {
                self.particle_len -= 1;
                p.* = self.particles[self.particle_len];
                continue;
            }
            p.vel.y -= 14 * dt;
            p.pos = p.pos.add(p.vel.scale(dt));
            i += 1;
        }
    }

    // ------------------------------------------------------------ Zeichnen

    /// Zufallswert fuer die Landschaft, damit jedes Level woanders steht
    fn seed(self: *const World) i32 {
        const l = &self.level;
        return @as(i32, @intCast(l.width)) * 31 + @as(i32, @intCast(l.length)) * 57 + l.spawn.x * 7 + l.spawn.y * 13 + @as(i32, @intCast(l.name().len)) * 101;
    }

    pub fn draw(self: *World, r: *Renderer, camera: *const Camera, width: i32, height: i32) !void {
        self.updateWalls(r);
        const look = if (self.editing) .studio else self.colors.look;
        var buf: [lvl.MaxCells]Vector3 = undefined;
        r.useScenery(look, sceneries.footprint(&self.level, &buf), self.seed());
        const s = self.player.size;
        var scene: ren.Scene = .{
            .theme = self.colors,
            .time = self.time,
            .center = r.scenery.center,
            .player_inverse = self.player.transform.invert(),
            .player_half = .{ .x = s.x / 2 - 0.03, .y = s.y / 2 - 0.03, .z = s.z / 2 - 0.03 },
        };
        if (!self.player.visible() or self.editing) {
            scene.player_half = .{ .x = 0, .y = 0, .z = 0 };
        } else {
            const c = theme.mix(self.skin.trim, .white, 0.35);
            scene.lamps[0] = lamp(self.player.center, 4.2, c, self.colors.lamp * 0.75);
        }
        if (self.level.goals().len > 0) {
            const g = self.level.goals()[0];
            const pulse = 0.85 + 0.15 * @sin(self.time * 2.4);
            scene.lamps[1] = lamp(cellPos(g, 0.8), 3.4, theme.goal, (0.25 + self.colors.lamp * 0.7) * pulse);
        }
        var n: usize = 0;
        for (self.level.movers()) |m| {
            if (m.kind != .barrier or n == ren.MaxBarriers) continue;
            scene.barriers[n] = self.moverPos(m, 0.5);
            n += 1;
        }

        try r.begin(width, height, camera, scene);
        r.scenery.draw(r, self.time);
        for (0..self.level.length) |y| for (0..self.level.width) |x|
            self.drawCell(r, .{ .x = @intCast(x), .y = @intCast(y) });
        for (self.level.movers()) |m| self.drawMover(r, m);
        if (!self.editing) {
            const glow: f32 = if (self.finished) 0.6 else 0;
            const lift = if (self.player.animation == .none) self.wave(self.player.center.x, self.player.center.z) else 0;
            if (self.hint) |d| if (self.idle()) self.drawHint(r, d);
            self.player.draw(r, self.skin, self.shown.sides, self.insideWall(), glow, lift, self.time);
        }
        for (self.particles[0..self.particle_len]) |p| {
            const size = p.size * @min(1, p.life * 3);
            r.box(p.pos, .{ .x = size, .y = size, .z = size }, p.color, .{ .glow = 0.4 });
        }
        r.end();
    }

    /// Pfeile auf dem Boden vor dem Stein
    fn drawHint(self: *World, r: *Renderer, d: Direction) void {
        const v = d.delta();
        const dx: f32 = @floatFromInt(v[0]);
        const dz: f32 = @floatFromInt(v[1]);
        const c = player_mod.centerOf(&self.shown);
        // Das Zeichen zeigt ungedreht nach Norden
        const turn: f32 = switch (d) {
            .north => 0,
            .west => std.math.pi / 2.0,
            .south => std.math.pi,
            .east => -std.math.pi / 2.0,
        };
        // Einer schwebt ueber dem Stein, die am Boden koennen dahinter verschwinden
        const bob = 0.5 + 0.5 * @sin(self.time * 5);
        r.draw(r.icon.get(.arrow), Matrix.scale(0.7, 0.10, 0.7).multiply(.rotateY(turn)).multiply(.translate(c.x + dx * 0.18 * bob, @as(f32, @floatFromInt(self.shown.h)) + 0.4, c.z + dz * 0.18 * bob)), theme.mix(theme.gold, .white, 0.35 * bob), .{ .glow = 0.9 });
        const edge = 0.5 * (@abs(dx) * @as(f32, @floatFromInt(self.shown.dx)) + @abs(dz) * @as(f32, @floatFromInt(self.shown.dy)));
        for (0..2) |k| {
            const f: f32 = @floatFromInt(k);
            const pulse = 0.5 + 0.5 * @sin(self.time * 5 - f * 1.4);
            const out = edge + 0.42 + f * 0.62;
            const size = 0.62 + 0.10 * pulse;
            r.draw(r.icon.get(.arrow), Matrix.scale(size, 0.08, size).multiply(.rotateY(turn)).multiply(.translate(c.x + dx * out, 0.10 + 0.08 * pulse, c.z + dz * out)), theme.mix(theme.gold, .white, 0.35 * pulse), .{ .glow = 0.9 });
        }
    }

    fn insideWall(self: *const World) bool {
        if (self.player.animation == .rolling) {
            if (self.touchesWall(&self.step.after_roll)) return true;
        }
        return self.touchesWall(&self.shown);
    }

    fn touchesWall(self: *const World, s: *const State) bool {
        var it = s.cells();
        while (it.next()) |c| if (rules.isWall(&self.level, s, c)) return true;
        return false;
    }

    fn updateWalls(self: *World, r: *Renderer) void {
        var walls: CellSet = .initEmpty();
        for (self.level.blocks, 0..) |b, i| if (b == .wall) walls.set(i);
        r.setWalls(&walls);
    }

    /// Die Steine fliegen am Anfang nacheinander ein, zuerst die beim Start.
    fn introOffset(self: *const World, c: Cell) f32 {
        if (self.editing) return 0;
        const dx: f32 = @floatFromInt(c.x - self.level.spawn.x);
        const dy: f32 = @floatFromInt(c.y - self.level.spawn.y);
        const t = std.math.clamp((self.intro - 0.035 * (@abs(dx) + @abs(dy))) / IntroTime, 0, 1);
        const e = 1 - t;
        return -e * e * e * 7;
    }

    fn drawCell(self: *World, r: *Renderer, c: Cell) void {
        const i = self.level.index(c).?;
        const block = self.level.blocks[i];
        var y = self.introOffset(c);
        if (y < -6.8) return;
        y += self.wave(cx(c), cz(c));
        const used = self.shown.used.isSet(i);
        const goal = self.level.isGoal(c);

        switch (block) {
            .empty => {},
            .simple => self.tile(r, c, y, null),
            .wall => {
                self.tile(r, c, y, null);
                const w = self.colors.wall;
                r.box(cellPos(c, y + 0.44), .{ .x = 0.94, .y = 0.88, .z = 0.94 }, w, .{ .detail = 1 });
                r.box(cellPos(c, y + 0.09), .{ .x = 1, .y = 0.18, .z = 1 }, theme.mix(w, .black, 0.18), .{ .detail = 1 });
                r.box(cellPos(c, y + 0.93), .{ .x = 1, .y = 0.14, .z = 1 }, theme.mix(w, .white, 0.22), .{ .detail = 1 });
            },
            .spikes => {
                r.draw(self.rock(r, c), .translate(cx(c), y, cz(c)), self.colors.side, .{ .detail = 1 });
                r.box(cellPos(c, y - 0.17), .{ .x = 1, .y = 0.18, .z = 1 }, theme.mix(self.colors.ground, .black, 0.35), .{ .detail = 1 });
                r.box(cellPos(c, y - 0.05), .{ .x = 0.94, .y = 0.08, .z = 0.94 }, theme.mix(theme.danger, .black, 0.45), .{});
                for ([_][2]f32{ .{ -0.25, -0.25 }, .{ 0.25, -0.25 }, .{ -0.25, 0.25 }, .{ 0.25, 0.25 } }) |o|
                    r.draw(r.spike, .translate(cx(c) + o[0], y - 0.02, cz(c) + o[1]), theme.danger, .{ .glow = 0.2 });
            },
            .weak => {
                var tilt = Matrix.identity();
                if (used) {
                    const t = self.time - self.broke_at[i];
                    if (t > 0.8 or self.broke_at[i] == Never) return;
                    y -= 11 * t * t;
                    tilt = Matrix.rotateX(t * 1.6).multiply(.rotateZ(t * 1.1));
                }
                const at = tilt.multiply(.translate(cx(c), y, cz(c)));
                r.draw(r.cube, Matrix.scale(0.94, 0.2, 0.94).multiply(.translate(0, -0.1, 0)).multiply(at), theme.weak, .{ .detail = 1 });
                r.draw(r.icon.get(.crack), Matrix.scale(0.9, 0.012, 0.9).multiply(at), theme.mix(theme.weak, .black, 0.6), .{});
            },
            .confusion => {
                const found = self.found.isSet(i) or self.editing;
                // Leicht versteckt: nur ein Hauch anders als normaler Boden
                self.tile(r, c, y, if (found) null else theme.mix(self.colors.ground, theme.confusion, 0.10));
                if (found) self.plate(r, c, y, .confusion, theme.confusion, 0);
            },
            .checkpoint => {
                self.tile(r, c, y, null);
                const active = if (self.checkpoint.cell) |k| k.eql(c) else false;
                self.plate(r, c, y, .checkpoint, if (active) theme.checkpoint else theme.mix(theme.checkpoint, self.colors.ground, 0.55), 0);
            },
            .ice => {
                const top = theme.mix(theme.ice, theme.armor, 0.32);
                r.draw(self.rock(r, c), .translate(cx(c), y, cz(c)), theme.mix(theme.ice, self.colors.side, 0.45), .{ .detail = 0.4 });
                r.draw(r.slab, .translate(cx(c), y, cz(c)), top, .{ .glow = 0.28 });
                // Lichtstreifen wandern ueber die Flaeche
                const shine = 0.5 + 0.5 * @sin(self.time * 1.3 - (cx(c) + cz(c)) * 0.9);
                for ([_][3]f32{ .{ -0.16, -0.12, 0.44 }, .{ 0.02, 0.02, 0.62 }, .{ 0.24, 0.2, 0.22 } }) |k|
                    r.draw(r.cube, Matrix.scale(0.055, 0.012, k[2]).multiply(.rotateY(std.math.pi / 4.0)).multiply(.translate(cx(c) + k[0], y + 0.004, cz(c) + k[1])), .white, .{ .glow = 0.35 + 0.5 * shine });
            },
            .button => {
                self.tile(r, c, y, null);
                const down: f32 = if (!self.editing and self.shown.occupies(c) and self.player.animation != .rolling) 0.07 else 0;
                r.draw(r.frame, Matrix.scale(0.96, 0.9, 0.96).multiply(.translate(cx(c), y, cz(c))), theme.mix(theme.switched, .black, 0.4), .{});
                r.box(cellPos(c, y + 0.055 - down), .{ .x = 0.68, .y = 0.11, .z = 0.68 }, theme.switched, .{ .glow = 0.35 + 3 * down });
                r.draw(r.icon.get(.button), Matrix.scale(0.5, 0.02, 0.5).multiply(.translate(cx(c), y + 0.11 - down, cz(c))), .white, .{ .glow = 0.6 });
            },
            .bridge_on, .bridge_off => {
                const a = if (block == .bridge_on) 1 - self.bridges else self.bridges;
                const e = a * a * (3 - 2 * a);
                // Der leere Rahmen bleibt immer sichtbar
                const edge = theme.mix(theme.switched, self.colors.ground, 0.2);
                r.draw(r.frame, Matrix.scale(0.98, 1.1, 0.98).multiply(.translate(cx(c), y - 0.08, cz(c))), edge, .{ .glow = 0.45 });
                if (e > 0.02) for ([_]f32{ -0.3, 0, 0.3 }) |o|
                    r.box(.{ .x = cx(c) + o, .y = y - 0.075 - 0.5 * (1 - e), .z = cz(c) }, .{ .x = 0.27 * e, .y = 0.15, .z = 0.9 * e }, theme.bridge, .{ .detail = 1, .glow = 0.08 });
            },
            .effect => |e| {
                self.tile(r, c, y, null);
                if (!used) self.plate(r, c, y, Icon.ofEffect(e).?, player_mod.effectColor(e), 0.03 * (1 + @sin(self.time * 3.2)));
            },
        }
        if (goal) self.drawGoal(r, c, y);
    }

    fn rock(self: *const World, r: *Renderer, c: Cell) rl.Mesh {
        _ = self;
        return r.rock[@intFromFloat(voxel.hash(c.x, 1, c.y) * 3.99)];
    }

    /// Normales Feld: Fels, Platte und je nach Welt etwas Moos, Sand oder Schnee
    fn tile(self: *const World, r: *Renderer, c: Cell, y: f32, color: ?rl.Color) void {
        const at = Matrix.translate(cx(c), y, cz(c));
        const h = voxel.hash(c.x, 4, c.y);
        const checker: f32 = if (@mod(c.x + c.y, 2) == 0) 0.0 else 0.055;
        r.draw(self.rock(r, c), at, self.colors.side, .{ .detail = 1 });
        r.draw(r.slab, at, theme.mix(color orelse self.colors.ground, .black, checker + h * 0.03), .{ .detail = 1 });
        if (self.editing or h > 0.62 or self.level.isGoal(c)) return;
        const mesh = r.scenery.decor[@intFromFloat(h / 0.62 * 3.99)];
        const plain = switch (self.level.get(c)) {
            .simple, .wall, .confusion => true,
            else => false,
        };
        if (plain and mesh.vertexCount > 0) r.draw(mesh, Matrix.scale(1, 0.32, 1).multiply(.translate(cx(c), y - 0.004, cz(c))), .white, .{ .glow = if (self.colors.look == .night) 0.35 else 0 });
    }

    fn plate(self: *World, r: *Renderer, c: Cell, y: f32, icon: Icon, color: rl.Color, lift: f32) void {
        _ = self;
        r.box(cellPos(c, y + 0.03), .{ .x = 0.86, .y = 0.06, .z = 0.86 }, color, .{ .glow = 0.3 });
        r.draw(r.icon.get(icon), Matrix.scale(0.66, 0.025 + lift, 0.66).multiply(.translate(cx(c), y + 0.055, cz(c))), .white, .{ .glow = 0.5 });
    }

    fn drawGoal(self: *World, r: *Renderer, c: Cell, y: f32) void {
        r.box(cellPos(c, y + 0.015), .{ .x = 0.92, .y = 0.03, .z = 0.92 }, theme.goal, .{ .glow = 0.6 });
        for (0..4) |k| {
            var t = self.time * 0.34 + @as(f32, @floatFromInt(k)) / 4.0;
            t -= @floor(t);
            const s = (1 - t * t) * 0.92;
            if (s < 0.08) continue;
            r.draw(r.frame, Matrix.scale(s, 0.7, s).multiply(.translate(cx(c), y + 0.04 + t * 1.5, cz(c))), theme.mix(theme.goal, .white, t * 0.6), .{ .glow = 0.9 });
        }
        // Funken steigen auf
        for (0..5) |k| {
            const id: i32 = @intCast(k);
            const h = voxel.hash(c.x + id * 7, id, c.y);
            var t = self.time * (0.25 + 0.15 * h) + h;
            t -= @floor(t);
            const size = 0.07 * (1 - t);
            r.box(.{ .x = cx(c) + 0.7 * (voxel.hash(id, 2, c.x) - 0.5), .y = y + t * 2.6, .z = cz(c) + 0.7 * (voxel.hash(id, 3, c.y) - 0.5) }, .{ .x = size, .y = size, .z = size }, theme.mix(theme.goal, .white, 0.5), .{ .glow = 1 });
        }
    }

    fn moverPos(self: *const World, m: lvl.Mover, y: f32) Vector3 {
        const a = m.at(self.mover_from);
        const b = m.at(self.state.moves);
        const t = self.mover_t * self.mover_t * (3 - 2 * self.mover_t);
        return cellPos(a, y).lerp(cellPos(b, y), t);
    }

    fn drawMover(self: *World, r: *Renderer, m: lvl.Mover) void {
        const lift = self.introOffset(m.start);
        // Punkte zeigen den Weg
        for (0..@as(usize, m.len) + 1) |k| {
            const c = m.at(@intCast(k));
            const y: f32 = if (m.kind == .platform) lift - 0.28 else lift + 0.02;
            r.box(cellPos(c, y), .{ .x = 0.2, .y = 0.05, .z = 0.2 }, theme.mover, .{ .glow = 0.6 });
        }
        switch (m.kind) {
            .platform => {
                const p = self.moverPos(m, lift - 0.11);
                r.box(p, .{ .x = 0.96, .y = 0.22, .z = 0.96 }, theme.mover, .{ .glow = 0.1 });
                r.draw(r.icon.get(.platform), self.along(m, 0.7, 0.02).multiply(.translate(p.x, p.y + 0.105, p.z)), .white, .{ .glow = 0.5 });
            },
            .barrier => {
                const p = self.moverPos(m, lift + 0.5);
                r.box(p, .{ .x = 0.84, .y = 0.96, .z = 0.84 }, theme.mover, .{});
                for ([_]f32{ -0.24, 0.1 }) |dy|
                    r.box(.{ .x = p.x, .y = p.y + dy, .z = p.z }, .{ .x = 0.87, .y = 0.14, .z = 0.87 }, .white, .{});
                r.draw(r.icon.get(.platform), self.along(m, 0.6, 0.02).multiply(.translate(p.x, p.y + 0.48, p.z)), .white, .{ .glow = 0.5 });
            },
        }
    }

    /// Dreht das Pfeilsymbol in die Bewegungsrichtung.
    fn along(self: *const World, m: lvl.Mover, size: f32, height: f32) Matrix {
        _ = self;
        const s = Matrix.scale(size, height, size);
        return switch (m.dir) {
            .north, .south => s.multiply(.rotateY(std.math.pi / 2.0)),
            .east, .west => s,
        };
    }
};

/// false: von hier ist das Ziel sicher nicht mehr zu erreichen
fn hopeful(level: *const Level, state: *const State) bool {
    var solver: Solver = .{ .gpa = std.heap.c_allocator };
    defer solver.deinit();
    const s = (solver.solveFrom(level, state, 400_000) catch return true) orelse return false;
    std.heap.c_allocator.free(s.moves);
    return true;
}

fn lamp(pos: Vector3, radius: f32, c: rl.Color, power: f32) ren.Lamp {
    const k = power / 255.0;
    return .{ .pos = pos, .radius = radius, .color = .{ @as(f32, @floatFromInt(c.r)) * k, @as(f32, @floatFromInt(c.g)) * k, @as(f32, @floatFromInt(c.b)) * k } };
}

fn cx(c: Cell) f32 {
    return @floatFromInt(c.x);
}
fn cz(c: Cell) f32 {
    return @floatFromInt(c.y);
}
pub fn cellPos(c: Cell, y: f32) Vector3 {
    return .{ .x = cx(c), .y = y, .z = cz(c) };
}
