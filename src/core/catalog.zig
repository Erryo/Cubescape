//! Alle Level, gruppiert in Ebenen. Zur naechsten Ebene kommt man nur mit genug Kronen.
const std = @import("std");
const rl = @import("raylib");
const platform = @import("platform.zig");
const Level = @import("level.zig").Level;
const Theme = @import("theme.zig").Theme;
const themes = @import("theme.zig");

pub const PerStage = 6;
pub const Count = stages.len * PerStage;

pub const Stage = struct { name: [:0]const u8, needs: u32, theme: *const Theme };
pub const stages = [_]Stage{
    .{ .name = "Kippen", .needs = 0, .theme = &themes.paper },
    .{ .name = "Kleben", .needs = 8, .theme = &themes.plum },
    .{ .name = "Umwege", .needs = 20, .theme = &themes.pine },
    .{ .name = "Meister", .needs = 34, .theme = &themes.night },
};

pub var levels: [Count]Level = undefined;

/// "1-1" bis "4-6"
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
