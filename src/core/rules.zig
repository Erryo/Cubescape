//! Die komplette Spiellogik, ohne raylib. Das Spiel, der Level-Editor, der Loeser
//! und die Tests benutzen alle dieselbe Funktion `step`.
const std = @import("std");
const lvl = @import("level.zig");
const Level = lvl.Level;
const Cell = lvl.Cell;
const blocks = @import("block.zig");
const Block = blocks.Block;
const Effect = blocks.Effect;
pub const Direction = @import("direction.zig").Direction;

pub const DashDistance = 2;
/// So viele Zuege lang ist die Steuerung nach einem Verwirrungsstein vertauscht.
pub const ConfusionMoves = 5;

/// Seitenreihenfolge: Boden, Norden, Osten, Sueden, Westen, Oben.
pub const Ground = 0;
/// neue Seite i = alte Seite side_table[dir][i]
pub const side_table = std.EnumArray(Direction, [6]u3).init(.{
    .north = .{ 1, 5, 2, 0, 4, 3 },
    .south = .{ 3, 0, 2, 5, 4, 1 },
    .east = .{ 2, 1, 5, 3, 0, 4 },
    .west = .{ 4, 1, 0, 3, 5, 2 },
});

const CellSet = std.StaticBitSet(lvl.MaxCells);

pub const State = struct {
    /// Ecke mit den kleinsten Koordinaten
    pos: Cell,
    /// Ausdehnung in x, y und Hoehe
    dx: u8,
    dy: u8,
    h: u8,
    sides: [6]Effect = @splat(.none),
    /// Weg: schwacher Boden, der schon weggebrochen ist, und eingesammelte Effekte
    used: CellSet = .initEmpty(),
    confused: u8 = 0,
    /// Ein Schalter hat die Bruecken vertauscht
    switched: bool = false,
    moves: u32 = 0,

    pub fn init(level: *const Level) State {
        return .{ .pos = level.spawn, .dx = level.size.w, .dy = level.size.l, .h = level.size.h };
    }

    pub const CellIterator = struct {
        s: *const State,
        i: u8 = 0,
        pub fn next(it: *CellIterator) ?Cell {
            if (it.i >= it.s.dx * it.s.dy) return null;
            defer it.i += 1;
            return .{ .x = it.s.pos.x + it.i % it.s.dx, .y = it.s.pos.y + it.i / it.s.dx };
        }
    };

    pub fn cells(self: *const State) CellIterator {
        return .{ .s = self };
    }

    pub fn occupies(self: *const State, c: Cell) bool {
        return c.x >= self.pos.x and c.y >= self.pos.y and c.x < self.pos.x + self.dx and c.y < self.pos.y + self.dy;
    }

    fn rolled(self: State, dir: Direction) State {
        var s = self;
        switch (dir) {
            .north => s.pos.x -= self.h,
            .south => s.pos.x += self.dx,
            .east => s.pos.y -= self.h,
            .west => s.pos.y += self.dy,
        }
        switch (dir) {
            .north, .south => std.mem.swap(u8, &s.dx, &s.h),
            .east, .west => std.mem.swap(u8, &s.dy, &s.h),
        }
        const table = side_table.get(dir);
        for (0..6) |i| s.sides[i] = self.sides[table[i]];
        return s;
    }
};

pub const Outcome = enum { ok, fell, spiked, won };

pub const Landing = struct {
    outcome: Outcome = .ok,
    picked: Effect = .none,
    armor_broke: bool = false,
    confused: bool = false,
    switched: bool = false,
    checkpoint: ?Cell = null,
};

/// Was bei einem Zug alles passiert ist, in der Reihenfolge der Animation.
pub const Step = struct {
    /// false: eine Wand war im Weg, es ist kein Zug passiert
    moved: bool = false,
    after_roll: State = undefined,
    roll: Landing = .{},
    /// Felder, die der Stein nach dem Kippen noch weiter kam, durch Dash oder Eis
    dash: u8 = 0,
    slid: bool = false,
    after_dash: Landing = .{},

    pub fn outcome(self: Step) Outcome {
        return if (self.dash > 0) self.after_dash.outcome else self.roll.outcome;
    }
};

