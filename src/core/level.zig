const std = @import("std");
const Block = @import("block.zig").Block;
const Direction = @import("direction.zig").Direction;

pub const MaxSide = 24;
pub const MaxCells = MaxSide * MaxSide;
pub const MaxMovers = 6;
pub const MaxGoal = 6;

pub const Cell = struct {
    x: i16,
    y: i16,
    pub fn eql(a: Cell, b: Cell) bool {
        return a.x == b.x and a.y == b.y;
    }
};

/// Groesse des Spielsteins: Ausdehnung in x, in y und Hoehe.
pub const Size = struct { w: u8 = 1, l: u8 = 1, h: u8 = 2 };

/// Beweglicher Stein. Pendelt mit jedem Zug ein Feld weiter.
pub const Mover = struct {
    pub const Kind = enum { platform, barrier };
    kind: Kind,
    start: Cell,
    dir: Direction,
    len: u8,

    pub fn offset(self: Mover, moves: u32) u8 {
        const period = @as(u32, self.len) * 2;
        if (period == 0) return 0;
        const t = moves % period;
        return @intCast(if (t <= self.len) t else period - t);
    }

    pub fn at(self: Mover, moves: u32) Cell {
        const d = self.dir.delta();
        const o: i16 = self.offset(moves);
        return .{ .x = self.start.x + d[0] * o, .y = self.start.y + d[1] * o };
    }
};

pub const LevelError = error{ BadFormat, TooLarge, UnknownBlock, OutOfBounds };

