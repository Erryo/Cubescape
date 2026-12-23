//! Der sichtbare Spielstein: Lage, Animationen und die sechs Seiten.
//! Was ein Zug bewirkt, entscheidet rules.zig.
const std = @import("std");
const rl = @import("raylib");
const Matrix = rl.Matrix;
const Vector3 = rl.Vector3;
const rules = @import("rules.zig");
const State = rules.State;
const Direction = rules.Direction;
const lvl = @import("level.zig");
const Effect = @import("block.zig").Effect;
const Icon = @import("icons.zig").Icon;
const Renderer = @import("renderer.zig").Renderer;
const theme = @import("theme.zig");

pub const RollTime = 0.19;
pub const DashTime = 0.20;
pub const FallTime = 0.85;
pub const ShatterTime = 0.75;
pub const DropTime = 0.38;

pub const Animation = union(enum) {
    none,
    rolling: struct { from: State, dir: Direction },
    dashing: struct { from: Vector3, to: Vector3 },
    falling: struct { dir: Direction },
    shattered,
    dropping,
    /// Gegen eine Wand gestossen
    bumping: struct { dir: Direction },
    won,
};

pub const Player = struct {
    /// Ausdehnung in der Ausgangslage
    size: Vector3,
    /// Drehung seit der Ausgangslage, immer Vielfache von 90 Grad
    turn: Matrix = Identity,
    /// Welche Seite des Steins gerade an Position i liegt (Boden, Norden, ...)
    faces: [6]u3 = .{ 0, 1, 2, 3, 4, 5 },
    animation: Animation = .none,
    time: f32 = 0,
    /// Lage im aktuellen Bild
    transform: Matrix = Identity,
    center: Vector3 = .{ .x = 0, .y = 0, .z = 0 },
    /// Leertaste: Spielstein ausblenden, um dahinter zu schauen
    see_through: bool = false,

    pub fn init(size: lvl.Size) Player {
        return .{ .size = .{ .x = @floatFromInt(size.w), .y = @floatFromInt(size.h), .z = @floatFromInt(size.l) } };
    }

    pub fn start(self: *Player, animation: Animation) void {
        self.animation = animation;
        self.time = 0;
    }

    /// Dreht Lage und Seiten nach einem fertigen Zug weiter.
    pub fn turned(self: *Player, dir: Direction) void {
        self.turn = snapped(self.turn.multiply(rotation(dir, std.math.pi / 2.0)));
        const table = rules.side_table.get(dir);
        const old = self.faces;
        for (0..6) |i| self.faces[i] = old[table[i]];
    }

    pub fn progress(self: *const Player) f32 {
        const total: f32 = switch (self.animation) {
            .none => return 1,
            .rolling => RollTime,
            .dashing => DashTime,
            .falling => FallTime,
            .shattered => ShatterTime,
            .dropping => DropTime,
            .bumping => 0.14,
            .won => 1.0,
        };
        return @min(1, self.time / total);
    }

    pub fn update(self: *Player, state: *const State, dt: f32) void {
        self.time += dt;
        const t = self.progress();
        const rest = centerOf(state);
        self.center = rest;
        self.transform = self.turn.multiply(translation(rest));
        switch (self.animation) {
            .none, .shattered => {},
            .rolling => |a| {
                const from = centerOf(&a.from);
                const pivot = pivotOf(&a.from, a.dir);
                const spin = rotation(a.dir, std.math.pi / 2.0 * easeRoll(t));
                const around = translation(pivot.negate()).multiply(spin).multiply(translation(pivot));
                self.transform = self.turn.multiply(translation(from)).multiply(around);
                self.center = from.transform(around);
            },
            .dashing => |a| {
                const e = 1 - (1 - t) * (1 - t) * (1 - t);
                self.center = a.from.lerp(a.to, e);
                self.center.y += 0.22 * @sin(t * std.math.pi);
                self.transform = self.turn.multiply(translation(self.center));
            },
            .falling => |a| {
                const f = self.time;
                self.center.y -= 13 * f * f;
                const d = a.dir.delta();
                self.center.x += @as(f32, @floatFromInt(d[0])) * f * 0.8;
                self.center.z += @as(f32, @floatFromInt(d[1])) * f * 0.8;
                self.transform = self.turn.multiply(rotation(a.dir, f * f * 5)).multiply(translation(self.center));
            },
            .dropping => {
                const e = 1 - t;
                self.center.y += e * e * 5;
                self.transform = self.turn.multiply(translation(self.center));
            },
            .bumping => |a| {
                const spin = rotation(a.dir, 0.14 * @sin(t * std.math.pi));
                const pivot = pivotOf(state, a.dir);
                const around = translation(pivot.negate()).multiply(spin).multiply(translation(pivot));
                self.transform = self.transform.multiply(around);
            },
            .won => {
                const e = @max(0, t - 0.15) / 0.85;
                self.center.y += e * e * 7;
                self.transform = self.turn.multiply(Matrix.rotateY(e * e * 9)).multiply(translation(self.center));
            },
        }
    }

    pub fn visible(self: *const Player) bool {
        return self.animation != .shattered;
    }

    /// `sides` sind die Effekte nach Position (Boden, Norden, ...), wie in rules.State.
    pub fn draw(self: *const Player, r: *Renderer, sides: [6]Effect, inside_wall: bool, glow: f32) void {
        if (!self.visible()) return;
        const dither: f32 = if (self.see_through or inside_wall) 1 else 0;
        const s = self.size;
        const gap: f32 = 0.07;
        r.draw(r.cube, Matrix.scale(s.x - gap, s.y - gap, s.z - gap).multiply(self.transform), .{ .r = 24, .g = 26, .b = 34, .a = 255 }, .{ .dither = dither });

        for (self.faces, sides) |face, effect| {
            // Breite, Hoehe der Seite und Abstand zur Mitte
            const w: f32 = switch (face) {
                0, 5, 2, 4 => s.x,
                else => s.y,
            };
            const h: f32 = switch (face) {
                0, 5, 1, 3 => s.z,
                else => s.y,
            };
            const out: f32 = switch (face) {
                0, 5 => s.y,
                1, 3 => s.x,
                else => s.z,
            } / 2 - gap / 2;
            const place = faceRotation(face, out).multiply(self.transform);
            const color = theme.sides[face];
            r.draw(r.cube, plate(w - 0.16, 0.05, h - 0.16).multiply(place), color, .{ .dither = dither, .glow = @max(glow, 0.3) });
            if (Icon.ofEffect(effect)) |icon| {
                const m = @min(w, h);
                r.draw(r.cube, plate(m - 0.26, 0.075, m - 0.26).multiply(place), .{ .r = 24, .g = 26, .b = 34, .a = 255 }, .{ .dither = dither });
                r.draw(r.icon.get(icon), Matrix.scale(m * 0.56, 0.10, m * 0.56).multiply(place), effectColor(effect), .{ .dither = dither, .glow = 0.75 });
            }
        }
    }
};