/// Das Feld nach dem aktuellen Stand: weggebrochener Boden ist leer, eingesammelte Effekte sind normaler Boden.
pub fn blockAt(level: *const Level, state: *const State, c: Cell) Block {
    const i = level.index(c) orelse return .empty;
    const b = level.blocks[i];
    if (b == .bridge_on or b == .bridge_off)
        return if ((b == .bridge_on) != state.switched) .simple else .empty;
    if (!state.used.isSet(i)) return b;
    return switch (b) {
        .weak => .empty,
        .effect => .simple,
        else => b,
    };
}

pub fn isWall(level: *const Level, state: *const State, c: Cell) bool {
    for (level.movers()) |m|
        if (m.kind == .barrier and m.at(state.moves).eql(c)) return true;
    return blockAt(level, state, c) == .wall;
}

pub fn isSolid(level: *const Level, state: *const State, c: Cell) bool {
    for (level.movers()) |m|
        if (m.kind == .platform and m.at(state.moves).eql(c)) return true;
    return blockAt(level, state, c) != .empty;
}

fn hitsWall(level: *const Level, state: *const State) bool {
    var it = state.cells();
    while (it.next()) |c| if (isWall(level, state, c)) return true;
    return false;
}

/// Der Spielstein faellt erst, wenn unter keinem seiner Felder mehr Boden ist.
fn hasGround(level: *const Level, state: *const State) bool {
    var it = state.cells();
    while (it.next()) |c| if (isSolid(level, state, c)) return true;
    return false;
}

fn onIce(level: *const Level, state: *const State) bool {
    var it = state.cells();
    while (it.next()) |c| if (blockAt(level, state, c) != .ice) return false;
    return true;
}

fn leave(level: *const Level, state: *State, old: *const State) void {
    var it = old.cells();
    while (it.next()) |c| {
        const i = level.index(c) orelse continue;
        if (level.blocks[i] == .weak and !state.occupies(c)) state.used.set(i);
    }
}

fn onGoal(level: *const Level, state: *const State) bool {
    if (level.goal_len != @as(usize, state.dx) * state.dy) return false;
    for (level.goals()) |g| if (!state.occupies(g)) return false;
    return true;
}

fn land(level: *const Level, state: *State) Landing {
    var res: Landing = .{};
    if (!hasGround(level, state)) {
        res.outcome = .fell;
        return res;
    }

    var it = state.cells();
    while (it.next()) |c| {
        if (blockAt(level, state, c) != .spikes) continue;
        switch (state.sides[Ground]) {
            .armor => {},
            .armor_once => res.armor_broke = true,
            else => {
                res.outcome = .spiked;
                return res;
            },
        }
    }
    if (res.armor_broke) state.sides[Ground] = .none;

    if (onGoal(level, state)) {
        res.outcome = .won;
        return res;
    }

    it = state.cells();
    while (it.next()) |c| switch (blockAt(level, state, c)) {
        .confusion => {
            state.confused = ConfusionMoves;
            res.confused = true;
        },
        .checkpoint => res.checkpoint = c,
        .button => res.switched = true,
        .effect => |e| {
            state.sides[Ground] = e;
            state.used.set(level.index(c).?);
            res.picked = e;
        },
        else => {},
    };
    // Ein Stein auf zwei Schaltern schaltet trotzdem nur einmal
    if (res.switched) state.switched = !state.switched;
    return res;
}

