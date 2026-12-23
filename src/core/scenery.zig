//! Die Landschaft rund um ein Level. Sie wird aus dem Aussehen der Welt und einem Zufallswert
//! berechnet, beim Laden zu Meshes gebacken und veraendert das Spiel nicht.
const std = @import("std");
const rl = @import("raylib");
const V3 = rl.Vector3;
const Matrix = rl.Matrix;
const lvl = @import("level.zig");
const Level = lvl.Level;
const voxel = @import("voxel.zig");
const Color = voxel.Color;
const hex = voxel.hex;
const blend = voxel.blend;
const Builder = voxel.Builder;
const Model = voxel.Model;
const props = @import("props.zig");
const Prop = props.Prop;
const theme = @import("theme.zig");
const Look = theme.Look;
const ren = @import("renderer.zig");
const Renderer = ren.Renderer;

const gpa = std.heap.c_allocator;

/// Terrain-Raster: N x N Saeulen mit Kantenlaenge S
const N = 136;
const S = 0.5;
const Layers = 48;
/// Unterkante des Rasters fuer Schatten
const Bottom = -6.0;
pub const WaterLevel = -3.0;
pub const Decors = 4;
const Bed = -5.5;

/// Waagerechte Richtung vom Level zur Kamera und nach rechts auf dem Bildschirm
const Cam = [2]f32{ 0.866, 0.5 };
const Right = [2]f32{ 0.5, -0.866 };

pub const Light: V3 = .{ .x = -0.339, .y = 0.807, .z = 0.484 };

