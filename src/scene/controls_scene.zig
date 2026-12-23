const std = @import("std");
const rl = @import("raylib");
const SceneContext = @import("context.zig").SceneContext;
const GlobalState = @import("../global_state.zig");
const Keybinds = @import("keybinds.zig");
const KeyName = Keybinds.KeyName;
const platform = @import("../core/platform.zig");
const theme = @import("../core/theme.zig");

const Rows = [_]struct { key: KeyName, label: [:0]const u8 }{
    .{ .key = .roll_north, .label = "Nach vorne kippen" },
    .{ .key = .roll_south, .label = "Nach hinten kippen" },
    .{ .key = .roll_west, .label = "Nach links kippen" },
    .{ .key = .roll_east, .label = "Nach rechts kippen" },
    .{ .key = .restart, .label = "Neustart" },
    .{ .key = .hide_player, .label = "Durch den Stein sehen" },
    .{ .key = .topdown_view, .label = "Von oben schauen" },
    .{ .key = .free_look, .label = "Kamera lösen" },
    .{ .key = .to_menu, .label = "Zur Levelauswahl" },
};

/// Tasten anschauen und neu belegen.
pub const ControlsScene = struct {
    waiting: ?KeyName,

    pub fn onStartup(self: *ControlsScene, context: *SceneContext) anyerror!void {
        _ = context;
        self.waiting = null;
        GlobalState.ui.colors = &theme.paper;
        GlobalState.ui.resetFocus();
    }

    pub fn onUpdate(self: *ControlsScene, context: *SceneContext, delta_time: f32) anyerror!void {
        _ = delta_time;
        const ui = &GlobalState.ui;
        const binds = &GlobalState.game_binds;
        const was_waiting = self.waiting != null;
        if (self.waiting) |name| {
            const key = rl.getKeyPressed();
            if (key == .escape or platform.escapePressed()) {
                self.waiting = null;
            } else if (key != .null) {
                try rebind(binds, name, key);
                self.waiting = null;
            }
        } else ui.navigate();

        rl.clearBackground(ui.colors.sky_bottom);
        ui.beginDraw();
        defer ui.endDraw();
        const m: f32 = 48;
        const w = @min(1100, ui.w - 2 * m);
        const x = (ui.w - w) / 2;
        const row_h: f32 = if (ui.portrait()) 130 else 82;
        const top: f32 = if (ui.portrait()) 330 else 175;
        ui.text("Steuerung", ui.w / 2, m + 4, 88, ui.colors.ink, .center);
        // Enter soll nicht gleichzeitig eine Taste belegen und einen Knopf druecken
        const locked = was_waiting;
        if (ui.button(.{ .x = m, .y = m, .width = 104, .height = 104 }, "", .{ .icon = .back, .disabled = locked }) or (!was_waiting and platform.escapePressed()))
            try context.switchTo(.menu);

        ui.panel(.{ .x = x, .y = top - 24, .width = w, .height = row_h * Rows.len + 48 });
        for (Rows, 0..) |row, i| {
            const y = top + row_h * @as(f32, @floatFromInt(i));
            ui.text(row.label, x + 44, y + (row_h - 42) / 2, 42, ui.colors.ink, .left);
            const r: rl.Rectangle = .{ .x = x + w - 384, .y = y + 6, .width = 350, .height = row_h - 24 };
            const active = self.waiting == row.key;
            var buf: [32]u8 = undefined;
            const label = if (active) "Taste drücken" else Keybinds.keyLabel(binds.binds.get(row.key), &buf);
            if (ui.button(r, label, .{ .size = 38, .active = active, .fill = if (active) theme.sides[3] else null, .disabled = locked and !active })) self.waiting = row.key;
        }
        const bottom = top + row_h * Rows.len + 66;
        if (ui.button(.{ .x = ui.w / 2 - 230, .y = bottom, .width = 460, .height = 90 }, "Zurücksetzen", .{ .size = 42, .disabled = locked })) {
            var defaults = try Keybinds.BindList.import_defaults("game_binds", context.allocator);
            binds.deinit();
            binds.* = defaults;
            defaults = undefined;
            try binds.export_json("game_binds");
        }
        if (ui.portrait()) _ = ui.paragraph("Am Handy: wischen, um den Stein zu kippen. Das Auge oben löst die Kamera.", ui.w / 2, bottom + 150, w - 60, 42, theme.alpha(ui.colors.ink, 0.7), .center, true);
    }

    /// Ist die Taste schon vergeben, tauschen die beiden Aktionen.
    fn rebind(binds: *Keybinds.BindList, name: KeyName, key: rl.KeyboardKey) !void {
        const old = binds.binds.get(name);
        for (Rows) |row| {
            const other = binds.binds.get(row.key) orelse continue;
            if (row.key != name and other == .keybind and other.keybind.key == key) {
                if (old) |o| try binds.set_bind(row.key, o);
            }
        }
        try binds.set_bind(name, .{ .keybind = .{ .key = key } });
        try binds.export_json("game_binds");
    }

    pub fn onCleanup(self: *ControlsScene, context: *SceneContext) anyerror!void {
        _ = self;
        _ = context;
    }
};