/// Ein Zug: umkippen, landen und eventuell dashen.
/// `dir` ist die echte Richtung, also schon nach der Verwirrung (siehe `steer`).
pub fn step(level: *const Level, state: *State, dir: Direction) Step {
    var next = state.rolled(dir);
    next.moves += 1;
    next.confused -|= 1;
    if (next.sides[Ground] != .portal and hitsWall(level, &next)) return .{};
    leave(level, &next, state);

    var res: Step = .{ .moved = true };
    res.roll = land(level, &next);
    res.after_roll = next;
    // Ein gerade erst aufgeklebter Dash wirkt noch nicht
    if (res.roll.outcome == .ok) {
        const d = dir.delta();
        const before = next;
        var left: u8 = if (next.sides[Ground] == .dash and res.roll.picked == .none) DashDistance else 0;
        while (true) {
            if (left == 0) {
                if (!onIce(level, &next)) break;
                res.slid = true;
            } else left -= 1;
            var target = next;
            target.pos.x += d[0];
            target.pos.y += d[1];
            if (hitsWall(level, &target)) break;
            next.pos = target.pos;
            res.dash += 1;
        }
        if (res.dash > 0) {
            leave(level, &next, &before);
            res.after_dash = land(level, &next);
        }
    }
    state.* = next;
    return res;
}

/// Macht aus der gedrueckten Richtung die echte: verwirrt heisst rechts wird links, vorne wird hinten.
pub fn steer(state: *const State, input: Direction) Direction {
    return if (state.confused > 0) input.inv() else input;
}

// ---------------------------------------------------------------- Tests

const testing = std.testing;

/// Zeichnet ein Testlevel: Zeilen sind y, Spalten sind x.
fn sketch(rows: []const []const u8, size: lvl.Size) Level {
    var level: Level = .{ .width = @intCast(rows[0].len), .length = @intCast(rows.len), .size = size };
    for (rows, 0..) |row, y| for (row, 0..) |ch, x| {
        const c: Cell = .{ .x = @intCast(x), .y = @intCast(y) };
        level.set(c, switch (ch) {
            '.' => .empty,
            'W' => .wall,
            'x' => .spikes,
            '~' => .weak,
            '?' => .confusion,
            'C' => .checkpoint,
            'I' => .ice,
            'B' => .button,
            '1' => .bridge_on,
            '0' => .bridge_off,
            'D' => .{ .effect = .dash },
            'P' => .{ .effect = .portal },
            'A' => .{ .effect = .armor },
            'a' => .{ .effect = .armor_once },
            else => .simple,
        });
        if (ch == 'S') level.spawn = c;
        if (ch == 'G') level.addGoal(c) catch unreachable;
    };
    return level;
}

fn play(level: *const Level, state: *State, dirs: []const Direction) Step {
    var last: Step = .{};
    for (dirs) |d| last = step(level, state, d);
    return last;
}

test "umkippen: stehend, liegend, stehend" {
    const level = sketch(&.{"S######G"}, .{});
    var s = State.init(&level);
    _ = step(&level, &s, .south);
    try testing.expectEqual(Cell{ .x = 1, .y = 0 }, s.pos);
    try testing.expectEqual([3]u8{ 2, 1, 1 }, [3]u8{ s.dx, s.dy, s.h });
    _ = step(&level, &s, .south);
    try testing.expectEqual(Cell{ .x = 3, .y = 0 }, s.pos);
    try testing.expectEqual(@as(u8, 2), s.h);
    _ = play(&level, &s, &.{ .north, .north });
    try testing.expectEqual(Cell{ .x = 0, .y = 0 }, s.pos);
    try testing.expectEqual(@as(u32, 4), s.moves);
}

test "Seiten sind nach hin und zurueck wieder gleich" {
    const level = sketch(&.{ "####", "####", "####", "###G" }, .{});
    for (std.enums.values(Direction)) |d| {
        var s = State.init(&level);
        s.pos = .{ .x = 1, .y = 1 };
        s.sides = .{ .dash, .portal, .armor, .armor_once, .none, .none };
        const before = s.sides;
        try testing.expect(!std.meta.eql(before, s.rolled(d).sides));
        try testing.expectEqual(before, s.rolled(d).rolled(d.inv()).sides);
    }
}

