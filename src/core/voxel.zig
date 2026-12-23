//! Baut Meshes aus Voxeln: freie Vierecke fuer die Landschaft und kleine Modelle (Baeume, Haeuser, ...).
//! Umgebungsverdeckung und Sonnenschatten werden gleich in die Eckfarben gerechnet.
const std = @import("std");
const rl = @import("raylib");
const V3 = rl.Vector3;

const gpa = std.heap.c_allocator;

pub const Color = [3]f32;

pub fn hex(v: u24) Color {
    return .{ @as(f32, @floatFromInt(v >> 16)) / 255, @as(f32, @floatFromInt(v >> 8 & 0xff)) / 255, @as(f32, @floatFromInt(v & 0xff)) / 255 };
}

pub fn blend(a: Color, b: Color, t: f32) Color {
    const k = std.math.clamp(t, 0, 1);
    return .{ a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k };
}

pub fn dim(c: Color, k: f32) Color {
    return .{ c[0] * k, c[1] * k, c[2] * k };
}

/// Fester Zufallswert zwischen 0 und 1 fuer einen Ort.
pub fn hash(x: i32, y: i32, z: i32) f32 {
    var h: u32 = @bitCast(x *% 374761393 +% y *% 668265263 +% z *% 1274126177);
    h = (h ^ (h >> 13)) *% 1274126177;
    h ^= h >> 16;
    return @as(f32, @floatFromInt(h & 0xffff)) / 65535.0;
}

pub const Builder = struct {
    pos: std.ArrayList(f32) = .empty,
    nrm: std.ArrayList(f32) = .empty,
    col: std.ArrayList(u8) = .empty,

    pub fn deinit(self: *Builder) void {
        self.pos.deinit(gpa);
        self.nrm.deinit(gpa);
        self.col.deinit(gpa);
    }

    /// Ecken gegen den Uhrzeigersinn. `light[i]`: x Umgebungslicht, y Sonne.
    pub fn quad(self: *Builder, p: [4]V3, n: V3, color: Color, light: [4][2]f32) void {
        // Die Diagonale so legen, dass die Verdeckung gleichmaessig verlaeuft
        const order: [6]usize = if (light[0][0] + light[2][0] >= light[1][0] + light[3][0]) .{ 0, 1, 2, 0, 2, 3 } else .{ 1, 2, 3, 1, 3, 0 };
        for (order) |i| {
            self.pos.appendSlice(gpa, &.{ p[i].x, p[i].y, p[i].z }) catch return;
            self.nrm.appendSlice(gpa, &.{ n.x, n.y, n.z }) catch return;
            const a = light[i][0];
            self.col.appendSlice(gpa, &.{ byte(color[0] * a), byte(color[1] * a), byte(color[2] * a), byte(light[i][1]) }) catch return;
        }
    }

    pub fn box(self: *Builder, lo: V3, hi: V3, color: Color) void {
        for (0..3) |axis| for ([_]bool{ false, true }) |positive|
            self.quad(face(axis, positive, lo, hi), normal(axis, positive), color, @splat(.{ 1, 1 }));
    }

    pub fn empty(self: *const Builder) bool {
        return self.pos.items.len == 0;
    }

    /// Laedt das Mesh auf die Grafikkarte. Im Hauptspeicher bleibt nichts davon.
    pub fn finish(self: *Builder) rl.Mesh {
        defer self.deinit();
        var mesh = std.mem.zeroes(rl.Mesh);
        if (self.empty()) return mesh;
        mesh.vertexCount = @intCast(self.pos.items.len / 3);
        mesh.triangleCount = @divExact(mesh.vertexCount, 3);
        mesh.vertices = self.pos.items.ptr;
        mesh.normals = self.nrm.items.ptr;
        mesh.colors = self.col.items.ptr;
        rl.uploadMesh(&mesh, false);
        mesh.vertices = null;
        mesh.normals = null;
        mesh.colors = null;
        return mesh;
    }
};

fn byte(x: f32) u8 {
    return @intFromFloat(@min(255, @max(0, x * 255)));
}

pub fn normal(axis: usize, positive: bool) V3 {
    var n = [3]f32{ 0, 0, 0 };
    n[axis] = if (positive) 1 else -1;
    return .{ .x = n[0], .y = n[1], .z = n[2] };
}

