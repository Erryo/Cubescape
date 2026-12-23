const rl = @import("raylib");

fn hex(comptime v: u24) rl.Color {
    return .{ .r = v >> 16, .g = v >> 8 & 0xff, .b = v & 0xff, .a = 255 };
}

/// Farben einer Ebene.
pub const Theme = struct {
    sky_top: rl.Color,
    sky_bottom: rl.Color,
    ground: rl.Color,
    wall: rl.Color,
    outline: rl.Color,
    /// Text und Knoepfe
    ink: rl.Color,
    panel: rl.Color,
};

/// Der urspruengliche Look: weiss, graue Steine, blaue Kanten.
pub const paper: Theme = .{
    .sky_top = hex(0xffffff),
    .sky_bottom = hex(0xdfe9f7),
    .ground = hex(0x3d4048),
    .wall = hex(0xf4f6fa),
    .outline = hex(0x4c80cc),
    .ink = hex(0x1b1e26),
    .panel = hex(0xffffff),
};
pub const plum: Theme = .{
    .sky_top = hex(0xfff6f1),
    .sky_bottom = hex(0xffd3c9),
    .ground = hex(0x51305e),
    .wall = hex(0xffeade),
    .outline = hex(0xe0567f),
    .ink = hex(0x35173f),
    .panel = hex(0xfffaf7),
};
pub const pine: Theme = .{
    .sky_top = hex(0xf3fbdf),
    .sky_bottom = hex(0xb9e6cf),
    .ground = hex(0x1d5457),
    .wall = hex(0xf6ffe6),
    .outline = hex(0x1a9c86),
    .ink = hex(0x0d3436),
    .panel = hex(0xfbfff2),
};
pub const night: Theme = .{
    .sky_top = hex(0x11152b),
    .sky_bottom = hex(0x33306b),
    .ground = hex(0x5e69a8),
    .wall = hex(0xe9ecff),
    .outline = hex(0xa9c4ff),
    .ink = hex(0xf2f4ff),
    .panel = hex(0x232850),
};

pub const dash = hex(0xff9d1c);
pub const portal = hex(0x8a3ffc);
pub const armor = hex(0x0a9cf5);
pub const armor_once = hex(0x6f8fae);
pub const danger = hex(0xff384a);
pub const goal = hex(0x16c95f);
pub const checkpoint = hex(0x12b5b0);
pub const confusion = hex(0xf02fc2);
pub const weak = hex(0xd9b48c);
pub const gold = hex(0xffc230);
pub const mover = hex(0x3f6fe0);

/// Seiten des Spielsteins aus player_texture.png: Boden, Norden, Osten, Sueden, Westen, Oben
pub const sides = [6]rl.Color{ hex(0xdfffff), hex(0xff384a), hex(0xffcc47), hex(0x4f3dff), hex(0x2eff69), hex(0xff00d8) };

pub fn mix(a: rl.Color, b: rl.Color, t: f32) rl.Color {
    return .{ .r = lerp(a.r, b.r, t), .g = lerp(a.g, b.g, t), .b = lerp(a.b, b.b, t), .a = lerp(a.a, b.a, t) };
}

fn lerp(a: u8, b: u8, t: f32) u8 {
    const x: f32 = @floatFromInt(a);
    const y: f32 = @floatFromInt(b);
    return @intFromFloat(@round(x + (y - x) * @min(1, @max(0, t))));
}

pub fn alpha(c: rl.Color, a: f32) rl.Color {
    var out = c;
    out.a = @intFromFloat(255 * @min(1, @max(0, a)));
    return out;
}
