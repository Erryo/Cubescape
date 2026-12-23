const std = @import("std");
const rl = @import("raylib");
const SceneContext = @import("context.zig").SceneContext;
const GlobalState = @import("../global_state.zig");
const platform = @import("../core/platform.zig");
const lvl = @import("../core/level.zig");
const Level = lvl.Level;
const Cell = lvl.Cell;
const Block = @import("../core/block.zig").Block;
const Icon = @import("../core/icons.zig").Icon;
const theme = @import("../core/theme.zig");
const player_mod = @import("../core/player.zig");
const Camera = @import("../core/camera.zig").Camera;
const World = @import("../core/world.zig").World;
const Solver = @import("../core/solver.zig").Solver;

const SaveKey = "custom_level.txt";
const MinSide = 3;
const MaxSide = 14;

const Tool = union(enum) {
    block: Block,
    mover: lvl.Mover.Kind,
    spawn,
    goal,
};

const Tools = [_]struct { tool: Tool, icon: ?Icon, color: rl.Color, name: [:0]const u8 }{
    .{ .tool = .{ .block = .simple }, .icon = null, .color = theme.paper.ground, .name = "Boden" },
    .{ .tool = .{ .block = .empty }, .icon = .erase, .color = .{ .r = 120, .g = 128, .b = 145, .a = 255 }, .name = "Löschen" },
    .{ .tool = .spawn, .icon = .spawn, .color = theme.sides[3], .name = "Start" },
    .{ .tool = .goal, .icon = .goal, .color = theme.goal, .name = "Ziel" },
    .{ .tool = .{ .block = .wall }, .icon = .next, .color = .{ .r = 170, .g = 180, .b = 200, .a = 255 }, .name = "Wand" },
    .{ .tool = .{ .block = .spikes }, .icon = .spikes, .color = theme.danger, .name = "Spikes" },
    .{ .tool = .{ .block = .weak }, .icon = .crack, .color = theme.weak, .name = "Schwacher Boden" },
    .{ .tool = .{ .block = .confusion }, .icon = .confusion, .color = theme.confusion, .name = "Verwirrung" },
    .{ .tool = .{ .block = .checkpoint }, .icon = .checkpoint, .color = theme.checkpoint, .name = "Checkpoint" },
    .{ .tool = .{ .block = .{ .effect = .dash } }, .icon = .dash, .color = theme.dash, .name = "Dash" },
    .{ .tool = .{ .block = .{ .effect = .portal } }, .icon = .portal, .color = theme.portal, .name = "Portal" },
    .{ .tool = .{ .block = .{ .effect = .armor } }, .icon = .armor, .color = theme.armor, .name = "Rüstung" },
    .{ .tool = .{ .block = .{ .effect = .armor_once } }, .icon = .armor_once, .color = theme.armor_once, .name = "Einmal-Rüstung" },
    .{ .tool = .{ .block = .ice }, .icon = .ice, .color = theme.ice, .name = "Eis" },
    .{ .tool = .{ .block = .button }, .icon = .button, .color = theme.switched, .name = "Schalter" },
    .{ .tool = .{ .block = .bridge_on }, .icon = .bridge, .color = theme.bridge, .name = "Brücke, am Anfang da" },
    .{ .tool = .{ .block = .bridge_off }, .icon = .bridge, .color = theme.mix(theme.bridge, .black, 0.45), .name = "Brücke, am Anfang weg" },
    .{ .tool = .{ .mover = .platform }, .icon = .platform, .color = theme.mover, .name = "Plattform (ziehen)" },
    .{ .tool = .{ .mover = .barrier }, .icon = .barrier, .color = theme.mover, .name = "Schranke (ziehen)" },
};

const Shapes = [_]lvl.Size{ .{}, .{ .h = 1 }, .{ .h = 3 }, .{ .w = 2, .l = 2, .h = 1 } };

