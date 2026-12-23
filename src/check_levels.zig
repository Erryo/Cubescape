//! `zig build check` rechnet fuer jedes Level den kuerzesten Weg aus
//! und schlaegt fehl, wenn ein Level nicht loesbar ist.
const std = @import("std");
const Level = @import("core/level.zig").Level;
const Solver = @import("core/solver.zig").Solver;

pub fn main() !void {
    const gpa = std.heap.smp_allocator;
    var out_buf: [4096]u8 = undefined;
    var stdout = std.fs.File.stdout().writer(&out_buf);
    const out = &stdout.interface;
    var solver: Solver = .{ .gpa = gpa };
    var bad: usize = 0;

    var dir = try std.fs.cwd().openDir("assets/levels", .{ .iterate = true });
    defer dir.close();
    var names: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (try it.next()) |e| {
        if (std.mem.endsWith(u8, e.name, ".txt") and !std.mem.eql(u8, e.name, "new_world_format.txt"))
            try names.append(gpa, try gpa.dupe(u8, e.name));
    }
    std.mem.sort([]const u8, names.items, {}, struct {
        fn less(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.less);

    for (names.items) |name| {
        const level = Level.parse(try dir.readFileAlloc(gpa, name, 1 << 16)) catch |err| {
            try out.print("{s}: {}\n", .{ name, err });
            bad += 1;
            continue;
        };
        const s = try solver.solve(&level, 2_000_000) orelse {
            try out.print("{s}: NICHT LOESBAR\n", .{name});
            bad += 1;
            continue;
        };
        const wrong = level.route < s.moves.len;
        if (wrong) bad += 1;
        try out.print("{s} {s}: kuerzester Weg {d}, unsere Route {d}, 2 Kronen bis {d}, {d} Zustaende{s}  ", .{
            name, level.name(), s.moves.len, level.route, level.two_crowns, s.states, if (wrong) "  <- ROUTE UNMOEGLICH" else "",
        });
        for (s.moves) |m| try out.print("{c}", .{@tagName(m)[0]});
        try out.writeAll("\n");
    }
    try out.flush();
    if (bad > 0) std.process.exit(1);
}