pub fn effectColor(e: Effect) rl.Color {
    return switch (e) {
        .none => .white,
        .dash => theme.dash,
        .portal => theme.portal,
        .armor => theme.armor,
        .armor_once => theme.armor_once,
    };
}

pub fn centerOf(s: *const State) Vector3 {
    return .{
        .x = @as(f32, @floatFromInt(s.pos.x)) + (@as(f32, @floatFromInt(s.dx)) - 1) / 2,
        .y = @as(f32, @floatFromInt(s.h)) / 2,
        .z = @as(f32, @floatFromInt(s.pos.y)) + (@as(f32, @floatFromInt(s.dy)) - 1) / 2,
    };
}

/// Die Kante am Boden, ueber die gekippt wird.
fn pivotOf(s: *const State, dir: Direction) Vector3 {
    var p = centerOf(s);
    p.y = 0;
    const d = dir.delta();
    p.x += @as(f32, @floatFromInt(d[0])) * @as(f32, @floatFromInt(s.dx)) / 2;
    p.z += @as(f32, @floatFromInt(d[1])) * @as(f32, @floatFromInt(s.dy)) / 2;
    return p;
}

const Identity: Matrix = .{
    .m0 = 1,
    .m4 = 0,
    .m8 = 0,
    .m12 = 0,
    .m1 = 0,
    .m5 = 1,
    .m9 = 0,
    .m13 = 0,
    .m2 = 0,
    .m6 = 0,
    .m10 = 1,
    .m14 = 0,
    .m3 = 0,
    .m7 = 0,
    .m11 = 0,
    .m15 = 1,
};

fn rotation(dir: Direction, angle: f32) Matrix {
    return switch (dir) {
        .north => .rotateZ(angle),
        .south => .rotateZ(-angle),
        .east => .rotateX(-angle),
        .west => .rotateX(angle),
    };
}

/// Dreht eine Platte, die flach nach oben zeigt, auf eine Seite des Steins.
fn faceRotation(face: u3, out: f32) Matrix {
    const quarter = std.math.pi / 2.0;
    const lift = Matrix.translate(0, out, 0);
    return switch (face) {
        0 => lift.multiply(.rotateX(std.math.pi)),
        1 => lift.multiply(.rotateZ(quarter)),
        2 => lift.multiply(.rotateX(-quarter)),
        3 => lift.multiply(.rotateZ(-quarter)),
        4 => lift.multiply(.rotateX(quarter)),
        else => lift,
    };
}

fn plate(w: f32, height: f32, h: f32) Matrix {
    return Matrix.scale(w, height, h);
}

fn translation(v: Vector3) Matrix {
    return .translate(v.x, v.y, v.z);
}

/// Rundungsfehler wuerden sich sonst ueber viele Zuege aufsummieren.
fn snapped(m: Matrix) Matrix {
    var out = m;
    inline for (std.meta.fields(Matrix)) |f| @field(out, f.name) = @round(@field(m, f.name));
    return out;
}

/// Kippt langsam an und faellt dann auf die neue Seite.
fn easeRoll(t: f32) f32 {
    return t * t * (2.2 - 1.2 * t);
}