pub const Scenery = struct {
    look: Look = .studio,
    solid: rl.Mesh = std.mem.zeroes(rl.Mesh),
    leaf: rl.Mesh = std.mem.zeroes(rl.Mesh),
    glow: rl.Mesh = std.mem.zeroes(rl.Mesh),
    water: rl.Mesh = std.mem.zeroes(rl.Mesh),
    /// Bewegliches Teil, z.B. Fluegel der Windmuehle
    part: rl.Mesh = std.mem.zeroes(rl.Mesh),
    center: V3 = .{ .x = 0, .y = 0, .z = 0 },
    /// Hier steht das Wahrzeichen
    landmark: V3 = .{ .x = 0, .y = -100, .z = 0 },
    /// Moos, Schnee oder Nieten auf den Spielfeldern
    decor: [Decors]rl.Mesh = @splat(std.mem.zeroes(rl.Mesh)),

    pub fn deinit(self: *Scenery) void {
        for ([_]*rl.Mesh{ &self.solid, &self.leaf, &self.glow, &self.water, &self.part }) |m| {
            if (m.vboId != null) rl.unloadMesh(m.*);
            m.* = std.mem.zeroes(rl.Mesh);
        }
        for (&self.decor) |*m| {
            if (m.vboId != null) rl.unloadMesh(m.*);
            m.* = std.mem.zeroes(rl.Mesh);
        }
        self.look = .studio;
    }

    pub fn draw(self: *const Scenery, r: *Renderer, time: f32) void {
        if (self.look == .studio) return;
        if (self.solid.vertexCount > 0) r.draw(self.solid, .identity(), .white, .{ .kind = .scenery });
        if (self.leaf.vertexCount > 0) r.draw(self.leaf, .identity(), .white, .{ .kind = .leaf });
        if (self.glow.vertexCount > 0) r.draw(self.glow, .identity(), .white, .{ .kind = .scenery, .glow = 0.95 });
        if (self.water.vertexCount > 0) r.draw(self.water, .identity(), .white, .{ .kind = .water });
        self.animate(r, time);
    }

    fn animate(self: *const Scenery, r: *Renderer, time: f32) void {
        const l = self.landmark;
        switch (self.look) {
            .meadow => for (0..4) |i| {
                const a = time * 0.6 + @as(f32, @floatFromInt(i)) * std.math.pi / 2.0;
                const m = Matrix.rotateX(a).multiply(.translate(l.x + 1.85, l.y + 3.4, l.z - 0.12));
                r.draw(self.part, m, .white, .{ .kind = .scenery });
            },
            .core => for ([_][3]f32{ .{ 1.3, 2.6, 0.9 }, .{ 0.4, 4.6, -1.25 } }, 0..) |o, i| {
                const spin: f32 = if (i == 0) time * 0.5 else -time * 0.8;
                const k: f32 = if (i == 0) 1.0 else 0.65;
                const m = Matrix.scale(k, k, k).multiply(.rotateX(spin)).multiply(.translate(l.x + 1.55, l.y + o[1], l.z + o[2]));
                r.draw(self.part, m, .white, .{ .kind = .scenery });
            },
            else => {},
        }
        // Voegel ziehen Kreise
        if (self.look == .meadow or self.look == .lagoon or self.look == .canyon) for (0..5) |i| {
            const f: f32 = @floatFromInt(i);
            const a = time * (0.16 + 0.02 * f) + f * 1.3;
            const p: V3 = .{ .x = self.center.x - Cam[0] * 9 + @cos(a) * (6 + f), .y = 4.5 + 0.4 * f, .z = self.center.z - Cam[1] * 9 + @sin(a) * (6 + f) };
            const flap = 0.5 * @sin(time * 9 + f * 2);
            const c = theme.mix(.white, .black, if (self.look == .canyon) 0.75 else 0);
            for ([_]f32{ -1, 1 }) |side| {
                const m = Matrix.scale(0.16, 0.05, 0.34).multiply(.translate(0, 0, side * 0.17)).multiply(.rotateX(-side * flap)).multiply(.rotateY(-a)).multiply(.translate(p.x, p.y, p.z));
                r.draw(r.cube, m, c, .{ .kind = .scenery });
            }
        };
        self.weather(r, time);
    }

    /// Bluetenblaetter, Schnee, Gluehwuermchen, Funken: jedes Teilchen ist nur eine Formel der Zeit.
    fn weather(self: *const Scenery, r: *Renderer, time: f32) void {
        const count: usize = switch (self.look) {
            .studio => 0,
            .frost => 70,
            .night, .core => 46,
            else => 30,
        };
        for (0..count) |i| {
            const k: i32 = @intCast(i);
            const h1 = voxel.hash(k, 1, 7);
            const h2 = voxel.hash(k, 2, 7);
            const h3 = voxel.hash(k, 3, 7);
            const speed = 0.5 + h3 * 0.6;
            var x = (h1 - 0.5) * 22;
            var z = (h2 - 0.5) * 22;
            var y: f32 = 0;
            var size: f32 = 0.08;
            var glow: f32 = 0;
            var color: rl.Color = .white;
            const wave = @sin(time * speed + h1 * 20);
            switch (self.look) {
                .meadow, .canyon, .lagoon => {
                    const fall = wrap(h3 + time * 0.045 * speed);
                    y = 7 - fall * 11;
                    x += wave * 0.7 + fall * 5;
                    z += @cos(time * speed * 0.8 + h2 * 9) * 0.5;
                    color = if (self.look == .meadow) theme.mix(.{ .r = 255, .g = 150, .b = 190, .a = 255 }, .white, h1) else if (self.look == .canyon) .{ .r = 255, .g = 214, .b = 150, .a = 255 } else .white;
                    size = if (self.look == .meadow) 0.09 else 0.05;
                    if (self.look == .lagoon) glow = 0.5;
                },
                .frost => {
                    const fall = wrap(h3 + time * 0.07 * speed);
                    y = 8 - fall * 12;
                    x += wave * 0.4 + fall * 2;
                    size = 0.05 + 0.06 * h2;
                    glow = 0.25;
                },
                .night => {
                    y = -1.6 + h3 * 3 + 0.5 * wave;
                    x += 1.2 * @sin(time * 0.3 * speed + h2 * 30);
                    z += 1.2 * @cos(time * 0.27 * speed + h1 * 30);
                    const pulse = 0.5 + 0.5 * @sin(time * 2 + h1 * 50);
                    size = 0.03 + 0.06 * pulse;
                    glow = 1;
                    color = if (h2 > 0.35) .{ .r = 214, .g = 255, .b = 120, .a = 255 } else .{ .r = 130, .g = 230, .b = 255, .a = 255 };
                },
                .core => {
                    const rise = wrap(h3 + time * 0.09 * speed);
                    y = -3 + rise * 9;
                    x += wave * 0.6;
                    size = 0.10 * (1 - rise);
                    glow = 1;
                    color = theme.mix(.{ .r = 255, .g = 190, .b = 70, .a = 255 }, .{ .r = 255, .g = 80, .b = 30, .a = 255 }, rise);
                },
                .studio => {},
            }
            const s: V3 = .{ .x = size, .y = if (self.look == .meadow) size * 0.3 else size, .z = size };
            r.box(.{ .x = self.center.x + x, .y = y, .z = self.center.z + z }, s, color, .{ .kind = .scenery, .glow = glow });
        }
    }
};

fn wrap(x: f32) f32 {
    return x - @floor(x);
}

/// Alle Felder, die frei bleiben muessen: Boden, Ziel und die Wege der beweglichen Steine.
pub fn footprint(level: *const Level, out: *[lvl.MaxCells]V3) []V3 {
    var n: usize = 0;
    for (0..level.length) |y| for (0..level.width) |x| {
        const c: lvl.Cell = .{ .x = @intCast(x), .y = @intCast(y) };
        var used = level.get(c) != .empty or level.isGoal(c);
        for (level.movers()) |m| for (0..@as(usize, m.len) + 1) |k| {
            if (m.at(@intCast(k)).eql(c)) used = true;
        };
        if (!used) continue;
        out[n] = .{ .x = @floatFromInt(x), .y = 0, .z = @floatFromInt(y) };
        n += 1;
    };
    return out[0..n];
}

