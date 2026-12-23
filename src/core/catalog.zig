//! Alle Level, gruppiert in Ebenen. Zur naechsten Ebene kommt man nur mit genug Kronen.
const std = @import("std");
const rl = @import("raylib");
const platform = @import("platform.zig");
const Level = @import("level.zig").Level;
const Theme = @import("theme.zig").Theme;
const themes = @import("theme.zig");

pub const PerStage = 6;
pub const Count = stages.len * PerStage;

pub const Stage = struct {
    name: [:0]const u8,
    /// Was hier neu ist
    about: [:0]const u8,
    needs: u32,
    theme: *const Theme,
};
pub const stages = [_]Stage{
    .{ .name = "Morgenwiese", .about = "Kippen lernen", .needs = 0, .theme = &themes.meadow },
    .{ .name = "Rote Schlucht", .about = "Seiten kleben", .needs = 8, .theme = &themes.canyon },
    .{ .name = "Lagune", .about = "Umwege finden", .needs = 20, .theme = &themes.lagoon },
    .{ .name = "Pilznacht", .about = "Für Meister", .needs = 34, .theme = &themes.night },
    .{ .name = "Nordlicht", .about = "Auf Eis rutschen", .needs = 44, .theme = &themes.frost },
    .{ .name = "Weltkern", .about = "Schalter und Brücken", .needs = 56, .theme = &themes.core },
};

pub var levels: [Count]Level = undefined;

/// "1-1" bis "6-6"
pub fn id(i: usize) [3]u8 {
    return .{ @intCast('1' + i / PerStage), '-', @intCast('1' + i % PerStage) };
}

pub fn loadAll() !void {
    for (&levels, 0..) |*level, i| {
        var path: [32]u8 = undefined;
        const p = try std.fmt.bufPrintZ(&path, "assets/levels/{s}.txt", .{id(i)});
        const text = platform.loadText(p) orelse return error.LevelMissing;
        defer rl.unloadFileText(text);
        level.* = Level.parse(text) catch |err| {
            std.log.err("{s}: {}", .{ p, err });
            return err;
        };
    }
}