test "liegend ueber einem Loch haelt, stehend faellt man" {
    const level = sketch(&.{"S#.#G"}, .{});
    var s = State.init(&level);
    try testing.expectEqual(Outcome.ok, step(&level, &s, .south).outcome());
    const single = sketch(&.{"S.#G"}, .{ .h = 1 });
    s = State.init(&single);
    try testing.expectEqual(Outcome.fell, step(&single, &s, .south).outcome());
}

test "Wand blockiert und kostet keinen Zug" {
    const level = sketch(&.{"S#W#G"}, .{});
    var s = State.init(&level);
    try testing.expect(!step(&level, &s, .south).moved);
    try testing.expectEqual(@as(u32, 0), s.moves);
}

test "Ziel muss genau bedeckt sein" {
    const level = sketch(&.{"S##G##"}, .{});
    var s = State.init(&level);
    try testing.expectEqual(Outcome.ok, step(&level, &s, .south).outcome());
    try testing.expectEqual(Outcome.won, step(&level, &s, .south).outcome());
    const lying = sketch(&.{"SGG"}, .{});
    s = State.init(&lying);
    try testing.expectEqual(Outcome.won, step(&lying, &s, .south).outcome());
}

test "Spikes: ohne Ruestung tot, einmalige zerbricht, permanente bleibt" {
    const bare = sketch(&.{"SxG"}, .{ .h = 1 });
    var s = State.init(&bare);
    try testing.expectEqual(Outcome.spiked, step(&bare, &s, .south).outcome());

    // Der Wuerfel braucht vier Zuege, bis die beklebte Seite wieder unten ist
    const once = sketch(&.{"Sa###x###xG"}, .{ .h = 1 });
    s = State.init(&once);
    const hit = play(&once, &s, &.{ .south, .south, .south, .south, .south });
    try testing.expect(hit.roll.armor_broke);
    try testing.expectEqual(Effect.none, s.sides[Ground]);
    try testing.expectEqual(Outcome.spiked, play(&once, &s, &.{ .south, .south, .south, .south }).outcome());

    const perm = sketch(&.{"SA###x###xG"}, .{ .h = 1 });
    s = State.init(&perm);
    try testing.expectEqual(Outcome.won, play(&perm, &s, &(@as([10]Direction, @splat(.south)))).outcome());
}

test "Dash springt nach dem Umkippen zwei Felder weiter" {
    const level = sketch(&.{"SD####.#G"}, .{ .h = 1 });
    var s = State.init(&level);
    const pick = step(&level, &s, .south);
    try testing.expectEqual(Effect.dash, pick.roll.picked);
    try testing.expectEqual(@as(u8, 0), pick.dash);
    const dash = play(&level, &s, &.{ .south, .south, .south, .south });
    try testing.expectEqual(@as(u8, 2), dash.dash);
    try testing.expectEqual(Cell{ .x = 7, .y = 0 }, s.pos);
    try testing.expectEqual(Outcome.ok, dash.outcome());
}

test "Dash stoppt vor der Wand" {
    const level = sketch(&.{"SD#####W#G"}, .{ .h = 1 });
    var s = State.init(&level);
    try testing.expectEqual(@as(u8, 1), play(&level, &s, &.{ .south, .south, .south, .south, .south }).dash);
    try testing.expectEqual(Cell{ .x = 6, .y = 0 }, s.pos);
}

test "Portal kippt in die Wand, andere Seiten nicht" {
    const level = sketch(&.{"SP###W#G"}, .{ .h = 1 });
    var s = State.init(&level);
    try testing.expectEqual(Outcome.won, play(&level, &s, &.{ .south, .south, .south, .south, .south, .south, .south }).outcome());
    const wrong = sketch(&.{"SP##W#G"}, .{ .h = 1 });
    s = State.init(&wrong);
    try testing.expect(!play(&wrong, &s, &.{ .south, .south, .south, .south }).moved);
}