/// Leveldaten im Format aus `new_world_format.txt`:
///
///     Name
///     width;length
///     w*l*h
///     [hint]         optionaler Hinweis
///     [route]        unsere Route; bis zu wie vielen Zuegen gibt es 2 Kronen
///     [spawnpoint]
///     [endpoint]     alle Felder muessen gleichzeitig bedeckt sein
///     [blocks]       x;y;type;specific data
///
/// Felder, die nicht vorkommen, sind Loecher. Es wird nichts auf dem Heap gespeichert,
/// deshalb gibt es auch kein deinit und kein Use-after-free beim Szenenwechsel.
pub const Level = struct {
    name_buf: [40]u8 = undefined,
    name_len: u8 = 0,
    hint_buf: [160]u8 = undefined,
    hint_len: u8 = 0,
    width: u8 = 10,
    length: u8 = 10,
    size: Size = .{},
    spawn: Cell = .{ .x = 0, .y = 0 },
    goal_buf: [MaxGoal]Cell = undefined,
    goal_len: u8 = 0,
    /// Unsere Route in Zuegen. 0 = nicht festgelegt.
    route: u16 = 0,
    two_crowns: u16 = 0,
    blocks: [MaxCells]Block = @splat(.empty),
    mover_buf: [MaxMovers]Mover = undefined,
    mover_len: u8 = 0,

    pub fn name(self: *const Level) []const u8 {
        return self.name_buf[0..self.name_len];
    }

    pub fn setName(self: *Level, text: []const u8) void {
        self.name_len = copyText(&self.name_buf, text);
    }

    /// Kurzer Hinweis, der im Level eingeblendet wird.
    pub fn hint(self: *const Level) []const u8 {
        return self.hint_buf[0..self.hint_len];
    }

    pub fn setHint(self: *Level, text: []const u8) void {
        self.hint_len = copyText(&self.hint_buf, text);
    }

    fn copyText(buf: []u8, text: []const u8) u8 {
        var n = @min(text.len, buf.len);
        // Nicht mitten in einem Umlaut abschneiden
        while (n > 0 and n < text.len and text[n] & 0xC0 == 0x80) n -= 1;
        @memcpy(buf[0..n], text[0..n]);
        return @intCast(n);
    }

    pub fn goals(self: *const Level) []const Cell {
        return self.goal_buf[0..self.goal_len];
    }

    pub fn movers(self: *const Level) []const Mover {
        return self.mover_buf[0..self.mover_len];
    }

    pub fn contains(self: *const Level, c: Cell) bool {
        return c.x >= 0 and c.y >= 0 and c.x < self.width and c.y < self.length;
    }

    pub fn index(self: *const Level, c: Cell) ?usize {
        if (!self.contains(c)) return null;
        return @as(usize, @intCast(c.y)) * MaxSide + @as(usize, @intCast(c.x));
    }

    pub fn get(self: *const Level, c: Cell) Block {
        return self.blocks[self.index(c) orelse return .empty];
    }

    pub fn set(self: *Level, c: Cell, block: Block) void {
        if (self.index(c)) |i| self.blocks[i] = block;
    }

    pub fn isGoal(self: *const Level, c: Cell) bool {
        for (self.goals()) |g| if (g.eql(c)) return true;
        return false;
    }

    pub fn addGoal(self: *Level, c: Cell) LevelError!void {
        if (self.isGoal(c)) return;
        if (self.goal_len == MaxGoal) return LevelError.TooLarge;
        self.goal_buf[self.goal_len] = c;
        self.goal_len += 1;
    }

    pub fn addMover(self: *Level, m: Mover) LevelError!void {
        if (self.mover_len == MaxMovers) return LevelError.TooLarge;
        self.mover_buf[self.mover_len] = m;
        self.mover_len += 1;
    }

    /// 5 Kronen: kuerzer als unsere Route. 3: unsere Route. 2: nah dran. 1: geschafft.
    pub fn crowns(self: *const Level, moves: u32) u8 {
        if (self.route == 0) return 1;
        if (moves < self.route) return 5;
        if (moves == self.route) return 3;
        if (moves <= self.two_crowns) return 2;
        return 1;
    }

    const Section = enum { header, hint, route, spawnpoint, endpoint, blocks, light };

    pub fn parse(text: []const u8) LevelError!Level {
        var level: Level = .{};
        var section: Section = .header;
        var header_line: u8 = 0;
        var spawn: ?Cell = null;
        var lines = std.mem.tokenizeAny(u8, text, "\r\n");
        while (lines.next()) |raw| {
            const line = std.mem.trim(u8, raw, " \t");
            if (line.len == 0 or line[0] == '#') continue;
            if (line[0] == '[') {
                section = std.meta.stringToEnum(Section, std.mem.trim(u8, line, "[]")) orelse return LevelError.BadFormat;
                continue;
            }
            switch (section) {
                .header => {
                    switch (header_line) {
                        0 => level.setName(line),
                        1 => {
                            const v = try numbers(2, line, ';');
                            if (v[0] < 1 or v[1] < 1 or v[0] > MaxSide or v[1] > MaxSide) return LevelError.TooLarge;
                            level.width = @intCast(v[0]);
                            level.length = @intCast(v[1]);
                        },
                        2 => {
                            const v = try numbers(3, line, '*');
                            for (v) |n| if (n < 1 or n > 4) return LevelError.TooLarge;
                            level.size = .{ .w = @intCast(v[0]), .l = @intCast(v[1]), .h = @intCast(v[2]) };
                        },
                        else => return LevelError.BadFormat,
                    }
                    header_line += 1;
                },
                .hint => level.setHint(line),
                .route => {
                    const v = try numbers(2, line, ';');
                    if (v[0] < 0 or v[1] < v[0]) return LevelError.BadFormat;
                    level.route = @intCast(v[0]);
                    level.two_crowns = @intCast(v[1]);
                },
                .spawnpoint => {
                    const c = try cell(line);
                    // Bei mehreren Feldern zaehlt die Ecke mit den kleinsten Koordinaten
                    spawn = if (spawn) |s| .{ .x = @min(s.x, c.x), .y = @min(s.y, c.y) } else c;
                },
                .endpoint => {
                    const c = try cell(line);
                    if (!level.contains(c)) return LevelError.OutOfBounds;
                    try level.addGoal(c);
                },
                .blocks => try level.parseBlock(line),
                // Das Licht ist im Demo fuer alle Level gleich
                .light => {},
            }
        }
        if (header_line != 3 or level.goal_len == 0) return LevelError.BadFormat;
        level.spawn = spawn orelse return LevelError.BadFormat;
        return level;
    }

    fn parseBlock(self: *Level, line: []const u8) LevelError!void {
        var parts = std.mem.splitScalar(u8, line, ';');
        const x = try number(parts.next() orelse return LevelError.BadFormat);
        const y = try number(parts.next() orelse return LevelError.BadFormat);
        const kind = std.mem.trim(u8, parts.next() orelse return LevelError.BadFormat, " ");
        const data = std.mem.trim(u8, parts.next() orelse "", " ");
        const c: Cell = .{ .x = x, .y = y };
        if (!self.contains(c)) return LevelError.OutOfBounds;

        if (std.meta.stringToEnum(Mover.Kind, kind)) |mover_kind| {
            var d = std.mem.splitScalar(u8, data, ',');
            const dir = std.meta.stringToEnum(Direction, d.next() orelse "") orelse return LevelError.BadFormat;
            const len = try number(d.next() orelse return LevelError.BadFormat);
            if (len < 1 or len > MaxSide) return LevelError.BadFormat;
            const m: Mover = .{ .kind = mover_kind, .start = c, .dir = dir, .len = @intCast(len) };
            if (!self.contains(m.at(m.len))) return LevelError.OutOfBounds;
            return self.addMover(m);
        }
        self.set(c, Block.fromName(kind) orelse return LevelError.UnknownBlock);
    }

    pub fn write(self: *const Level, w: *std.Io.Writer) std.Io.Writer.Error!void {
        try w.print("{s}\n{d};{d}\n{d}*{d}*{d}\n", .{ self.name(), self.width, self.length, self.size.w, self.size.l, self.size.h });
        if (self.hint_len > 0) try w.print("[hint]\n{s}\n", .{self.hint()});
        try w.print("[route]\n{d};{d}\n[spawnpoint]\n", .{ self.route, self.two_crowns });
        for (0..self.size.l) |j| for (0..self.size.w) |i|
            try w.print("{d};{d}\n", .{ self.spawn.x + @as(i16, @intCast(i)), self.spawn.y + @as(i16, @intCast(j)) });
        try w.writeAll("[endpoint]\n");
        for (self.goals()) |g| try w.print("{d};{d}\n", .{ g.x, g.y });
        try w.writeAll("[blocks]\n");
        for (0..self.length) |y| for (0..self.width) |x| {
            const b = self.blocks[y * MaxSide + x];
            if (b != .empty) try w.print("{d};{d};{s};\n", .{ x, y, b.name() });
        };
        for (self.movers()) |m|
            try w.print("{d};{d};{s};{s},{d}\n", .{ m.start.x, m.start.y, @tagName(m.kind), @tagName(m.dir), m.len });
    }

    fn number(text: []const u8) LevelError!i16 {
        return std.fmt.parseInt(i16, std.mem.trim(u8, text, " "), 10) catch LevelError.BadFormat;
    }

    fn numbers(comptime n: usize, line: []const u8, sep: u8) LevelError![n]i16 {
        var it = std.mem.splitScalar(u8, line, sep);
        var out: [n]i16 = undefined;
        for (&out) |*o| o.* = try number(it.next() orelse return LevelError.BadFormat);
        return out;
    }

    fn cell(line: []const u8) LevelError!Cell {
        const v = try numbers(2, line, ';');
        return .{ .x = v[0], .y = v[1] };
    }
};