/// Eigene Level bauen, vom Loeser pruefen lassen und sofort spielen.
pub const EditorScene = struct {
    allocator: std.mem.Allocator,
    world: World,
    camera: Camera,
    tool: usize,
    painting: bool,
    drag_from: ?Cell,
    message: [80]u8,
    message_len: usize,
    message_color: rl.Color,

    pub fn onStartup(self: *EditorScene, context: *SceneContext) anyerror!void {
        self.allocator = context.allocator;
        self.tool = 0;
        self.painting = false;
        self.drag_from = null;
        self.message_len = 0;
        GlobalState.ui.colors = &theme.paper;
        GlobalState.ui.focus_visible = false;
        var buf: [16 * 1024]u8 = undefined;
        var level = blank();
        if (platform.load(SaveKey, &buf)) |text| {
            if (Level.parse(text)) |saved| {
                level = saved;
            } else |err| std.log.err("eigenes Level ist kaputt: {}", .{err});
        }
        self.show(level);
        self.camera = .{};
        self.camera.snap(self.goal());
    }

    fn blank() Level {
        var level: Level = .{ .width = 7, .length = 7, .spawn = .{ .x = 5, .y = 5 } };
        level.setName("Eigenes Level");
        for (0..7) |y| for (0..7) |x| {
            if (x >= 4 or y <= 2) level.set(.{ .x = @intCast(x), .y = @intCast(y) }, .simple);
        };
        level.addGoal(.{ .x = 1, .y = 1 }) catch {};
        return level;
    }

    fn show(self: *EditorScene, level: Level) void {
        self.world = .init(level, &theme.paper, null);
        self.world.editing = true;
    }

    /// Nach jeder Aenderung: unsere Route gilt nicht mehr
    fn changed(self: *EditorScene) void {
        self.world.level.route = 0;
        self.world.level.two_crowns = 0;
        self.message_len = 0;
    }

    fn save(self: *EditorScene) void {
        var buf: [16 * 1024]u8 = undefined;
        var w: std.Io.Writer = .fixed(&buf);
        self.world.level.write(&w) catch return;
        platform.save(SaveKey, w.buffered());
    }

    fn say(self: *EditorScene, color: rl.Color, comptime fmt: []const u8, args: anytype) void {
        self.message_len = (std.fmt.bufPrint(&self.message, fmt, args) catch return).len;
        self.message_color = color;
    }

    fn goal(self: *EditorScene) Camera.Goal {
        const ui = &GlobalState.ui;
        const l = &self.world.level;
        const w: f32 = @floatFromInt(l.width);
        const h: f32 = @floatFromInt(l.length);
        const span = @max(w, h) + 1;
        const portrait = ui.portrait();
        // Ohne Drehung, damit jedes Feld gut zu treffen ist
        var target: rl.Vector3 = .{ .x = (w - 1) / 2, .y = 0, .z = (h - 1) / 2 };
        const d = if (portrait) Camera.fit(span * 1.1, span * 2.0, ui.w / ui.h) else Camera.fit(span * 2.0, span * 1.45, ui.w / ui.h);
        target.x += if (portrait) d * 0.045 else d * 0.05;
        return .{ .target = target, .distance = d, .pitch = std.math.degreesToRadians(66.0), .yaw = std.math.degreesToRadians(90.0) };
    }

    pub fn onUpdate(self: *EditorScene, context: *SceneContext, delta_time: f32) anyerror!void {
        const ui = &GlobalState.ui;
        self.world.update(delta_time);
        self.camera.follow(self.goal(), delta_time);
        try self.world.draw(&GlobalState.renderer, &self.camera, rl.getScreenWidth(), rl.getScreenHeight());

        const hover = self.cellUnderPointer();
        self.drawMarks(hover);

        ui.beginDraw();
        defer ui.endDraw();
        const buttons_hit = try self.drawBars(context);
        if (buttons_hit) {
            self.painting = false;
            self.drag_from = null;
            return;
        }
        self.paint(hover);
    }

    fn cellUnderPointer(self: *EditorScene) ?Cell {
        const ui = &GlobalState.ui;
        const ray = rl.getScreenToWorldRay(ui.pointer.pos, self.camera.camera);
        if (ray.direction.y > -0.01) return null;
        const t = -ray.position.y / ray.direction.y;
        const c: Cell = .{
            .x = @intFromFloat(std.math.clamp(@floor(ray.position.x + ray.direction.x * t + 0.5), -100, 100)),
            .y = @intFromFloat(std.math.clamp(@floor(ray.position.z + ray.direction.z * t + 0.5), -100, 100)),
        };
        return if (self.world.level.contains(c)) c else null;
    }

    fn paint(self: *EditorScene, hover: ?Cell) void {
        const ui = &GlobalState.ui;
        const tool = Tools[self.tool].tool;
        if (ui.pointer.pressed) {
            self.painting = hover != null;
            self.drag_from = hover;
        }
        if (tool == .mover) {
            if (ui.pointer.released) {
                if (self.drag_from) |from| if (hover) |to| self.placeMover(tool.mover, from, to);
                self.drag_from = null;
            }
            return;
        }
        // Rechte Maustaste loescht immer
        if (platform.is_desktop and rl.isMouseButtonDown(.right)) {
            if (hover) |c| self.place(.{ .block = .empty }, c);
            return;
        }
        if (!ui.pointer.down) self.painting = false;
        if (self.painting) if (hover) |c| self.place(tool, c);
    }

    fn place(self: *EditorScene, tool: Tool, c: Cell) void {
        const level = &self.world.level;
        const before = level.*;
        switch (tool) {
            .block => |b| {
                level.set(c, b);
                if (b == .empty) {
                    var i: usize = 0;
                    while (i < level.mover_len) {
                        if (level.mover_buf[i].start.eql(c)) {
                            level.mover_len -= 1;
                            level.mover_buf[i] = level.mover_buf[level.mover_len];
                        } else i += 1;
                    }
                }
            },
            .spawn => {
                const at: Cell = .{ .x = @min(c.x, level.width - level.size.w), .y = @min(c.y, level.length - level.size.l) };
                level.spawn = at;
                self.fillFoot(at);
            },
            .goal => {
                // Ein Tipp setzt das Ziel neu, ziehen ergaenzt weitere Felder
                if (GlobalState.ui.pointer.pressed) level.goal_len = 0;
                level.addGoal(c) catch {};
                if (level.get(c) == .empty) level.set(c, .simple);
            },
            .mover => return,
        }
        if (!std.meta.eql(before.blocks, level.blocks) or !before.spawn.eql(level.spawn) or before.goal_len != level.goal_len or tool == .goal) self.changed();
    }

    fn fillFoot(self: *EditorScene, at: Cell) void {
        const level = &self.world.level;
        for (0..level.size.l) |j| for (0..level.size.w) |i| {
            const c: Cell = .{ .x = at.x + @as(i16, @intCast(i)), .y = at.y + @as(i16, @intCast(j)) };
            if (level.get(c) == .empty) level.set(c, .simple);
        };
    }

    fn placeMover(self: *EditorScene, kind: lvl.Mover.Kind, from: Cell, to: Cell) void {
        const dx = to.x - from.x;
        const dy = to.y - from.y;
        if (dx == 0 and dy == 0) return self.say(theme.danger, "Ziehe vom Anfang zum Ende der Strecke", .{});
        const along_x = @abs(dx) >= @abs(dy);
        const m: lvl.Mover = .{
            .kind = kind,
            .start = from,
            .dir = if (along_x) (if (dx < 0) .north else .south) else (if (dy < 0) .east else .west),
            .len = @intCast(if (along_x) @abs(dx) else @abs(dy)),
        };
        const level = &self.world.level;
        level.addMover(m) catch return self.say(theme.danger, "Höchstens {d} bewegliche Steine", .{lvl.MaxMovers});
        for (0..@as(usize, m.len) + 1) |k| {
            const c = m.at(@intCast(k));
            level.set(c, if (kind == .platform) .empty else .simple);
        }
        self.changed();
    }

    /// Felder, Start und Zeiger direkt auf das 3D-Bild gezeichnet.
    fn drawMarks(self: *EditorScene, hover: ?Cell) void {
        const level = &self.world.level;
        for (0..level.length) |y| for (0..level.width) |x| {
            const c: Cell = .{ .x = @intCast(x), .y = @intCast(y) };
            if (level.get(c) == .empty) self.outlineCell(c, theme.alpha(theme.paper.outline, 0.4), 1.5);
        };
        for (0..level.size.l) |j| for (0..level.size.w) |i|
            self.outlineCell(.{ .x = level.spawn.x + @as(i16, @intCast(i)), .y = level.spawn.y + @as(i16, @intCast(j)) }, theme.sides[3], 7);
        if (!GlobalState.ui.pointer.touch or GlobalState.ui.pointer.down) {
            if (hover) |c| self.outlineCell(c, theme.gold, 6);
            if (Tools[self.tool].tool == .mover) if (self.drag_from) |c| self.outlineCell(c, theme.mover, 7);
        }
    }

    fn outlineCell(self: *EditorScene, c: Cell, color: rl.Color, width: f32) void {
        const x: f32 = @floatFromInt(c.x);
        const z: f32 = @floatFromInt(c.y);
        const o = 0.46;
        const corners = [4]rl.Vector3{ .{ .x = x - o, .y = 0, .z = z - o }, .{ .x = x + o, .y = 0, .z = z - o }, .{ .x = x + o, .y = 0, .z = z + o }, .{ .x = x - o, .y = 0, .z = z + o } };
        for (corners, 0..) |a, i|
            rl.drawLineEx(rl.getWorldToScreen(a, self.camera.camera), rl.getWorldToScreen(corners[(i + 1) % 4], self.camera.camera), @max(1, width * GlobalState.ui.scale), color);
    }

    /// true, wenn der Zeiger gerade auf der Oberflaeche und nicht auf dem Level liegt
    fn drawBars(self: *EditorScene, context: *SceneContext) !bool {
        const ui = &GlobalState.ui;
        const level = &self.world.level;
        const m: f32 = 40;
        const b: f32 = 96;
        const g: f32 = 22;
        const portrait = ui.portrait();

        if (ui.button(.{ .x = m, .y = m, .width = b, .height = b }, "", .{ .icon = .back }) or platform.escapePressed()) {
            self.save();
            try context.switchTo(.menu);
        }
        if (ui.button(.{ .x = ui.w - m - 270, .y = m, .width = 270, .height = b }, "Spielen", .{ .fill = theme.sides[3] })) {
            self.save();
            GlobalState.custom_level = level.*;
            GlobalState.playing = .custom;
            try context.switchTo(.game);
        }
        if (ui.button(.{ .x = ui.w - m - 270 - g - 250, .y = m, .width = 250, .height = b }, "Prüfen", .{})) try self.check();
        if (ui.button(.{ .x = ui.w - m - 270 - 2 * g - 250 - b, .y = m, .width = b, .height = b }, "", .{ .icon = .trash })) {
            self.show(blank());
            self.changed();
        }

        // Zweite Zeile: Groesse und Form
        const row_x: f32 = if (portrait) m else m + b + 2 * g;
        const row_y: f32 = if (portrait) m + b + 40 else m;
        const s: f32 = 84;
        if (ui.button(.{ .x = row_x, .y = row_y, .width = s, .height = s }, "–", .{ .size = 60, .disabled = level.width <= MinSide })) self.resize(-1);
        ui.print("{d}x{d}", .{ level.length, level.width }, row_x + s + 80, row_y + 20, 48, ui.colors.ink, .center);
        if (ui.button(.{ .x = row_x + s + 160, .y = row_y, .width = s, .height = s }, "+", .{ .size = 60, .disabled = level.width >= MaxSide })) self.resize(1);
        var buf: [40]u8 = undefined;
        const shape = std.fmt.bufPrintZ(&buf, "Stein {d}x{d}x{d}", .{ level.size.w, level.size.l, level.size.h }) catch "";
        if (ui.button(.{ .x = row_x + 2 * s + 160 + g, .y = row_y, .width = 330, .height = s }, shape, .{ .size = 42 })) self.nextShape();

        // Werkzeuge
        const cols: usize = if (portrait) 10 else Tools.len;
        const tw = @min(104, (ui.w - 2 * m + 14) / @as(f32, @floatFromInt(cols)) - 14);
        const rows = (Tools.len + cols - 1) / cols;
        const bar_h = @as(f32, @floatFromInt(rows)) * (tw + 26);
        const left = (ui.w - @as(f32, @floatFromInt(cols)) * (tw + 14) + 14) / 2;
        const top = ui.h - m - bar_h + 10;
        for (Tools, 0..) |t, i| {
            const r: rl.Rectangle = .{ .x = left + @as(f32, @floatFromInt(i % cols)) * (tw + 14), .y = top + @as(f32, @floatFromInt(i / cols)) * (tw + 26), .width = tw, .height = tw };
            if (i == self.tool) ui.block(.{ .x = r.x - 9, .y = r.y, .width = tw + 18, .height = tw + 21 }, 10, ui.colors.ink);
            if (ui.button(r, "", .{ .fill = t.color, .icon = t.icon, .active = i == self.tool, .text = .white })) self.tool = i;
        }
        ui.text(Tools[self.tool].name, ui.w / 2, top - 66, 44, ui.colors.ink, .center);

        if (self.message_len > 0) {
            var text: [81]u8 = undefined;
            const str = std.fmt.bufPrintZ(&text, "{s}", .{self.message[0..self.message_len]}) catch "";
            const w = ui.textWidth(str, 44) + 70;
            const y: f32 = if (portrait) row_y + s + 50 else m + b + 50;
            // Im Querformat links, damit das Level frei bleibt
            const x: f32 = if (portrait) (ui.w - w) / 2 else m;
            ui.block(.{ .x = x, .y = y, .width = w, .height = 84 }, 10, self.message_color);
            ui.text(str, x + 35, y + 20, 44, .white, .left);
        }

        const p = if (ui.pointer.down) ui.press_pos else ui.pos;
        return p.y < (if (portrait) row_y + s + 20 else m + b + 20) or p.y > top - 20;
    }

    fn resize(self: *EditorScene, by: i8) void {
        const level = &self.world.level;
        const old = level.*;
        level.width = @intCast(@as(i16, level.width) + by);
        level.length = @intCast(@as(i16, level.length) + by);
        // Was jetzt draussen liegt, wird geloescht
        level.blocks = @splat(.empty);
        for (0..level.length) |y| for (0..level.width) |x| {
            const c: Cell = .{ .x = @intCast(x), .y = @intCast(y) };
            level.set(c, old.get(c));
        };
        level.goal_len = 0;
        for (old.goals()) |g| if (level.contains(g)) level.addGoal(g) catch {};
        if (level.goal_len == 0) {
            level.addGoal(.{ .x = 0, .y = 0 }) catch {};
            if (level.get(.{ .x = 0, .y = 0 }) == .empty) level.set(.{ .x = 0, .y = 0 }, .simple);
        }
        level.mover_len = 0;
        for (old.movers()) |m| if (level.contains(m.start) and level.contains(m.at(m.len))) level.addMover(m) catch {};
        self.clampSpawn();
        self.changed();
    }

    fn nextShape(self: *EditorScene) void {
        const level = &self.world.level;
        var next: usize = 0;
        for (Shapes, 0..) |s, i| if (std.meta.eql(s, level.size)) {
            next = (i + 1) % Shapes.len;
        };
        level.size = Shapes[next];
        self.clampSpawn();
        self.changed();
    }

    fn clampSpawn(self: *EditorScene) void {
        const level = &self.world.level;
        level.spawn.x = @min(level.spawn.x, level.width - level.size.w);
        level.spawn.y = @min(level.spawn.y, level.length - level.size.l);
        self.fillFoot(level.spawn);
    }

    fn check(self: *EditorScene) !void {
        var solver: Solver = .{ .gpa = self.allocator };
        defer solver.deinit();
        const level = &self.world.level;
        const result = solver.solve(level, 250_000) catch |err| switch (err) {
            error.TooComplex => return self.say(theme.dash, "Zu groß zum Prüfen", .{}),
            else => return err,
        };
        const s = result orelse return self.say(theme.danger, "Nicht lösbar", .{});
        defer self.allocator.free(s.moves);
        level.route = @intCast(s.moves.len);
        level.two_crowns = level.route + @max(2, level.route * 2 / 5);
        self.say(theme.goal, "Lösbar in {d} Zügen", .{s.moves.len});
    }

    pub fn onCleanup(self: *EditorScene, context: *SceneContext) anyerror!void {
        _ = context;
        self.save();
    }
};