const Bake = struct {
    look: Look,
    seed: i32,
    ox: f32,
    oz: f32,
    height: [N * N]f32 = undefined,
    dist: [N * N]f32 = undefined,
    near: [N * N]u16 = undefined,
    taken: [N * N]bool = @splat(false),
    /// Belegte Wuerfel fuer den Sonnenschatten
    filled: [N * N * Layers / 8]u8 = @splat(0),

    fn at(self: *const Bake, i: i32, j: i32) f32 {
        const a: usize = @intCast(std.math.clamp(i, 0, N - 1));
        const b: usize = @intCast(std.math.clamp(j, 0, N - 1));
        return self.height[b * N + a];
    }

    fn fill(self: *Bake, p: V3) void {
        const i: i32 = @intFromFloat(@floor((p.x - self.ox) / S));
        const j: i32 = @intFromFloat(@floor((p.z - self.oz) / S));
        const k: i32 = @intFromFloat(@floor((p.y - Bottom) / S));
        if (i < 0 or j < 0 or k < 0 or i >= N or j >= N or k >= Layers) return;
        const b: usize = @intCast((k * N + j) * N + i);
        self.filled[b / 8] |= @as(u8, 1) << @intCast(b % 8);
    }

    fn blocked(self: *const Bake, p: V3) bool {
        const i: i32 = @intFromFloat(@floor((p.x - self.ox) / S));
        const j: i32 = @intFromFloat(@floor((p.z - self.oz) / S));
        const k: i32 = @intFromFloat(@floor((p.y - Bottom) / S));
        if (i < 0 or j < 0 or i >= N or j >= N or k >= Layers) return false;
        if (p.y < self.height[@intCast(j * N + i)]) return true;
        if (k < 0) return true;
        const b: usize = @intCast((k * N + j) * N + i);
        return self.filled[b / 8] >> @intCast(b % 8) & 1 == 1;
    }

    /// 1 = volle Sonne
    pub fn sunAt(self: *const Bake, from: V3, n: V3) f32 {
        if (n.dotProduct(Light) <= 0) return 0;
        var p = from.add(n.scale(0.55)).add(Light.scale(0.35));
        for (0..26) |_| {
            if (self.blocked(p)) return 0.12;
            p = p.add(Light.scale(0.55));
        }
        return 1;
    }

    fn noise(self: *const Bake, x: f32, z: f32) f32 {
        var sum: f32 = 0;
        var amp: f32 = 0.5;
        var f: f32 = 1;
        for (0..3) |o| {
            sum += amp * smooth(x * f, z * f, self.seed + @as(i32, @intCast(o)) * 131);
            amp *= 0.5;
            f *= 2.1;
        }
        return sum / 0.875;
    }
};

fn smooth(x: f32, z: f32, seed: i32) f32 {
    const ix: i32 = @intFromFloat(@floor(x));
    const iz: i32 = @intFromFloat(@floor(z));
    var fx = x - @floor(x);
    var fz = z - @floor(z);
    fx = fx * fx * (3 - 2 * fx);
    fz = fz * fz * (3 - 2 * fz);
    const a = voxel.hash(ix, seed, iz);
    const b = voxel.hash(ix + 1, seed, iz);
    const c = voxel.hash(ix, seed, iz + 1);
    const d = voxel.hash(ix + 1, seed, iz + 1);
    return a + (b - a) * fx + (c - a) * fz + (a - b - c + d) * fx * fz;
}

fn step(a: f32, b: f32, x: f32) f32 {
    const t = std.math.clamp((x - a) / (b - a), 0, 1);
    return t * t * (3 - 2 * t);
}

pub const Spot = struct { prop: Prop, at: V3, rot: u2 = 0, variant: u8 = 0 };

