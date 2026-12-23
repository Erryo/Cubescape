//! Breitensuche ueber alle Spielzustaende. Findet die kuerzeste Loesung,
//! prueft damit alle Level in den Tests und im Level-Editor.
const std = @import("std");
const lvl = @import("level.zig");
const Level = lvl.Level;
const rules = @import("rules.zig");
const State = rules.State;
const Direction = rules.Direction;

/// Nur das, was fuer die Zukunft eines Zustands zaehlt.
const Key = struct {
    pos: lvl.Cell,
    dx: u8,
    dy: u8,
    h: u8,
    sides: [6]u8,
    /// Bit i = i-tes schwaches Feld bzw. i-ter Effekt schon benutzt
    used: u64,
    switched: bool,
    phase: u16,
};

const Node = struct { key: Key, parent: u32, dir: Direction };

pub const Solution = struct {
    moves: []Direction,
    /// Anzahl untersuchter Zustaende, grobes Mass fuer die Schwierigkeit
    states: usize,
};

pub const Error = error{ TooComplex, OutOfMemory };

pub const Solver = struct {
    gpa: std.mem.Allocator,
    nodes: std.ArrayList(Node) = .empty,
    seen: std.AutoHashMapUnmanaged(Key, void) = .empty,

    pub fn deinit(self: *Solver) void {
        self.nodes.deinit(self.gpa);
        self.seen.deinit(self.gpa);
    }

    /// null = nicht loesbar. Der Aufrufer gibt `moves` mit seinem Allocator frei.
    pub fn solve(self: *Solver, level: *const Level, limit: usize) Error!?Solution {
        return self.solveFrom(level, &State.init(level), limit);
    }

    /// Wie solve, aber von einem beliebigen Stand aus. Damit gibt das Spiel Tipps.
    pub fn solveFrom(self: *Solver, level: *const Level, start: *const State, limit: usize) Error!?Solution {
        self.nodes.clearRetainingCapacity();
        self.seen.clearRetainingCapacity();

        var tiles: [64]u16 = undefined;
        var tile_len: usize = 0;
        for (level.blocks, 0..) |b, i| {
            if (b != .weak and b != .effect) continue;
            if (tile_len == tiles.len) return Error.TooComplex;
            tiles[tile_len] = @intCast(i);
            tile_len += 1;
        }
        var period: u32 = 1;
        for (level.movers()) |m| {
            const p = @as(u32, m.len) * 2;
            period = period / std.math.gcd(period, p) * p;
        }

        try self.push(encode(start, tiles[0..tile_len], period), 0, .north);
        var head: u32 = 0;
        while (head < self.nodes.items.len) : (head += 1) {
            if (self.nodes.items.len > limit) return Error.TooComplex;
            const state = decode(self.nodes.items[head].key, tiles[0..tile_len]);
            for (std.enums.values(Direction)) |dir| {
                var next = state;
                const s = rules.step(level, &next, dir);
                if (!s.moved) continue;
                switch (s.outcome()) {
                    .fell, .spiked => continue,
                    .ok => try self.push(encode(&next, tiles[0..tile_len], period), head, dir),
                    .won => return .{ .moves = try self.path(head, dir), .states = self.nodes.items.len },
                }
            }
        }
        return null;
    }

    fn push(self: *Solver, key: Key, parent: u32, dir: Direction) Error!void {
        const entry = try self.seen.getOrPut(self.gpa, key);
        if (entry.found_existing) return;
        try self.nodes.append(self.gpa, .{ .key = key, .parent = parent, .dir = dir });
    }

    fn path(self: *Solver, last: u32, dir: Direction) Error![]Direction {
        var out: std.ArrayList(Direction) = .empty;
        errdefer out.deinit(self.gpa);
        try out.append(self.gpa, dir);
        var i = last;
        while (i != 0) : (i = self.nodes.items[i].parent) try out.append(self.gpa, self.nodes.items[i].dir);
        std.mem.reverse(Direction, out.items);
        return out.toOwnedSlice(self.gpa);
    }

    fn encode(s: *const State, tiles: []const u16, period: u32) Key {
        var used: u64 = 0;
        for (tiles, 0..) |t, i| {
            if (s.used.isSet(t)) used |= @as(u64, 1) << @intCast(i);
        }
        var sides: [6]u8 = undefined;
        for (s.sides, &sides) |e, *o| o.* = @intFromEnum(e);
        return .{ .pos = s.pos, .dx = s.dx, .dy = s.dy, .h = s.h, .sides = sides, .used = used, .switched = s.switched, .phase = @intCast(s.moves % period) };
    }

    fn decode(k: Key, tiles: []const u16) State {
        var s: State = .{ .pos = k.pos, .dx = k.dx, .dy = k.dy, .h = k.h, .switched = k.switched, .moves = k.phase };
        for (k.sides, &s.sides) |e, *o| o.* = @enumFromInt(e);
        for (tiles, 0..) |t, i| {
            if (k.used >> @intCast(i) & 1 == 1) s.used.set(t);
        }
        return s;
    }
};

test "findet die kuerzeste Loesung" {
    const gpa = std.testing.allocator;
    var solver: Solver = .{ .gpa = gpa };
    defer solver.deinit();
    var level: Level = .{ .width = 7, .length = 1 };
    for (0..7) |x| level.set(.{ .x = @intCast(x), .y = 0 }, .simple);
    try level.addGoal(.{ .x = 6, .y = 0 });
    const s = (try solver.solve(&level, 1000)).?;
    defer gpa.free(s.moves);
    try std.testing.expectEqualSlices(Direction, &.{ .south, .south, .south, .south }, s.moves);

    level.set(.{ .x = 6, .y = 0 }, .empty);
    level.set(.{ .x = 5, .y = 0 }, .empty);
    level.set(.{ .x = 4, .y = 0 }, .empty);
    try std.testing.expectEqual(null, try solver.solve(&level, 1000));
}
