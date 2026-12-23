//! Alle Modelle der Landschaften, aus Voxeln gemalt.
const std = @import("std");
const voxel = @import("voxel.zig");
const Model = voxel.Model;

pub const Prop = enum {
    // Wiese
    oak,
    blossom,
    birch,
    windmill,
    house,
    sheep,
    fence,
    // Schlucht
    cactus,
    arch,
    bones,
    shrub,
    tent,
    // Lagune
    palm,
    lighthouse,
    boat,
    shell,
    // Nacht
    mushroom,
    mushroom_small,
    shrine,
    lantern,
    crystal,
    // Eis
    pine,
    cabin,
    penguin,
    icicle,
    snowman,
    // Vulkan
    furnace,
    pipe,
    pylon,
    ember_rock,
    gear_tower,
    // ueberall
    rock,
    grass,
    flower,

    /// Kantenlaenge eines Voxels in Feldern
    pub fn scale(self: Prop) f32 {
        return switch (self) {
            .windmill, .lighthouse, .gear_tower, .arch, .shrine => 0.25,
            .house, .cabin, .furnace, .oak, .blossom, .pine, .palm, .mushroom, .pylon, .birch => 0.2,
            .grass, .flower, .sheep, .penguin, .shell, .snowman => 0.1,
            else => 0.16,
        };
    }

    /// So weit halten andere Modelle Abstand
    pub fn radius(self: Prop) f32 {
        return switch (self) {
            .windmill, .lighthouse, .gear_tower, .arch, .shrine => 3.2,
            .house, .cabin, .furnace, .tent => 2.2,
            .oak, .blossom, .palm, .mushroom, .pine, .pylon => 1.4,
            .grass, .flower => 0.35,
            else => 0.9,
        };
    }
};