/// `cells` sind die Mitten aller Spielfelder. Sie werfen Schatten, und ringsherum bleibt Platz.
pub fn build(look: Look, cells: []const V3, seed: i32) Scenery {
    var out: Scenery = .{ .look = look };
    if (look == .studio or cells.len == 0) return out;
    var lo: V3 = cells[0];
    var hi: V3 = cells[0];
    for (cells) |c| {
        lo = .{ .x = @min(lo.x, c.x), .y = 0, .z = @min(lo.z, c.z) };
        hi = .{ .x = @max(hi.x, c.x), .y = 0, .z = @max(hi.z, c.z) };
    }
    const mid: V3 = .{ .x = (lo.x + hi.x) / 2, .y = 0, .z = (lo.z + hi.z) / 2 };
    out.center = mid;

    const b = gpa.create(Bake) catch return out;
    defer gpa.destroy(b);
    const half = N * S / 2.0;
    b.* = .{
        .look = look,
        .seed = seed,
        // Hinter dem Level ist mehr zu sehen als davor
        .ox = @floor(mid.x - half - Cam[0] * 7) - 0.5,
        .oz = @floor(mid.z - half - Cam[1] * 7) - 0.5,
    };
    const reach = @max(hi.x - lo.x, hi.z - lo.z) / 2;
    const mark: V3 = .{
        .x = @round(mid.x - Cam[0] * (reach + 7.5) + Right[0] * 1.5),
        .y = 0,
        .z = @round(mid.z - Cam[1] * (reach + 7.5) + Right[1] * 1.5),
    };

    for (0..N) |j| for (0..N) |i| {
        const x = b.ox + (@as(f32, @floatFromInt(i)) + 0.5) * S;
        const z = b.oz + (@as(f32, @floatFromInt(j)) + 0.5) * S;
        var best: f32 = 1e9;
        var near: usize = 0;
        for (cells, 0..) |c, k| {
            const dx = @max(0, @abs(x - c.x) - 0.5);
            const dz = @max(0, @abs(z - c.z) - 0.5);
            const d = dx * dx + dz * dz;
            if (d < best) {
                best = d;
                near = k;
            }
        }
        b.dist[j * N + i] = @sqrt(best);
        b.near[j * N + i] = @intCast(near);
        b.height[j * N + i] = heightAt(b, x, z, @sqrt(best), cells[near], mid, mark);
    };

    // Die Spielfelder schweben darueber und werfen Schatten
    for (cells) |c| for ([_]f32{ -0.25, 0.25 }) |dx| for ([_]f32{ -0.25, 0.25 }) |dz| for ([_]f32{ -0.2, -0.7, -1.2 }) |y|
        b.fill(.{ .x = c.x + dx, .y = y, .z = c.z + dz });

    var solid: Builder = .{};
    var leaf: Builder = .{};
    var glow: Builder = .{};
    const target: Model.Target = .{ .solid = &solid, .leaf = &leaf, .glow = &glow };

    var spots: std.ArrayList(Spot) = .empty;
    defer spots.deinit(gpa);
    place(b, &spots, cells, mid, mark);
    if (spots.items.len > 0) out.landmark = spots.items[0].at;

    const model = gpa.create(Model) catch return out;
    defer gpa.destroy(model);
    // Zuerst alle Schatten eintragen, dann zeichnen
    for (spots.items) |s| {
        props.build(model, s.prop, s.variant);
        if (s.prop == .grass or s.prop == .flower) continue;
        const size = s.prop.scale();
        var y: i32 = 0;
        while (y < model.top) : (y += 2) {
            var z: i32 = 0;
            while (z < Model.W) : (z += 2) {
                var x: i32 = 0;
                while (x < Model.W) : (x += 2) {
                    if (model.turned(s.rot, x, y, z) == 0) continue;
                    b.fill(.{ .x = s.at.x + (@as(f32, @floatFromInt(x)) + 0.5 - Model.W / 2) * size, .y = s.at.y + (@as(f32, @floatFromInt(y)) + 0.5) * size, .z = s.at.z + (@as(f32, @floatFromInt(z)) + 0.5 - Model.W / 2) * size });
                }
            }
        }
    }
    for (spots.items) |s| {
        props.build(model, s.prop, s.variant);
        model.emit(target, s.at, s.prop.scale(), s.rot, false, b);
    }
    terrain(b, &solid, &glow, mid);
    out.water = water(b);
    out.solid = solid.finish();
    out.leaf = leaf.finish();
    out.glow = glow.finish();

    var part: Builder = .{};
    switch (look) {
        .meadow => {
            part.box(.{ .x = -0.06, .y = 0, .z = -0.08 }, .{ .x = 0.06, .y = 3.3, .z = 0.08 }, hex(0x8a5a3c));
            for (0..5) |k| {
                const y = 0.9 + @as(f32, @floatFromInt(k)) * 0.48;
                part.box(.{ .x = -0.03, .y = y, .z = 0.08 }, .{ .x = 0.03, .y = y + 0.40, .z = 0.78 }, hex(if (k % 2 == 0) 0xffffff else 0xf0e4d0));
            }
        },
        .core => {
            part.box(.{ .x = -0.1, .y = -0.75, .z = -0.75 }, .{ .x = 0.1, .y = 0.75, .z = 0.75 }, hex(0xe0a850));
            part.box(.{ .x = -0.1, .y = -1.05, .z = -0.2 }, .{ .x = 0.1, .y = 1.05, .z = 0.2 }, hex(0xe0a850));
            part.box(.{ .x = -0.1, .y = -0.2, .z = -1.05 }, .{ .x = 0.1, .y = 0.2, .z = 1.05 }, hex(0xe0a850));
            part.box(.{ .x = 0.1, .y = -0.3, .z = -0.3 }, .{ .x = 0.2, .y = 0.3, .z = 0.3 }, hex(0x50465c));
        },
        else => {},
    }
    out.part = part.finish();
    for (&out.decor, 0..) |*m, i| m.* = decorMesh(model, look, @intCast(i));
    return out;
}

