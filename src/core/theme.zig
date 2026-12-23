const rl = @import("raylib");

fn hex(comptime v: u24) rl.Color {
    return .{ .r = v >> 16, .g = v >> 8 & 0xff, .b = v & 0xff, .a = 255 };
}

pub const Look = enum { studio, meadow, canyon, lagoon, night, frost, core };

/// Farben, Licht und Landschaft einer Welt.
pub const Theme = struct {
    look: Look,
    sky_top: rl.Color,
    /// Farbe am Horizont, dorthin verschwindet alles im Nebel
    sky_mid: rl.Color,
    sky_bottom: rl.Color,
    /// Oberseite und Unterbau der Spielfelder
    ground: rl.Color,
    side: rl.Color,
    wall: rl.Color,
    outline: rl.Color,
    /// Text und Knoepfe
    ink: rl.Color,
    panel: rl.Color,
    sun: rl.Color,
    sun_power: f32 = 0.75,
    amb_up: rl.Color,
    amb_down: rl.Color,
    water_deep: rl.Color = .black,
    water_shore: rl.Color = .black,
    water_glow: f32 = 0,
    stars: f32 = 0,
    aurora: f32 = 0,
    disc: f32 = 1,
    /// So hell leuchtet der Spielstein seine Umgebung an
    lamp: f32 = 0,
    bloom: f32 = 0.9,
};

/// Der urspruengliche Look: weiss, graue Steine, blaue Kanten. Jetzt der Zeichentisch im Editor.
pub const paper: Theme = .{
    .look = .studio,
    .sky_top = hex(0xffffff),
    .sky_mid = hex(0xf6f9ff),
    .sky_bottom = hex(0xdfe9f7),
    .ground = hex(0x4a4e58),
    .side = hex(0x3d4048),
    .wall = hex(0xf4f6fa),
    .outline = hex(0x4c80cc),
    .ink = hex(0x1b1e26),
    .panel = hex(0xffffff),
    .sun = hex(0xffffff),
    .sun_power = 0.5,
    .amb_up = hex(0xb0b4be),
    .amb_down = hex(0x70747e),
    .disc = 0,
    .bloom = 0.35,
};
/// Welt 1: Morgen auf der Wiese
pub const meadow: Theme = .{
    .look = .meadow,
    .sky_top = hex(0x4fa8ec),
    .sky_mid = hex(0xbfe4f8),
    .sky_bottom = hex(0x9fd6ea),
    .ground = hex(0xe9dcc0),
    .side = hex(0xb49a7c),
    .wall = hex(0xe58f5a),
    .outline = hex(0x3d4a78),
    .ink = hex(0x1d2b4a),
    .panel = hex(0xfffdf6),
    .sun = hex(0xfff0cc),
    .sun_power = 0.72,
    .amb_up = hex(0x9fb2cc),
    .amb_down = hex(0x6f7a78),
    .water_deep = hex(0x2f8fc4),
    .water_shore = hex(0x7fdcdc),
    .disc = 0.6,
};
/// Welt 2: Schlucht am Abend
pub const canyon: Theme = .{
    .look = .canyon,
    .sky_top = hex(0x6a4a9c),
    .sky_mid = hex(0xffb27a),
    .sky_bottom = hex(0xe8785a),
    .ground = hex(0xffdca8),
    .side = hex(0xc06a48),
    .wall = hex(0x8d4a6b),
    .outline = hex(0x5a2446),
    .ink = hex(0x44203c),
    .panel = hex(0xfff6ea),
    .sun = hex(0xffc890),
    .sun_power = 0.85,
    .amb_up = hex(0xa888a4),
    .amb_down = hex(0x84586c),
    .water_deep = hex(0x1f8a94),
    .water_shore = hex(0x6fd8c0),
    .disc = 1.3,
};
/// Welt 3: Lagune
pub const lagoon: Theme = .{
    .look = .lagoon,
    .sky_top = hex(0x2f8fe0),
    .sky_mid = hex(0xbdeef8),
    .sky_bottom = hex(0x5fd0dc),
    .ground = hex(0xf2e2c4),
    .side = hex(0xd0a878),
    .wall = hex(0x2f7f8c),
    .outline = hex(0x145066),
    .ink = hex(0x0c3c50),
    .panel = hex(0xfafffc),
    .sun = hex(0xfff6dc),
    .sun_power = 0.75,
    .amb_up = hex(0x9cc4cc),
    .amb_down = hex(0x6c98a0),
    .water_deep = hex(0x1aa0bc),
    .water_shore = hex(0x7af0dc),
};
/// Welt 4: Nacht im Pilzwald
pub const night: Theme = .{
    .look = .night,
    .sky_top = hex(0x0a0d26),
    .sky_mid = hex(0x3a3f86),
    .sky_bottom = hex(0x141a44),
    .ground = hex(0xb4bcff),
    .side = hex(0x474c8c),
    .wall = hex(0xd8dcff),
    .outline = hex(0x0e1030),
    .ink = hex(0xf2f4ff),
    .panel = hex(0x232850),
    .sun = hex(0x9fb4ff),
    .sun_power = 0.50,
    .amb_up = hex(0x5a62a4),
    .amb_down = hex(0x383a70),
    .water_deep = hex(0x10205c),
    .water_shore = hex(0x2f7fc4),
    .stars = 1,
    .disc = 0.8,
    .lamp = 0.75,
    .bloom = 1.3,
};
/// Welt 5: Eis und Polarlicht
pub const frost: Theme = .{
    .look = .frost,
    .sky_top = hex(0x1a2a66),
    .sky_mid = hex(0xb8c4f0),
    .sky_bottom = hex(0x7f9ad8),
    .ground = hex(0xd0d6ea),
    .side = hex(0x7a90c0),
    .wall = hex(0x5b6fae),
    .outline = hex(0x2c3a78),
    .ink = hex(0x1c2858),
    .panel = hex(0xf8fbff),
    .sun = hex(0xffe0e4),
    .sun_power = 0.62,
    .amb_up = hex(0x9cacdc),
    .amb_down = hex(0x6c78b4),
    .water_deep = hex(0x2a5cae),
    .water_shore = hex(0x9fe4f8),
    .stars = 0.6,
    .aurora = 0.9,
    .lamp = 0.25,
};
/// Welt 6: im Vulkan, zwischen den Maschinen
pub const core: Theme = .{
    .look = .core,
    .sky_top = hex(0x1a0a18),
    .sky_mid = hex(0x7a2a2c),
    .sky_bottom = hex(0x3a1020),
    .ground = hex(0xb8a8ac),
    .side = hex(0x5c4a56),
    .wall = hex(0xe0b060),
    .outline = hex(0x180a14),
    .ink = hex(0xfff2e6),
    .panel = hex(0x3a2030),
    .sun = hex(0xffc4a0),
    .sun_power = 0.55,
    .amb_up = hex(0x86707e),
    .amb_down = hex(0xa04834),
    .water_deep = hex(0xd83810),
    .water_shore = hex(0xffc840),
    .water_glow = 0.85,
    .disc = 0.3,
    .lamp = 0.45,
    .bloom = 1.25,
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
pub const ice = hex(0x8fe0ff);
pub const switched = hex(0xff7a2f);
pub const bridge = hex(0xffa85c);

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
