const std = @import("std");
const platform = @import("platform.zig");
const catalog = @import("catalog.zig");

const Key = "progress";

/// Beste Zugzahl pro Level. Die Kronen werden daraus berechnet.
pub const Progress = struct {
    best: [catalog.Count]u16 = @splat(0),
    sound: bool = true,
    music: bool = true,
    skin: usize = 0,

    pub fn load() Progress {
        var p: Progress = .{};
        var buf: [1024]u8 = undefined;
        const text = platform.load(Key, &buf) orelse return p;
        var lines = std.mem.tokenizeScalar(u8, text, '\n');
        while (lines.next()) |line| {
            var it = std.mem.splitScalar(u8, line, '=');
            const name = it.next().?;
            const value = std.fmt.parseInt(u16, it.next() orelse continue, 10) catch continue;
            if (std.mem.eql(u8, name, "sound")) p.sound = value != 0;
            if (std.mem.eql(u8, name, "music")) p.music = value != 0;
            if (std.mem.eql(u8, name, "skin")) p.skin = value;
            for (0..catalog.Count) |i| {
                if (std.mem.eql(u8, name, &catalog.id(i))) p.best[i] = value;
            }
        }
        return p;
    }

    pub fn save(self: *const Progress) void {
        var buf: [1024]u8 = undefined;
        var w: std.Io.Writer = .fixed(&buf);
        w.print("sound={d}\nmusic={d}\nskin={d}\n", .{ @intFromBool(self.sound), @intFromBool(self.music), self.skin }) catch return;
        for (self.best, 0..) |b, i| {
            if (b > 0) w.print("{s}={d}\n", .{ catalog.id(i), b }) catch return;
        }
        platform.save(Key, w.buffered());
    }

    /// true, wenn es ein neuer Rekord ist
    pub fn record(self: *Progress, level: usize, moves: u32) bool {
        const m: u16 = @intCast(@min(moves, std.math.maxInt(u16)));
        if (self.best[level] != 0 and self.best[level] <= m) return false;
        self.best[level] = m;
        self.save();
        return true;
    }

    pub fn crowns(self: *const Progress, level: usize) u8 {
        if (self.best[level] == 0) return 0;
        return catalog.levels[level].crowns(self.best[level]);
    }

    pub fn total(self: *const Progress) u32 {
        var n: u32 = 0;
        for (0..catalog.Count) |i| n += self.crowns(i);
        return n;
    }

    pub fn unlocked(self: *const Progress, stage: usize) bool {
        return self.total() >= catalog.stages[stage].needs;
    }
};