test "Level schreiben und wieder lesen" {
    var level: Level = .{ .width = 6, .length = 3, .route = 4, .two_crowns = 6, .spawn = .{ .x = 1, .y = 1 } };
    level.setName("Prüfung");
    level.set(.{ .x = 1, .y = 1 }, .simple);
    level.set(.{ .x = 2, .y = 1 }, .{ .effect = .portal });
    try level.addGoal(.{ .x = 5, .y = 2 });
    try level.addMover(.{ .kind = .barrier, .start = .{ .x = 0, .y = 0 }, .dir = .south, .len = 3 });

    var buf: [1024]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try level.write(&w);
    const back = try Level.parse(w.buffered());

    try std.testing.expectEqualStrings("Prüfung", back.name());
    try std.testing.expectEqual(level.blocks, back.blocks);
    try std.testing.expectEqual(level.spawn, back.spawn);
    try std.testing.expectEqual(level.movers()[0], back.movers()[0]);
    try std.testing.expectEqual(@as(u16, 4), back.route);
}

test "kaputte Leveldateien" {
    try std.testing.expectError(LevelError.BadFormat, Level.parse(""));
    try std.testing.expectError(LevelError.OutOfBounds, Level.parse("a\n2;2\n1*1*2\n[spawnpoint]\n0;0\n[endpoint]\n1;1\n[blocks]\n5;0;simple;"));
    try std.testing.expectError(LevelError.UnknownBlock, Level.parse("a\n2;2\n1*1*2\n[spawnpoint]\n0;0\n[endpoint]\n1;1\n[blocks]\n0;0;lava;"));
}