pub fn build(m: *Model, prop: Prop, variant: u8) void {
    m.* = .{};
    const v: i32 = variant;
    switch (prop) {
        .oak, .blossom => {
            const bark = m.paint(0x7a4f38, .solid);
            const a = if (prop == .oak) m.paint(0x5cab3e, .leaf) else m.paint(0xff9fc0, .leaf);
            const b = if (prop == .oak) m.paint(0x86cc4c, .leaf) else m.paint(0xffc8d8, .leaf);
            const h = 5 + v;
            m.box(.{ -1, 0, -1 }, .{ 0, h + 2, 0 }, bark);
            m.box(.{ -2, 0, -1 }, .{ 1, 0, 0 }, bark);
            const f: f32 = @floatFromInt(h);
            m.ball(.{ 0, f + 4, 0 }, .{ 5.2, 4.4, 5.2 }, 0.3, a, b, v);
            m.ball(.{ 3, f + 2, 2 }, .{ 3.2, 2.8, 3.2 }, 0.35, a, b, v + 3);
            m.ball(.{ -3, f + 2.5, 1.5 }, .{ 3, 2.6, 3 }, 0.35, a, b, v + 5);
        },
        .birch => {
            const bark = m.paint(0xf2eee4, .solid);
            const mark = m.paint(0x4a4440, .solid);
            const a = m.paint(0xf0b83c, .leaf);
            const b = m.paint(0xffd860, .leaf);
            m.box(.{ 0, 0, 0 }, .{ 0, 10 + v, 0 }, bark);
            for ([_]i32{ 2, 5, 7 }) |y| m.set(0, y, 0, mark);
            const f: f32 = @floatFromInt(10 + v);
            m.ball(.{ 0.5, f, 0.5 }, .{ 3, 5.4, 3 }, 0.35, a, b, v);
        },
        .windmill => {
            const stone = m.paint(0xf6efe0, .solid);
            const wood = m.paint(0x8a5a3c, .solid);
            const roof = m.paint(0xd8503c, .solid);
            const lit = m.paint(0xffd878, .glow);
            for (0..16) |k| {
                const y: i32 = @intCast(k);
                m.disc(y, 5.4 - @as(f32, @floatFromInt(y)) * 0.13, stone);
            }
            m.disc(5, 5.1, wood);
            m.disc(11, 4.3, wood);
            for (0..5) |k| m.disc(16 + @as(i32, @intCast(k)), 4.8 - @as(f32, @floatFromInt(k)), roof);
            m.box(.{ -1, 0, 4 }, .{ 0, 3, 4 }, wood);
            m.box(.{ 4, 0, -1 }, .{ 5, 3, 0 }, wood);
            m.box(.{ 4, 7, -1 }, .{ 4, 8, 0 }, lit);
            m.box(.{ -1, 7, 4 }, .{ 0, 8, 4 }, lit);
            // Nabe fuer die Fluegel, siehe Scenery.animate
            m.box(.{ 4, 13, -1 }, .{ 6, 14, 0 }, wood);
        },
        .house, .cabin => {
            const wall = if (prop == .house) m.paint(0xfff4e0, .solid) else m.paint(0x9a6040, .solid);
            const dark = m.paint(0x6a4030, .solid);
            const roof = if (prop == .house) m.paint(if (variant % 2 == 0) 0xd86a4a else 0x5a86c8, .solid) else m.paint(0xf8fbff, .solid);
            const lit = m.paint(0xffd070, .glow);
            m.box(.{ -5, 0, -4 }, .{ 4, 5, 3 }, wall);
            if (prop == .cabin) for ([_]i32{ 1, 3, 5 }) |y| m.box(.{ -5, y, -4 }, .{ 4, y, 3 }, dark);
            var k: i32 = 0;
            while (k < 5) : (k += 1) m.box(.{ -6, 6 + k, -5 + k }, .{ 5, 6 + k, 4 - k }, roof);
            m.box(.{ 4, 1, -2 }, .{ 4, 3, -1 }, lit);
            m.box(.{ -3, 2, 3 }, .{ -2, 3, 3 }, lit);
            m.box(.{ 1, 0, 3 }, .{ 2, 3, 3 }, dark);
            m.box(.{ -4, 7, 1 }, .{ -3, 12, 2 }, dark);
        },
        .sheep => {
            const wool = m.paint(0xffffff, .solid);
            const soft = m.paint(0xeae6f0, .solid);
            const skin = m.paint(0x3c3440, .solid);
            m.ball(.{ 0, 5, 0 }, .{ 4.2, 3, 3 }, 0.12, wool, soft, v);
            for ([_][2]i32{ .{ -2, -2 }, .{ 1, -2 }, .{ -2, 1 }, .{ 1, 1 } }) |l| m.box(.{ l[0], 0, l[1] }, .{ l[0], 2, l[1] }, skin);
            m.box(.{ 4, 5, -1 }, .{ 6, 7, 0 }, skin);
            m.box(.{ 3, 7, -2 }, .{ 4, 8, 1 }, wool);
        },
        .fence => {
            const wood = m.paint(0xb88458, .solid);
            for ([_]i32{ -7, 0, 7 }) |x| m.box(.{ x, 0, 0 }, .{ x, 5, 0 }, wood);
            m.box(.{ -7, 2, 0 }, .{ 7, 2, 0 }, wood);
            m.box(.{ -7, 4, 0 }, .{ 7, 4, 0 }, wood);
        },
        .cactus => {
            const a = m.paint(0x3f9a62, .solid);
            const b = m.paint(0x5fc07c, .solid);
            const bloom = m.paint(0xff6a9a, .solid);
            const h = 9 + 2 * v;
            m.box(.{ -1, 0, -1 }, .{ 1, h, 1 }, a);
            m.box(.{ 0, 0, 1 }, .{ 0, h, 1 }, b);
            m.box(.{ 1, 0, 0 }, .{ 1, h, 0 }, b);
            m.box(.{ -5, 4, 0 }, .{ -2, 5, 1 }, a);
            m.box(.{ -5, 5, 0 }, .{ -4, 8, 1 }, a);
            m.box(.{ 0, 5, 2 }, .{ 1, 6, 4 }, a);
            m.box(.{ 0, 6, 4 }, .{ 1, 9, 5 }, b);
            m.box(.{ -1, h + 1, -1 }, .{ 0, h + 1, 0 }, bloom);
        },
        .arch => {
            const a = m.paint(0xd8825a, .solid);
            const b = m.paint(0xf0a878, .solid);
            const c = m.paint(0xa85444, .solid);
            var y: i32 = 0;
            while (y < 17) : (y += 1) {
                const p = if (@mod(y, 5) == 0) c else if (@mod(y, 5) < 3) a else b;
                const grow = @divTrunc(y, 6);
                if (y < 12) {
                    m.box(.{ -3, y, -11 }, .{ 2, y, -6 + grow }, p);
                    m.box(.{ -3, y, 6 - grow }, .{ 2, y, 10 }, p);
                } else m.box(.{ -3, y, -11 + (y - 12) }, .{ 2, y, 10 - (y - 12) }, p);
            }
        },
        .bones => {
            const b = m.paint(0xfaf0dc, .solid);
            var x: i32 = -7;
            while (x < 7) : (x += 3) {
                m.box(.{ x, 0, -3 }, .{ x, 4, -3 }, b);
                m.box(.{ x, 0, 3 }, .{ x, 4, 3 }, b);
                m.box(.{ x, 5, -2 }, .{ x, 5, 2 }, b);
            }
            m.box(.{ -8, 6, 0 }, .{ 7, 6, 0 }, b);
        },
        .shrub => {
            const a = m.paint(0xb8a04c, .leaf);
            const b = m.paint(0xd8c468, .leaf);
            m.ball(.{ 0, 1.5, 0 }, .{ 3, 2.6, 3 }, 0.8, a, b, v);
        },
        .tent => {
            const a = m.paint(0xf8e8c8, .solid);
            const b = m.paint(0x3f8fa8, .solid);
            const lit = m.paint(0xffc060, .glow);
            var k: i32 = 0;
            while (k < 9) : (k += 1) m.box(.{ -7, k, -8 + k }, .{ 6, k, 7 - k }, if (@mod(k, 4) < 2) a else b);
            m.box(.{ 6, 0, -2 }, .{ 6, 4, 1 }, lit);
        },
        .palm => {
            const bark = m.paint(0xa87850, .solid);
            const a = m.paint(0x2fa86c, .leaf);
            const b = m.paint(0x66d080, .leaf);
            const nut = m.paint(0x6a4028, .solid);
            const h: i32 = 11 + v;
            var y: i32 = 0;
            while (y <= h) : (y += 1) {
                const lean = @divTrunc(y * y, 45);
                m.box(.{ lean - 1, y, -1 }, .{ lean, y, 0 }, bark);
            }
            const c = @divTrunc(h * h, 45);
            for ([_][2]i32{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 }, .{ 1, 1 }, .{ -1, 1 }, .{ 1, -1 }, .{ -1, -1 } }, 0..) |d, i| {
                var k: i32 = 0;
                const reach: i32 = if (i < 4) 8 else 6;
                while (k < reach) : (k += 1) {
                    const fall = h + 2 - @divTrunc(k * k, 10);
                    m.box(.{ c + d[0] * k - @as(i32, @intCast(@abs(d[1]))), fall, d[1] * k - @as(i32, @intCast(@abs(d[0]))) }, .{ c + d[0] * k, fall, d[1] * k }, if (@mod(k, 3) == 0) b else a);
                }
            }
            m.box(.{ c - 1, h, 1 }, .{ c, h + 1, 1 }, nut);
        },
        .lighthouse => {
            const white = m.paint(0xffffff, .solid);
            const red = m.paint(0xf05248, .solid);
            const base = m.paint(0x7a8a98, .solid);
            const lit = m.paint(0xfff0a0, .glow);
            var y: i32 = 0;
            while (y < 22) : (y += 1)
                m.disc(y, if (y < 2) 6 else 4.4 - @as(f32, @floatFromInt(y)) * 0.06, if (y < 2) base else if (@mod(@divTrunc(y - 2, 4), 2) == 0) white else red);
            m.disc(22, 4.6, base);
            m.box(.{ -2, 23, -2 }, .{ 1, 25, 1 }, lit);
            m.disc(26, 3.6, red);
            m.disc(27, 2.4, red);
            m.disc(28, 1.2, red);
        },
        .boat => {
            const wood = m.paint(0xb06a3c, .solid);
            const inside = m.paint(0xe8b880, .solid);
            const sail = m.paint(0xfffaf0, .solid);
            const flag = m.paint(0xff5a4a, .solid);
            m.box(.{ -6, 0, -2 }, .{ 5, 0, 1 }, wood);
            m.box(.{ -7, 1, -3 }, .{ 6, 2, 2 }, wood);
            m.box(.{ -6, 2, -2 }, .{ 5, 2, 1 }, inside);
            m.box(.{ 0, 3, 0 }, .{ 0, 15, 0 }, wood);
            var k: i32 = 0;
            while (k < 9) : (k += 1) m.box(.{ 1, 5 + k, 0 }, .{ 7 - @divTrunc(k * 3, 4), 5 + k, 0 }, sail);
            m.box(.{ -2, 15, 0 }, .{ -1, 15, 0 }, flag);
        },
        .shell => {
            const a = m.paint(0xffb0a0, .solid);
            const b = m.paint(0xfff0e8, .solid);
            m.ball(.{ 0, 1, 0 }, .{ 3.4, 2.2, 3.4 }, 0.1, a, b, v);
        },
        .mushroom, .mushroom_small => {
            const stem = m.paint(0xd8d0f0, .solid);
            const cap = m.paint(if (variant % 2 == 0) 0x6a48c8 else 0x2f78c0, .solid);
            const cap2 = m.paint(if (variant % 2 == 0) 0x8a62e8 else 0x48a0e0, .solid);
            const lit = m.paint(if (variant % 2 == 0) 0x9ffcff else 0xffb8f8, .glow);
            const big = prop == .mushroom;
            const h: i32 = if (big) 9 + 2 * v else 3 + v;
            const r: f32 = if (big) 6.6 else 3.4;
            m.box(.{ -1, 0, -1 }, .{ 0, h, 0 }, stem);
            if (big) m.box(.{ -2, 0, -2 }, .{ 1, 1, 1 }, stem);
            m.disc(h, r - 1.2, lit);
            m.disc(h + 1, r, cap);
            m.disc(h + 2, r - 0.6, cap2);
            m.disc(h + 3, r - 2.0, cap2);
            if (big) m.disc(h + 4, r - 3.6, cap2);
            for (0..7) |i| {
                const a = @as(f32, @floatFromInt(i)) * 2.4 + @as(f32, @floatFromInt(v));
                const d = r * 0.62;
                m.set(@intFromFloat(@round(@cos(a) * d)), h + 2 + @as(i32, if (big and i % 2 == 0) 1 else 0), @intFromFloat(@round(@sin(a) * d)), lit);
            }
        },
        .shrine => {
            const red = m.paint(0xe84a58, .solid);
            const dark = m.paint(0x2a2648, .solid);
            const stone = m.paint(0x7a80b8, .solid);
            const lit = m.paint(0xffd878, .glow);
            m.box(.{ -4, 0, -10 }, .{ 3, 1, 9 }, stone);
            m.box(.{ -1, 1, -7 }, .{ 0, 13, -6 }, red);
            m.box(.{ -1, 1, 5 }, .{ 0, 13, 6 }, red);
            m.box(.{ -1, 10, -9 }, .{ 0, 11, 8 }, red);
            m.box(.{ -2, 14, -10 }, .{ 1, 14, 9 }, red);
            m.box(.{ -2, 15, -12 }, .{ 1, 15, 11 }, dark);
            m.box(.{ -1, 7, -2 }, .{ 0, 9, 1 }, lit);
            m.box(.{ 2, 2, -9 }, .{ 3, 4, -8 }, lit);
            m.box(.{ 2, 2, 7 }, .{ 3, 4, 8 }, lit);
        },
        .lantern => {
            const post = m.paint(0x3a3560, .solid);
            const lit = m.paint(0xffcf70, .glow);
            m.box(.{ 0, 0, 0 }, .{ 0, 9, 0 }, post);
            m.box(.{ 0, 9, 0 }, .{ 3, 9, 0 }, post);
            m.box(.{ 2, 6, -1 }, .{ 4, 8, 1 }, lit);
            m.set(3, 5, 0, post);
        },
        .crystal, .icicle => {
            const c: u24 = if (prop == .icicle) 0x9fe8ff else if (variant % 2 == 0) 0x70f0ff else 0xe088ff;
            const lit = m.paint(c, .glow);
            const body = m.paint(if (prop == .icicle) 0xd8f4ff else c, .solid);
            m.box(.{ -1, 0, -1 }, .{ 1, 7 + v, 1 }, body);
            m.box(.{ 0, 7 + v, 0 }, .{ 0, 9 + v, 0 }, lit);
            m.box(.{ 2, 0, 0 }, .{ 3, 4, 1 }, body);
            m.box(.{ 2, 5, 0 }, .{ 2, 5, 0 }, lit);
            m.box(.{ -3, 0, 1 }, .{ -2, 3, 2 }, body);
            m.box(.{ 0, 2, 1 }, .{ 0, 6, 1 }, lit);
        },
        .pine => {
            const bark = m.paint(0x5c4034, .solid);
            const a = m.paint(0x2f6a5c, .leaf);
            const snow = m.paint(0xffffff, .leaf);
            m.box(.{ -1, 0, -1 }, .{ 0, 4, 0 }, bark);
            var layer: i32 = 0;
            while (layer < 4 + @divTrunc(v, 2)) : (layer += 1) {
                const r = 5.6 - @as(f32, @floatFromInt(layer)) * 1.15;
                m.disc(3 + layer * 3, r, a);
                m.disc(4 + layer * 3, r - 0.7, a);
                m.disc(5 + layer * 3, r - 1.8, snow);
            }
            m.box(.{ -1, 3 + layer * 3, -1 }, .{ 0, 4 + layer * 3, 0 }, snow);
        },
        .penguin => {
            const black = m.paint(0x283050, .solid);
            const white = m.paint(0xffffff, .solid);
            const orange = m.paint(0xffa030, .solid);
            m.box(.{ -2, 1, -2 }, .{ 1, 8, 2 }, black);
            m.box(.{ 2, 1, -1 }, .{ 2, 5, 1 }, white);
            m.box(.{ 2, 6, 0 }, .{ 3, 6, 0 }, orange);
            m.box(.{ 1, 0, -2 }, .{ 3, 0, -1 }, orange);
            m.box(.{ 1, 0, 1 }, .{ 3, 0, 2 }, orange);
            m.box(.{ -1, 3, 3 }, .{ 0, 6, 3 }, black);
        },
        .snowman => {
            const white = m.paint(0xffffff, .solid);
            const soft = m.paint(0xe4ecfa, .solid);
            const coal = m.paint(0x2a2a3a, .solid);
            const carrot = m.paint(0xff8a30, .solid);
            const scarf = m.paint(0xf04a5a, .solid);
            m.ball(.{ 0, 3, 0 }, .{ 4.4, 4, 4.4 }, 0.05, white, soft, v);
            m.ball(.{ 0, 9, 0 }, .{ 3.2, 3, 3.2 }, 0.05, white, soft, v);
            m.disc(7, 3.6, scarf);
            m.box(.{ 3, 9, 0 }, .{ 5, 9, 0 }, carrot);
            m.set(3, 11, -2, coal);
            m.set(3, 11, 1, coal);
            m.disc(12, 3.8, coal);
            m.box(.{ -2, 13, -2 }, .{ 1, 15, 1 }, coal);
        },
        .furnace => {
            const iron = m.paint(0x4c4458, .solid);
            const brass = m.paint(0xd8a048, .solid);
            const lit = m.paint(0xff8a30, .glow);
            m.box(.{ -5, 0, -5 }, .{ 4, 8, 4 }, iron);
            m.box(.{ -6, 9, -6 }, .{ 5, 10, 5 }, brass);
            m.box(.{ -6, 0, -6 }, .{ 5, 1, 5 }, brass);
            m.box(.{ 4, 3, -3 }, .{ 4, 6, 2 }, lit);
            m.box(.{ -3, 3, 4 }, .{ 2, 6, 4 }, lit);
            m.box(.{ 4, 3, -1 }, .{ 5, 6, -1 }, iron);
            m.box(.{ 4, 3, 1 }, .{ 5, 6, 1 }, iron);
            m.box(.{ -4, 11, -4 }, .{ -1, 18 + v, -1 }, iron);
            m.box(.{ -5, 18 + v, -5 }, .{ 0, 19 + v, 0 }, brass);
        },
        .pipe => {
            const brass = m.paint(0xc08848, .solid);
            const shine = m.paint(0xf0c070, .solid);
            m.box(.{ -1, 0, -1 }, .{ 1, 8, 1 }, brass);
            m.box(.{ -1, 6, 1 }, .{ 1, 8, 9 }, brass);
            m.box(.{ -1, 0, 7 }, .{ 1, 8, 9 }, brass);
            m.box(.{ -2, 4, -2 }, .{ 2, 5, 2 }, shine);
            m.box(.{ -2, 5, 4 }, .{ 2, 9, 5 }, shine);
        },
        .pylon => {
            const iron = m.paint(0x5a5068, .solid);
            const lit = m.paint(0xffb040, .glow);
            var y: i32 = 0;
            while (y < 14) : (y += 1) m.disc(y, if (@mod(y, 5) == 0) 2.8 else 1.7, if (@mod(y, 5) == 3) lit else iron);
            m.disc(14, 3.2, iron);
            m.box(.{ -1, 15, -1 }, .{ 0, 16, 0 }, lit);
        },
        .ember_rock, .rock => {
            const hot = prop == .ember_rock;
            const a = m.paint(if (hot) 0x4a3440 else 0x9298a4, .solid);
            const b = m.paint(if (hot) 0x64485a else 0xb4bac4, .solid);
            const f: f32 = @floatFromInt(v);
            m.ball(.{ 0, 1.6, 0 }, .{ 4 + 0.5 * f, 3.4 + 0.4 * f, 3.4 }, 0.28, a, b, v);
            m.ball(.{ 2.5, 1, 2.5 }, .{ 2.6, 2.2, 2.6 }, 0.28, a, b, v + 7);
            if (hot) {
                const lit = m.paint(0xff7a28, .glow);
                m.box(.{ 1, 0, 4 }, .{ 1, 2, 4 }, lit);
                m.box(.{ 4, 1, 0 }, .{ 4, 2, 1 }, lit);
            }
        },
        .gear_tower => {
            const iron = m.paint(0x50465c, .solid);
            const brass = m.paint(0xe0a850, .solid);
            const lit = m.paint(0xffa038, .glow);
            m.box(.{ -5, 0, -5 }, .{ 4, 17, 4 }, iron);
            for ([_]i32{ 0, 8, 17 }) |y| m.box(.{ -6, y, -6 }, .{ 5, y + 1, 5 }, brass);
            m.box(.{ 4, 3, -3 }, .{ 4, 6, -2 }, lit);
            m.box(.{ 4, 3, 1 }, .{ 4, 6, 2 }, lit);
            m.box(.{ -3, 3, 4 }, .{ -2, 6, 4 }, lit);
            m.box(.{ 1, 3, 4 }, .{ 2, 6, 4 }, lit);
            m.box(.{ -4, 19, -4 }, .{ -2, 25, -2 }, iron);
            m.box(.{ 1, 19, 0 }, .{ 3, 23, 2 }, iron);
            m.box(.{ -4, 26, -4 }, .{ -2, 26, -2 }, brass);
        },
        .grass => {
            const a = m.paint(0x78c048, .leaf);
            const b = m.paint(0xa0dc60, .leaf);
            m.box(.{ 0, 0, 0 }, .{ 0, 2 + v, 0 }, a);
            m.box(.{ 1, 0, 1 }, .{ 1, 1 + v, 1 }, b);
            m.box(.{ -1, 0, 1 }, .{ -1, 1, 1 }, a);
            m.box(.{ 1, 0, -1 }, .{ 1, 1, -1 }, b);
        },
        .flower => {
            const stem = m.paint(0x58a844, .leaf);
            const c = m.paint(([_]u24{ 0xff5a6a, 0xffd23c, 0xffffff, 0xb878ff })[variant % 4], .leaf);
            const mid = m.paint(0xffc040, .leaf);
            for ([_][3]i32{ .{ 0, 4, 0 }, .{ 4, 3, 2 }, .{ -3, 3, 3 } }) |f| {
                m.box(.{ f[0], 0, f[2] }, .{ f[0], f[1], f[2] }, stem);
                m.box(.{ f[0] - 1, f[1], f[2] }, .{ f[0] + 1, f[1], f[2] }, c);
                m.box(.{ f[0], f[1], f[2] - 1 }, .{ f[0], f[1], f[2] + 1 }, c);
                m.set(f[0], f[1] + 1, f[2], mid);
            }
        },
    }
}