/// Duenne Auflage fuer ein Spielfeld, 8 x 8 Voxel.
fn decorMesh(m: *Model, look: Look, variant: i32) rl.Mesh {
    m.* = .{};
    const c: [2]u24 = switch (look) {
        .meadow => .{ 0x78c44c, 0xa0dc5c },
        .canyon => .{ 0xf0b070, 0xffd49a },
        .lagoon => .{ 0x4cc08c, 0x7ce0a8 },
        .night => .{ 0x58e0d0, 0x8a7cf0 },
        .frost => .{ 0xffffff, 0xf0f6ff },
        .core => .{ 0xe0a850, 0xc08040 },
        .studio => .{ 0xffffff, 0xffffff },
    };
    const kind: voxel.Kind = if (look == .night) .glow else .solid;
    const a = m.paint(c[0], kind);
    const b = m.paint(c[1], kind);
    if (look == .core) {
        // Nieten in den Ecken und ein Rahmen aus Messing
        for ([_]i32{ -4, 3 }) |x| for ([_]i32{ -4, 3 }) |z| m.set(x, 0, z, a);
        if (variant == 1) m.box(.{ -4, 0, -4 }, .{ 3, 0, -4 }, b);
        if (variant == 2) m.box(.{ -4, 0, -4 }, .{ -4, 0, 3 }, b);
    } else {
        var z: i32 = -4;
        while (z < 4) : (z += 1) {
            var x: i32 = -4;
            while (x < 4) : (x += 1) {
                // Waechst von einer Ecke her ueber den Rand
                const edge = if (@mod(variant, 2) == 0) @min(x + 4, z + 4) else @min(3 - x, z + 4);
                const n = voxel.hash(@divFloor(x, 2) + variant * 9, 3, @divFloor(z, 2) + 5);
                const reach: f32 = if (look == .frost) 2.6 else if (look == .night) 0.9 else 1.8;
                if (@as(f32, @floatFromInt(edge)) + n * 2.2 < reach) m.set(x, 0, z, if (voxel.hash(x, variant, z) > 0.5) a else b);
            }
        }
    }
    var all: Builder = .{};
    m.emit(.{ .solid = &all, .leaf = &all, .glow = &all }, .{ .x = 0, .y = 0, .z = 0 }, 0.125, 0, false, voxel.Open{});
    return all.finish();
}

fn heightAt(b: *const Bake, x: f32, z: f32, d: f32, near: V3, mid: V3, mark: V3) f32 {
    const front = (x - mid.x) * Cam[0] + (z - mid.z) * Cam[1];
    const side = (x - mid.x) * Right[0] + (z - mid.z) * Right[1];
    const back = step(3, 22, -front);
    const n1 = b.noise(x * 0.11, z * 0.11);
    const n2 = b.noise(x * 0.31 + 40, z * 0.31);
    var h: f32 = switch (b.look) {
        .studio => 0,
        .meadow => blk: {
            // Ein Fluss schlaengelt sich durch die Huegel
            const river = @abs(b.noise(x * 0.06 + 9, z * 0.06) - 0.5);
            const hill = -2.3 + n1 * 2.6 + n2 * 0.7 + back * (1.5 + n1 * 7);
            break :blk if (river < 0.035) @min(hill, Bed + 1.5 + river * 40) else hill;
        },
        .canyon => blk: {
            const river = @abs(b.noise(x * 0.07 + 3, z * 0.07) - 0.52);
            const mesa = @floor((n1 * 1.25 + back * 0.5) * 5) / 5;
            const hill = -2.6 + mesa * (2.2 + back * 9) + n2 * 0.8;
            break :blk if (river < 0.05) Bed else hill;
        },
        .lagoon => blk: {
            const isle = step(0.50, 0.72, n1 + back * 0.10);
            break :blk -4.6 + isle * (2.4 + back * 5 * n1) + n2 * 0.6;
        },
        .night => -2.6 + n1 * 2.2 + n2 * 0.8 + back * (1 + n1 * 5),
        .frost => blk: {
            const ridge = 1 - @abs(n1 - 0.5) * 2;
            break :blk -3.1 + n1 * 2.2 + n2 * 0.5 + back * std.math.pow(f32, ridge, 3) * 10;
        },
        .core => blk: {
            const rock = step(0.42, 0.56, n1);
            const cx = mid.x - Cam[0] * 21 - Right[0] * 5;
            const cz = mid.z - Cam[1] * 21 - Right[1] * 5;
            const cone = std.math.hypot(x - cx, z - cz);
            const vulcan = if (cone < 2.6) @as(f32, 9.0) else 12.5 - cone * 1.05;
            break :blk @max(-4.8 + rock * (2.6 + n2 * 1.6 + back * 2), vulcan + n2);
        },
    };
    // Flacher Platz fuer das Wahrzeichen
    const m = std.math.hypot(x - mark.x, z - mark.z);
    const plateau: f32 = if (b.look == .lagoon) -1.5 else -0.5;
    h = plateau + (h - plateau) * step(2.6, 5.5, m);
    // Rund um das Level geht es hinunter ins Wasser
    h = Bed + (h - Bed) * step(1.0 + n2 * 0.8, 3.6 + n1 * 1.6, d);
    // Zwischen Kamera und Level darf nichts im Weg stehen
    const toward = (x - near.x) * Cam[0] + (z - near.z) * Cam[1];
    if (toward > 0) h = @min(h, -1.6 + toward * 0.12) else h = @min(h, -1.2 + @max(0, -toward) * 1.1 + @abs(side) * 0.02);
    return @round(h / S) * S;
}

