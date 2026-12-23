//! Aussehen des Spielsteins. Neue Steine gibt es fuer Kronen.
const rl = @import("raylib");

pub const Skin = struct {
    name: [:0]const u8,
    /// So viele Kronen braucht man
    needs: u32,
    body: rl.Color,
    trim: rl.Color,
    trim_glow: f32 = 0,
    body_glow: f32 = 0,
    /// Staerke der Steinstruktur
    grain: f32 = 0.6,
};

pub const all = [_]Skin{
    .{ .name = "Obsidian", .needs = 0, .body = rgb(0x23263a), .trim = rgb(0x4a5074) },
    .{ .name = "Eichenholz", .needs = 6, .body = rgb(0x8a5432), .trim = rgb(0xd09a5c), .grain = 1.6 },
    .{ .name = "Marmor", .needs = 14, .body = rgb(0xe8e4e0), .trim = rgb(0xc8a45c), .grain = 1.2 },
    .{ .name = "Gletscher", .needs = 26, .body = rgb(0x5cbcec), .trim = rgb(0xe4faff), .trim_glow = 0.35, .body_glow = 0.25, .grain = 0.8 },
    .{ .name = "Glut", .needs = 42, .body = rgb(0x2c1a1c), .trim = rgb(0xff7a24), .trim_glow = 1, .grain = 1.4 },
    .{ .name = "Polarlicht", .needs = 60, .body = rgb(0x1c1440), .trim = rgb(0x4cf0c0), .trim_glow = 0.9, .body_glow = 0.1 },
    .{ .name = "Pures Gold", .needs = 80, .body = rgb(0xf0b030), .trim = rgb(0xfff0a0), .trim_glow = 0.4, .body_glow = 0.15, .grain = 0.5 },
};

fn rgb(comptime v: u24) rl.Color {
    return .{ .r = v >> 16, .g = v >> 8 & 0xff, .b = v & 0xff, .a = 255 };
}
