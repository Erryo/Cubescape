//! Kleine Immediate-Mode-Oberflaeche. Alle Masse sind in Einheiten: die kurze Seite
//! des Fensters ist immer 1080 lang, egal ob Handy oder Monitor.
const std = @import("std");
const rl = @import("raylib");
const platform = @import("../core/platform.zig");
const icons = @import("../core/icons.zig");
const Icon = icons.Icon;
const theme = @import("../core/theme.zig");
const Theme = theme.Theme;

pub const Rect = rl.Rectangle;
pub const Short = 1080.0;

pub const Align = enum { left, center, right };

pub const Ui = struct {
    font: rl.Font,
    w: f32 = 1920,
    h: f32 = 1080,
    scale: f32 = 1,
    /// Raender, die am Handy frei bleiben sollten
    pointer: platform.Pointer = .{},
    pos: rl.Vector2 = .{ .x = 0, .y = 0 },
    /// Wo der aktuelle Druck begonnen hat
    press_pos: rl.Vector2 = .{ .x = 0, .y = 0 },
    colors: *const Theme = &theme.paper,
    time: f32 = 0,
    /// Tastatur: ausgewaehlter Knopf und wie viele es im letzten Bild gab
    focus: usize = 0,
    focus_visible: bool = false,
    buttons: usize = 0,
    last_buttons: usize = 0,
    clicked: bool = false,

    pub fn init() !Ui {
        var chars: [95 + 96 + 2]i32 = undefined;
        for (0..95) |i| chars[i] = @intCast(32 + i);
        for (0..96) |i| chars[95 + i] = @intCast(160 + i);
        for ([_]i32{ 0x2013, 0x2026 }, 0..) |c, i| chars[95 + 96 + i] = c;
        var font = try rl.loadFontEx("assets/fonts/rubik_bold.ttf", 96, &chars);
        rl.genTextureMipmaps(&font.texture);
        rl.setTextureFilter(font.texture, .trilinear);
        return .{ .font = font };
    }

    pub fn deinit(self: *Ui) void {
        rl.unloadFont(self.font);
    }

    pub fn begin(self: *Ui, dt: f32) void {
        const sw: f32 = @floatFromInt(@max(1, rl.getScreenWidth()));
        const sh: f32 = @floatFromInt(@max(1, rl.getScreenHeight()));
        self.scale = @min(sw, sh) / Short;
        self.w = sw / self.scale;
        self.h = sh / self.scale;
        self.time += dt;
        self.pointer.update();
        self.pos = .{ .x = self.pointer.pos.x / self.scale, .y = self.pointer.pos.y / self.scale };
        if (self.pointer.pressed) {
            self.press_pos = self.pos;
            self.focus_visible = false;
        }
        self.last_buttons = self.buttons;
        self.buttons = 0;
        self.clicked = false;
    }

    pub fn portrait(self: *const Ui) bool {
        return self.h > self.w;
    }

    /// Pfeiltasten waehlen Knoepfe aus. Nur in Menues aufrufen, nicht im Spiel.
    pub fn navigate(self: *Ui) void {
        const n = @max(1, self.last_buttons);
        if (rl.isKeyPressed(.down) or rl.isKeyPressed(.right) or rl.isKeyPressed(.tab)) self.step(1, n);
        if (rl.isKeyPressed(.up) or rl.isKeyPressed(.left)) self.step(n - 1, n);
        if (self.focus >= n) self.focus = 0;
    }

    fn step(self: *Ui, by: usize, n: usize) void {
        if (self.focus_visible) self.focus = (self.focus + by) % n;
        self.focus_visible = true;
    }

    /// Nach einem Szenen- oder Seitenwechsel aufrufen
    pub fn resetFocus(self: *Ui) void {
        self.focus = 0;
    }

    pub fn beginDraw(self: *Ui) void {
        rl.beginMode2D(.{ .offset = .{ .x = 0, .y = 0 }, .target = .{ .x = 0, .y = 0 }, .rotation = 0, .zoom = self.scale });
    }

    pub fn endDraw(self: *Ui) void {
        _ = self;
        rl.endMode2D();
    }

    pub fn textWidth(self: *const Ui, str: [:0]const u8, size: f32) f32 {
        return rl.measureTextEx(self.font, str, size, 0).x;
    }

    pub fn text(self: *Ui, str: [:0]const u8, x: f32, y: f32, size: f32, color: rl.Color, al: Align) void {
        const w = if (al == .left) 0 else self.textWidth(str, size);
        const left = switch (al) {
            .left => x,
            .center => x - w / 2,
            .right => x - w,
        };
        rl.drawTextEx(self.font, str, .{ .x = left, .y = y }, size, 0, color);
    }

    pub fn print(self: *Ui, comptime fmt: []const u8, args: anytype, x: f32, y: f32, size: f32, color: rl.Color, al: Align) void {
        var buf: [160]u8 = undefined;
        const str = std.fmt.bufPrintZ(&buf, fmt, args) catch return;
        self.text(str, x, y, size, color, al);
    }

    /// Bricht an Leerzeichen um. Gibt die Hoehe zurueck; mit draw = false wird nur gemessen.
    pub fn paragraph(self: *Ui, str: []const u8, x: f32, y: f32, width: f32, size: f32, color: rl.Color, al: Align, draw: bool) f32 {
        var line: [200]u8 = undefined;
        var len: usize = 0;
        var top = y;
        var words = std.mem.tokenizeScalar(u8, str, ' ');
        while (words.next()) |word| {
            const add = if (len == 0) 0 else len + 1;
            if (add + word.len + 1 > line.len) break;
            const old = len;
            if (len > 0) line[len] = ' ';
            @memcpy(line[add..][0..word.len], word);
            len = add + word.len;
            line[len] = 0;
            if (old > 0 and self.textWidth(line[0..len :0], size) > width) {
                line[old] = 0;
                if (draw) self.text(line[0..old :0], x, top, size, color, al);
                top += size * 1.3;
                @memcpy(line[0..word.len], word);
                len = word.len;
                line[len] = 0;
            }
        }
        if (len > 0) {
            if (draw) self.text(line[0..len :0], x, top, size, color, al);
            top += size * 1.3;
        }
        return top - y;
    }

    pub fn icon(self: *Ui, ic: Icon, x: f32, y: f32, size: f32, color: rl.Color) void {
        // Auf ganze Pixel runden, sonst entstehen Luecken zwischen den Pixeln
        const px = @max(1, @floor(size * self.scale / icons.Size)) / self.scale;
        const x0 = @round((x + (size - px * icons.Size) / 2) * self.scale) / self.scale;
        const y0 = @round((y + (size - px * icons.Size) / 2) * self.scale) / self.scale;
        for (ic.rows(), 0..) |row, j| {
            var i: usize = 0;
            while (i < icons.Size) : (i += 1) {
                if (row[i] != '#') continue;
                const start = i;
                while (i < icons.Size and row[i] == '#') i += 1;
                rl.drawRectangleRec(.{ .x = x0 + px * @as(f32, @floatFromInt(start)), .y = y0 + px * @as(f32, @floatFromInt(j)), .width = px * @as(f32, @floatFromInt(i - start)), .height = px }, color);
            }
        }
    }

    /// Flaeche mit abgesetzten Ecken, passend zu den Voxeln.
    pub fn block(self: *Ui, r: Rect, notch: f32, color: rl.Color) void {
        _ = self;
        rl.drawRectangleRec(.{ .x = r.x + notch, .y = r.y, .width = r.width - 2 * notch, .height = notch }, color);
        rl.drawRectangleRec(.{ .x = r.x, .y = r.y + notch, .width = r.width, .height = r.height - 2 * notch }, color);
        rl.drawRectangleRec(.{ .x = r.x + notch, .y = r.y + r.height - notch, .width = r.width - 2 * notch, .height = notch }, color);
    }

    pub fn panel(self: *Ui, r: Rect) void {
        const n = 12;
        self.block(.{ .x = r.x, .y = r.y + 14, .width = r.width, .height = r.height }, n, theme.mix(self.colors.outline, self.colors.ink, 0.35));
        self.block(r, n, self.colors.outline);
        self.block(.{ .x = r.x + 5, .y = r.y + 5, .width = r.width - 10, .height = r.height - 10 }, n, self.colors.panel);
    }

    pub const Style = struct {
        fill: ?rl.Color = null,
        text: ?rl.Color = null,
        size: f32 = 46,
        icon: ?Icon = null,
        disabled: bool = false,
        /// Gedrueckt gezeichnet, z.B. fuer ein aktives Werkzeug
        active: bool = false,
    };

    /// Ein Knopf, der wie ein Stein aussieht und beim Druecken einsinkt.
    pub fn button(self: *Ui, r: Rect, label: [:0]const u8, style: Style) bool {
        const hit = self.touch(r, style.disabled);
        const fill = style.fill orelse self.colors.panel;
        const ink = style.text orelse if (style.fill == null) self.colors.ink else rl.Color.white;
        const faded: f32 = if (style.disabled) 0.45 else 1;
        const depth: f32 = 12;
        const down: f32 = if (hit.held or style.active) depth * 0.75 else if (hit.hover) -3 else 0;
        const side = theme.mix(if (style.fill == null) self.colors.outline else fill, .black, 0.3);
        self.block(.{ .x = r.x, .y = r.y + depth, .width = r.width, .height = r.height }, 10, theme.alpha(side, faded));
        const top: Rect = .{ .x = r.x, .y = r.y + down, .width = r.width, .height = r.height };
        const border = if (style.active) self.colors.ink else if (style.fill == null) self.colors.outline else theme.mix(fill, .white, 0.35);
        self.block(top, 10, theme.alpha(border, faded));
        self.block(.{ .x = top.x + 5, .y = top.y + 5, .width = top.width - 10, .height = top.height - 10 }, 10, theme.alpha(if (hit.hover) theme.mix(fill, .white, 0.12) else fill, faded));
        if (hit.focused) rl.drawRectangleLinesEx(.{ .x = r.x - 10, .y = r.y - 10 + down, .width = r.width + 20, .height = r.height + 20 }, 5, self.colors.ink);

        const color = theme.alpha(ink, faded);
        if (style.icon) |ic| {
            if (label.len == 0) {
                const s = @min(r.width, r.height) * 0.62;
                self.icon(ic, top.x + (r.width - s) / 2, top.y + (r.height - s) / 2, s, color);
            } else {
                const s = style.size * 1.05;
                const total = s + 20 + self.textWidth(label, style.size);
                const x = top.x + (r.width - total) / 2;
                self.icon(ic, x, top.y + (r.height - s) / 2, s, color);
                self.text(label, x + s + 20, top.y + (r.height - style.size) / 2, style.size, color, .left);
            }
        } else self.text(label, top.x + r.width / 2, top.y + (r.height - style.size) / 2, style.size, color, .center);
        return hit.clicked;
    }

    pub const Touch = struct { hover: bool = false, held: bool = false, focused: bool = false, clicked: bool = false };

    /// Nur die Eingabe eines Knopfes, fuer eigene Zeichnungen.
    pub fn touch(self: *Ui, r: Rect, disabled: bool) Touch {
        if (disabled) return .{};
        const i = self.buttons;
        self.buttons += 1;
        const inside = rl.checkCollisionPointRec(self.pos, r);
        const from_here = rl.checkCollisionPointRec(self.press_pos, r);
        const focused = self.focus_visible and self.focus == i;
        const key = focused and (rl.isKeyPressed(.enter) or rl.isKeyPressed(.space));
        const click = inside and from_here and self.pointer.released;
        if (click or key) self.clicked = true;
        return .{
            .hover = inside and (!self.pointer.touch or self.pointer.down),
            .held = inside and from_here and self.pointer.down,
            .focused = focused,
            .clicked = click or key,
        };
    }

    /// `have` von `of` Kronen. Fuenf Kronen gibt es nur, wenn man sie auch hat.
    pub fn crowns(self: *Ui, have: u8, x: f32, y: f32, size: f32, al: Align) void {
        const n: u8 = @max(3, have);
        const gap = size * 0.16;
        const total = @as(f32, @floatFromInt(n)) * (size + gap) - gap;
        var left = switch (al) {
            .left => x,
            .center => x - total / 2,
            .right => x - total,
        };
        for (0..n) |i| {
            const on = i < have;
            self.icon(.crown, left, y, size, if (on) theme.gold else theme.alpha(self.colors.ink, 0.18));
            left += size + gap;
        }
    }

    pub fn dim(self: *Ui, amount: f32) void {
        rl.drawRectangleRec(.{ .x = 0, .y = 0, .width = self.w, .height = self.h }, theme.alpha(self.colors.sky_top, amount));
    }
};