fn allowed(b: *const Bake, i: usize, cells: []const V3, x: f32, z: f32, top: f32) bool {
    const c = cells[b.near[i]];
    const toward = (x - c.x) * Cam[0] + (z - c.z) * Cam[1];
    return toward <= 0 or top < toward * 0.5 - 0.9;
}

fn place(b: *Bake, spots: *std.ArrayList(Spot), cells: []const V3, mid: V3, mark: V3) void {
    var prng = std.Random.DefaultPrng.init(@intCast(@as(u32, @bitCast(b.seed)) +% 77));
    const r = prng.random();
    const Choice = struct { p: Prop, w: u8 };
    const big: Prop = switch (b.look) {
        .meadow => .windmill,
        .canyon => .arch,
        .lagoon => .lighthouse,
        .night => .shrine,
        .frost => .cabin,
        .core => .gear_tower,
        .studio => return,
    };
    const wild: []const Choice = switch (b.look) {
        .meadow => &.{ .{ .p = .oak, .w = 9 }, .{ .p = .blossom, .w = 5 }, .{ .p = .birch, .w = 5 }, .{ .p = .rock, .w = 4 }, .{ .p = .sheep, .w = 4 }, .{ .p = .house, .w = 1 }, .{ .p = .fence, .w = 2 } },
        .canyon => &.{ .{ .p = .cactus, .w = 8 }, .{ .p = .rock, .w = 5 }, .{ .p = .shrub, .w = 9 }, .{ .p = .bones, .w = 1 }, .{ .p = .tent, .w = 1 } },
        .lagoon => &.{ .{ .p = .palm, .w = 12 }, .{ .p = .rock, .w = 3 }, .{ .p = .shell, .w = 3 } },
        .night => &.{ .{ .p = .mushroom, .w = 8 }, .{ .p = .mushroom_small, .w = 9 }, .{ .p = .crystal, .w = 5 }, .{ .p = .lantern, .w = 4 }, .{ .p = .rock, .w = 2 } },
        .frost => &.{ .{ .p = .pine, .w = 14 }, .{ .p = .icicle, .w = 4 }, .{ .p = .penguin, .w = 4 }, .{ .p = .snowman, .w = 1 }, .{ .p = .rock, .w = 2 } },
        .core => &.{ .{ .p = .ember_rock, .w = 8 }, .{ .p = .pipe, .w = 5 }, .{ .p = .pylon, .w = 5 }, .{ .p = .furnace, .w = 2 }, .{ .p = .crystal, .w = 0 } },
        .studio => return,
    };
    add(b, spots, .{ .prop = big, .at = mark, .rot = 0 });

    var weight: u32 = 0;
    for (wild) |c| weight += c.w;
    const tries: usize = 1500;
    const limit: usize = switch (b.look) {
        .canyon => 80,
        .lagoon => 70,
        else => 115,
    };
    for (0..tries) |_| {
        if (spots.items.len > limit) break;
        const i = r.uintLessThan(usize, N * N);
        const x = b.ox + (@as(f32, @floatFromInt(i % N)) + 0.5) * S;
        const z = b.oz + (@as(f32, @floatFromInt(i / N)) + 0.5) * S;
        const far = std.math.hypot(x - mid.x, z - mid.z);
        // Naeher am Level steht mehr, dort schaut man hin
        if (far > 25 or r.float(f32) < far / 34) continue;
        const h = b.height[i];
        const floating = b.look == .lagoon and h < WaterLevel - 1 and r.uintLessThan(u8, 40) == 0;
        if (h <= WaterLevel + 0.25 and !floating) continue;
        var roll = r.uintLessThan(u32, weight);
        var p = wild[0].p;
        for (wild) |c| {
            if (roll < c.w) {
                p = c.p;
                break;
            }
            roll -= c.w;
        }
        if (floating) p = .boat;
        const variant = r.uintLessThan(u8, 4);
        const top: f32 = h + switch (p) {
            .windmill, .lighthouse, .arch, .gear_tower => @as(f32, 6),
            .oak, .blossom, .birch, .pine, .palm, .mushroom, .furnace, .pylon, .house, .cabin => 3.2,
            .grass, .flower, .sheep, .shell, .penguin => 0.8,
            .cactus, .boat => 2.4,
            else => 1.7,
        };
        if (b.dist[i] < 1.6 + p.radius() * 0.8 or !allowed(b, i, cells, x, z, top) or !clear(b, i, p.radius())) continue;
        add(b, spots, .{ .prop = p, .at = .{ .x = x, .y = if (floating) WaterLevel - 0.15 else h, .z = z }, .rot = r.int(u2), .variant = variant });
    }
    if (b.look != .meadow and b.look != .lagoon) return;
    const tufts: usize = if (b.look == .meadow) 260 else 90;
    var n: usize = 0;
    for (0..tufts * 6) |_| {
        if (n == tufts) break;
        const i = r.uintLessThan(usize, N * N);
        const x = b.ox + (@as(f32, @floatFromInt(i % N)) + 0.5) * S;
        const z = b.oz + (@as(f32, @floatFromInt(i / N)) + 0.5) * S;
        const h = b.height[i];
        if (h <= WaterLevel + 0.6 or std.math.hypot(x - mid.x, z - mid.z) > 17 or b.taken[i]) continue;
        const p: Prop = if (b.look == .meadow and r.uintLessThan(u8, 3) == 0) .flower else .grass;
        add(b, spots, .{ .prop = p, .at = .{ .x = x, .y = h, .z = z }, .variant = r.uintLessThan(u8, 4) });
        n += 1;
    }
}