/// Ecken einer Quaderseite. Reihenfolge der Achsen (u, v): (-,-) (+,-) (+,+) (-,+) bei positiver Seite.
pub fn face(axis: usize, positive: bool, lo: V3, hi: V3) [4]V3 {
    const l = [3]f32{ lo.x, lo.y, lo.z };
    const h = [3]f32{ hi.x, hi.y, hi.z };
    const u = (axis + 1) % 3;
    const v = (axis + 2) % 3;
    var out: [4]V3 = undefined;
    const uv = [4][2]bool{ .{ false, false }, .{ true, false }, .{ true, true }, .{ false, true } };
    for (0..4) |i| {
        const c = if (positive) uv[i] else uv[3 - i];
        var p: [3]f32 = undefined;
        p[axis] = if (positive) h[axis] else l[axis];
        p[u] = if (c[0]) h[u] else l[u];
        p[v] = if (c[1]) h[v] else l[v];
        out[i] = .{ .x = p[0], .y = p[1], .z = p[2] };
    }
    return out;
}

pub const Kind = enum { solid, leaf, glow };

/// Kleines Voxelmodell. y zeigt nach oben, die Mitte des Bodens ist der Ursprung.
pub const Model = struct {
    pub const W = 32;
    pub const H = 48;
    pub const Paint = struct { color: Color, kind: Kind = .solid };

    data: [W * W * H]u8 = @splat(0),
    paints: [24]Paint = undefined,
    paint_len: u8 = 0,
    top: i32 = 0,

    pub fn paint(self: *Model, color: u24, kind: Kind) u8 {
        self.paints[self.paint_len] = .{ .color = hex(color), .kind = kind };
        self.paint_len += 1;
        return self.paint_len;
    }

    pub fn get(self: *const Model, x: i32, y: i32, z: i32) u8 {
        if (x < 0 or y < 0 or z < 0 or x >= W or z >= W or y >= H) return 0;
        return self.data[@intCast((y * W + z) * W + x)];
    }

    /// Koordinaten hier und in allen Malfunktionen: x und z um die Mitte herum
    pub fn set(self: *Model, x: i32, y: i32, z: i32, p: u8) void {
        const i = x + W / 2;
        const k = z + W / 2;
        if (i < 0 or y < 0 or k < 0 or i >= W or k >= W or y >= H) return;
        self.data[@intCast((y * W + k) * W + i)] = p;
        if (p != 0) self.top = @max(self.top, y + 1);
    }

    /// Quader, Grenzen eingeschlossen
    pub fn box(self: *Model, a: [3]i32, b: [3]i32, p: u8) void {
        var y = a[1];
        while (y <= b[1]) : (y += 1) {
            var z = a[2];
            while (z <= b[2]) : (z += 1) {
                var x = a[0];
                while (x <= b[0]) : (x += 1) self.set(x, y, z, p);
            }
        }
    }

    /// Ellipsoid mit ausgefranstem Rand
    pub fn ball(self: *Model, c: [3]f32, r: [3]f32, rough: f32, p: u8, q: u8, seed: i32) void {
        var y: i32 = @intFromFloat(@floor(c[1] - r[1]));
        while (@as(f32, @floatFromInt(y)) <= c[1] + r[1]) : (y += 1) {
            var z: i32 = @intFromFloat(@floor(c[2] - r[2]));
            while (@as(f32, @floatFromInt(z)) <= c[2] + r[2]) : (z += 1) {
                var x: i32 = @intFromFloat(@floor(c[0] - r[0]));
                while (@as(f32, @floatFromInt(x)) <= c[0] + r[0]) : (x += 1) {
                    const dx = (@as(f32, @floatFromInt(x)) + 0.5 - c[0]) / r[0];
                    const dy = (@as(f32, @floatFromInt(y)) + 0.5 - c[1]) / r[1];
                    const dz = (@as(f32, @floatFromInt(z)) + 0.5 - c[2]) / r[2];
                    const h = hash(x + seed * 31, y, z - seed * 17);
                    if (dx * dx + dy * dy + dz * dz > 1 - rough * h) continue;
                    self.set(x, y, z, if (hash(x, y + seed, z) < 0.35 + 0.35 * dy) q else p);
                }
            }
        }
    }

    pub fn disc(self: *Model, y: i32, r: f32, p: u8) void {
        var z: i32 = -15;
        while (z < 16) : (z += 1) {
            var x: i32 = -15;
            while (x < 16) : (x += 1) {
                const fx = @as(f32, @floatFromInt(x)) + 0.5;
                const fz = @as(f32, @floatFromInt(z)) + 0.5;
                if (fx * fx + fz * fz <= r * r) self.set(x, y, z, p);
            }
        }
    }

    /// Voxel nach einer Vierteldrehung um die Hochachse
    pub fn turned(self: *const Model, rot: u2, x: i32, y: i32, z: i32) u8 {
        return switch (rot) {
            0 => self.get(x, y, z),
            1 => self.get(z, y, W - 1 - x),
            2 => self.get(W - 1 - x, y, W - 1 - z),
            3 => self.get(W - 1 - z, y, x),
        };
    }

    pub const Target = struct { solid: *Builder, leaf: *Builder, glow: *Builder };

    /// Haengt die sichtbaren Seiten an. Die Kamera schaut immer aus +x +z, deshalb
    /// reichen drei Richtungen, ausser das Modell dreht sich (`all`).
    pub fn emit(self: *const Model, out: Target, at: V3, size: f32, rot: u2, all: bool, ctx: anytype) void {
        const half = @as(f32, W) / 2 * size;
        var y: i32 = 0;
        while (y < self.top) : (y += 1) {
            var z: i32 = 0;
            while (z < W) : (z += 1) {
                var x: i32 = 0;
                while (x < W) : (x += 1) {
                    const p = self.turned(rot, x, y, z);
                    if (p == 0) continue;
                    const pt = self.paints[p - 1];
                    const lo: V3 = .{ .x = at.x - half + @as(f32, @floatFromInt(x)) * size, .y = at.y + @as(f32, @floatFromInt(y)) * size, .z = at.z - half + @as(f32, @floatFromInt(z)) * size };
                    const hi: V3 = .{ .x = lo.x + size, .y = lo.y + size, .z = lo.z + size };
                    const color = if (pt.kind == .glow) pt.color else dim(pt.color, 0.93 + 0.14 * hash(x, y, z));
                    const b = switch (pt.kind) {
                        .solid => out.solid,
                        .leaf => out.leaf,
                        .glow => out.glow,
                    };
                    for (0..3) |axis| for ([_]bool{ true, false }) |positive| {
                        if (!positive and !all) continue;
                        const s: i32 = if (positive) 1 else -1;
                        var o = [3]i32{ x, y, z };
                        o[axis] += s;
                        if (self.turned(rot, o[0], o[1], o[2]) != 0) continue;
                        const sun = ctx.sunAt(.{ .x = (lo.x + hi.x) / 2, .y = (lo.y + hi.y) / 2, .z = (lo.z + hi.z) / 2 }, normal(axis, positive));
                        var light: [4][2]f32 = undefined;
                        const u = (axis + 1) % 3;
                        const v = (axis + 2) % 3;
                        const uv = [4][2]i32{ .{ -1, -1 }, .{ 1, -1 }, .{ 1, 1 }, .{ -1, 1 } };
                        for (0..4) |i| {
                            const c = if (positive) uv[i] else uv[3 - i];
                            var a = o;
                            a[u] += c[0];
                            var d = o;
                            d[v] += c[1];
                            var e = a;
                            e[v] += c[1];
                            var ao: f32 = 1;
                            if (pt.kind != .glow) {
                                if (self.turned(rot, a[0], a[1], a[2]) != 0) ao -= 0.14;
                                if (self.turned(rot, d[0], d[1], d[2]) != 0) ao -= 0.14;
                                if (self.turned(rot, e[0], e[1], e[2]) != 0) ao -= 0.10;
                            }
                            light[i] = .{ ao, sun };
                        }
                        b.quad(face(axis, positive, lo, hi), normal(axis, positive), color, light);
                    };
                }
            }
        }
    }
};

/// Fuer Modelle ohne Umgebung
pub const Open = struct {
    pub fn sunAt(_: Open, _: V3, _: V3) f32 {
        return 1;
    }
};