test "schwacher Boden bricht nach dem Verlassen weg" {
    const level = sketch(&.{"S~#G"}, .{ .h = 1 });
    var s = State.init(&level);
    _ = step(&level, &s, .south);
    try testing.expect(isSolid(&level, &s, .{ .x = 1, .y = 0 }));
    _ = step(&level, &s, .south);
    try testing.expect(!isSolid(&level, &s, .{ .x = 1, .y = 0 }));
    try testing.expectEqual(Outcome.fell, step(&level, &s, .north).outcome());
}

test "Verwirrung dreht die Steuerung fuer ein paar Zuege um" {
    const level = sketch(&.{"S?########G"}, .{ .h = 1 });
    var s = State.init(&level);
    try testing.expectEqual(Direction.south, steer(&s, .south));
    _ = step(&level, &s, .south);
    try testing.expectEqual(Direction.north, steer(&s, .south));
    try testing.expectEqual(Direction.east, steer(&s, .west));
    for (0..ConfusionMoves) |_| _ = step(&level, &s, .south);
    try testing.expectEqual(Direction.south, steer(&s, .south));
}

test "Plattform traegt und Barriere blockiert je nach Zug" {
    var level = sketch(&.{ "S..#G", "....." }, .{ .h = 1 });
    // Startet in Zeile 1 und ist nach einem Zug in Zeile 0
    try level.addMover(.{ .kind = .platform, .start = .{ .x = 1, .y = 1 }, .dir = .east, .len = 1 });
    var s = State.init(&level);
    try testing.expectEqual(Outcome.ok, step(&level, &s, .south).outcome());

    var blocked = sketch(&.{"S###G"}, .{ .h = 1 });
    try blocked.addMover(.{ .kind = .barrier, .start = .{ .x = 2, .y = 0 }, .dir = .north, .len = 1 });
    s = State.init(&blocked);
    try testing.expect(!step(&blocked, &s, .south).moved);
}

test "Eis: rutscht bis zum naechsten Boden und haelt an Waenden" {
    const level = sketch(&.{"S..III#G"}, .{ .h = 3 });
    var s = State.init(&level);
    s.pos.x = 0;
    var r = step(&level, &s, .south);
    // Liegt auf 1..3, nur das letzte Feld ist Eis
    try testing.expectEqual(@as(u8, 0), r.dash);
    r = step(&level, &s, .south);
    // Steht auf 4 und rutscht bis 6
    try testing.expectEqual(@as(u8, 2), r.dash);
    try testing.expect(r.slid);
    try testing.expectEqual(@as(i16, 6), s.pos.x);

    const wall = sketch(&.{"S#IIW..G"}, .{ .h = 1 });
    s = State.init(&wall);
    _ = step(&wall, &s, .south);
    _ = step(&wall, &s, .south);
    try testing.expectEqual(@as(i16, 3), s.pos.x);
    r = step(&wall, &s, .south);
    try testing.expect(!r.moved);

    const hole = sketch(&.{"SI.#G"}, .{ .h = 1 });
    s = State.init(&hole);
    try testing.expectEqual(Outcome.fell, step(&hole, &s, .south).outcome());
}

test "Schalter: Bruecken wechseln bei jedem Betreten" {
    const level = sketch(&.{"SB0#G", ".1..."}, .{ .h = 1 });
    var s = State.init(&level);
    try testing.expect(!isSolid(&level, &s, .{ .x = 2, .y = 0 }));
    const r = step(&level, &s, .south);
    try testing.expect(r.roll.switched);
    try testing.expect(isSolid(&level, &s, .{ .x = 2, .y = 0 }));
    try testing.expect(!isSolid(&level, &s, .{ .x = 1, .y = 1 }));
    _ = step(&level, &s, .north);
    _ = step(&level, &s, .south);
    try testing.expect(!isSolid(&level, &s, .{ .x = 2, .y = 0 }));
}