fn clear(b: *const Bake, i: usize, radius: f32) bool {
    const n: i32 = @intFromFloat(@ceil(radius / S));
    const cx: i32 = @intCast(i % N);
    const cz: i32 = @intCast(i / N);
    const h = b.height[i];
    var dz = -n;
    while (dz <= n) : (dz += 1) {
        var dx = -n;
        while (dx <= n) : (dx += 1) {
            const x = cx + dx;
            const z = cz + dz;
            if (x < 1 or z < 1 or x >= N - 1 or z >= N - 1) return false;
            const k: usize = @intCast(z * N + x);
            if (b.taken[k]) return false;
            if (@abs(dx) <= 1 and @abs(dz) <= 1 and @abs(b.height[k] - h) > 0.51) return false;
        }
    }
    return true;
}

fn add(b: *Bake, spots: *std.ArrayList(Spot), s: Spot) void {
    var spot = s;
    const cx: i32 = @intFromFloat(@floor((s.at.x - b.ox) / S));
    const cz: i32 = @intFromFloat(@floor((s.at.z - b.oz) / S));
    if (spots.items.len == 0) spot.at.y = b.at(cx, cz);
    const n: i32 = @intFromFloat(@ceil(s.prop.radius() / S));
    var dz = -n;
    while (dz <= n) : (dz += 1) {
        var dx = -n;
        while (dx <= n) : (dx += 1) {
            const x = cx + dx;
            const z = cz + dz;
            if (x < 0 or z < 0 or x >= N or z >= N) continue;
            b.taken[@intCast(z * N + x)] = true;
        }
    }
    spots.append(gpa, spot) catch {};
}

/// Farbe eines Stuecks Boden. `top` ist die Oberseite, sonst die Wand in Hoehe `y`.
fn ground(b: *const Bake, i: i32, j: i32, y: f32, top: bool, steep: bool) Color {
    const h1 = voxel.hash(i, 5, j);
    const patch = b.noise(@as(f32, @floatFromInt(i)) * 0.09 + 11, @as(f32, @floatFromInt(j)) * 0.09);
    const wet = y < WaterLevel + 0.6;
    const c: Color = switch (b.look) {
        .studio => hex(0xffffff),
        .meadow => if (wet) hex(0xe8d8a0) else if (top) blend(hex(0x6cb848), hex(0xa4d858), patch * 1.2 - 0.1) else if (steep) blend(hex(0x9a8a80), hex(0xb4a89c), h1) else blend(hex(0x8a6448), hex(0xa07a56), h1),
        .canyon => blk: {
            const band = @mod(@floor(y / S), 5);
            const strata = if (band == 0) hex(0xa85444) else if (band < 3) hex(0xd8825a) else hex(0xf0a878);
            break :blk if (top) blend(hex(0xf4b880), hex(0xffd8a0), patch) else strata;
        },
        .lagoon => if (top and !wet and y > WaterLevel + 1.4) blend(hex(0x58c070), hex(0x90dc80), patch) else if (top) blend(hex(0xfff0c8), hex(0xf8dca0), patch) else blend(hex(0xd8b888), hex(0xc8a070), h1),
        .night => if (top) blend(hex(0x3f4a94), hex(0x5a6cc0), patch) else blend(hex(0x30306c), hex(0x3c3c80), h1),
        .frost => if (top) blend(hex(0xe4ecff), hex(0xffffff), patch) else if (steep) blend(hex(0x7484b8), hex(0x8c9ccc), h1) else blend(hex(0xb8c8ec), hex(0xa8b8e0), h1),
        .core => if (top) blend(hex(0x4c3844), hex(0x685060), patch) else blend(hex(0x382834), hex(0x4c3440), h1),
    };
    return voxel.dim(c, 0.95 + 0.08 * h1);
}

fn terrain(b: *const Bake, solid: *Builder, glow: *Builder, mid: V3) void {
    var j: i32 = 0;
    while (j < N) : (j += 1) {
        var i: i32 = 0;
        while (i < N) : (i += 1) {
            const h = b.at(i, j);
            const x = b.ox + @as(f32, @floatFromInt(i)) * S;
            const z = b.oz + @as(f32, @floatFromInt(j)) * S;
            if (std.math.hypot(x - mid.x, z - mid.z) > 33) continue;
            // Unter undurchsichtigem Wasser sieht man nichts
            const drop_x = b.at(i + 1, j);
            const drop_z = b.at(i, j + 1);
            if (h > WaterLevel) {
                var light: [4][2]f32 = undefined;
                const p = voxel.face(1, true, .{ .x = x, .y = h - S, .z = z }, .{ .x = x + S, .y = h, .z = z + S });
                for (p, 0..) |v, k| {
                    const sx: i32 = if (v.x > x + 0.1) 1 else -1;
                    const sz: i32 = if (v.z > z + 0.1) 1 else -1;
                    var ao: f32 = 1;
                    if (b.at(i + sx, j) > h) ao -= 0.16;
                    if (b.at(i, j + sz) > h) ao -= 0.16;
                    if (b.at(i + sx, j + sz) > h) ao -= 0.10;
                    const sun = b.sunAt(.{ .x = v.x + 0.01, .y = v.y - 0.3, .z = v.z + 0.01 }, .{ .x = 0, .y = 1, .z = 0 });
                    light[k] = .{ ao, sun };
                }
                const steep = @abs(drop_x - h) > 1 or @abs(drop_z - h) > 1;
                // Lava laeuft den Vulkan hinunter
                const hot = b.look == .core and h > 3 and (h >= 9 and h < 10.6 or @abs(b.noise(x * 0.35, z * 0.1) - 0.5) < 0.045);
                if (hot) glow.quad(p, .{ .x = 0, .y = 1, .z = 0 }, hex(0xff7a28), @splat(.{ 1, 1 })) else solid.quad(p, .{ .x = 0, .y = 1, .z = 0 }, ground(b, i, j, h, true, steep), light);
            }
            for ([_]f32{ drop_x, drop_z }, 0..) |other, side| {
                if (other >= h) continue;
                var y = @max(other, WaterLevel - S);
                const bottom = y;
                while (y < h) : (y += S) {
                    const axis: usize = if (side == 0) 0 else 2;
                    const lo: V3 = .{ .x = x, .y = y, .z = z };
                    const hi: V3 = .{ .x = x + S, .y = y + S, .z = z + S };
                    const n = voxel.normal(axis, true);
                    const sun = b.sunAt(.{ .x = x + S / 2.0, .y = y + S / 2.0, .z = z + S / 2.0 }, n);
                    const p = voxel.face(axis, true, lo, hi);
                    var light: [4][2]f32 = undefined;
                    for (p, 0..) |v, k| light[k] = .{ if (y == bottom and v.y < y + 0.1) 0.72 else 1, sun };
                    // Gras haengt ein Stueck ueber die Kante
                    const lip = y + S >= h and (b.look == .meadow or b.look == .frost or b.look == .night);
                    const color = if (lip) voxel.dim(ground(b, i, j, h, true, false), 0.9) else ground(b, i, j, y, false, h - other > 1.5);
                    solid.quad(p, n, color, light);
                }
            }
        }
    }
}

/// Eine Flaeche auf Hoehe des Wassers. Rot: Naehe zum Ufer, Alpha: Sonne.
fn water(b: *const Bake) rl.Mesh {
    var out: Builder = .{};
    var shore: [(N + 1) * (N + 1)]f32 = undefined;
    for (0..N + 1) |j| for (0..N + 1) |i| {
        var best: f32 = 0;
        var dj: i32 = -4;
        while (dj < 4) : (dj += 1) {
            var di: i32 = -4;
            while (di < 4) : (di += 1) {
                if (b.at(@as(i32, @intCast(i)) + di, @as(i32, @intCast(j)) + dj) <= WaterLevel) continue;
                const d = std.math.hypot(@as(f32, @floatFromInt(di)) + 0.5, @as(f32, @floatFromInt(dj)) + 0.5);
                best = @max(best, 1 - (d - 0.7) / 4.2);
            }
        }
        shore[j * (N + 1) + i] = std.math.clamp(best, 0, 1);
    };
    for (0..N) |j| for (0..N) |i| {
        if (b.height[j * N + i] > WaterLevel) continue;
        const x = b.ox + @as(f32, @floatFromInt(i)) * S;
        const z = b.oz + @as(f32, @floatFromInt(j)) * S;
        const y = WaterLevel - 0.12;
        const p = voxel.face(1, true, .{ .x = x, .y = y, .z = z }, .{ .x = x + S, .y = y, .z = z + S });
        var light: [4][2]f32 = undefined;
        for (p, 0..) |v, k| {
            const ci = i + @as(usize, if (v.x > x + 0.1) 1 else 0);
            const cj = j + @as(usize, if (v.z > z + 0.1) 1 else 0);
            light[k] = .{ shore[cj * (N + 1) + ci], b.sunAt(.{ .x = v.x + 0.01, .y = v.y, .z = v.z + 0.01 }, .{ .x = 0, .y = 1, .z = 0 }) };
        }
        out.quad(p, .{ .x = 0, .y = 1, .z = 0 }, .{ 1, 1, 1 }, light);
    };
    return out.finish();
}
