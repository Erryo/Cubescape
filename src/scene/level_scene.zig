const std = @import("std");
const rl = @import("raylib");
const SceneContext = @import("context.zig").SceneContext;
const GlobalState = @import("../global_state.zig");
const catalog = @import("../core/catalog.zig");
const platform = @import("../core/platform.zig");
const theme = @import("../core/theme.zig");
const Camera = @import("../core/camera.zig").Camera;
const World = @import("../core/world.zig").World;

/// Levelauswahl: eine Seite pro Ebene.
pub const LevelScene = struct {
    camera: Camera,
    preview: World,
    selected: usize,
    /// Im Demo darf man gesperrte Ebenen trotzdem oeffnen
    open_all: bool,

    pub fn onStartup(self: *LevelScene, context: *SceneContext) anyerror!void {
        _ = context;
        self.open_all = false;
        self.camera = .{};
        GlobalState.ui.resetFocus();
        self.showStage();
    }

    fn showStage(self: *LevelScene) void {
        const stage = GlobalState.stage;
        GlobalState.ui.colors = catalog.stages[stage].theme;
        // Als Vorschau das naechste Level, das noch nicht geschafft ist
        self.selected = stage * catalog.PerStage;
        for (0..catalog.PerStage) |i| {
            if (GlobalState.progress.best[stage * catalog.PerStage + i] == 0) {
                self.selected = stage * catalog.PerStage + i;
                break;
            }
        }
        self.showLevel(self.selected);
        self.camera.snap(self.goal());
    }

    fn showLevel(self: *LevelScene, i: usize) void {
        self.selected = i;
        self.preview = .init(catalog.levels[i], catalog.stages[i / catalog.PerStage].theme, null);
    }

    fn goal(self: *LevelScene) Camera.Goal {
        const ui = &GlobalState.ui;
        const l = &self.preview.level;
        const span: f32 = @floatFromInt(@max(l.width, l.length));
        var target: rl.Vector3 = .{ .x = (@as(f32, @floatFromInt(l.width)) - 1) / 2, .y = 0, .z = (@as(f32, @floatFromInt(l.length)) - 1) / 2 };
        if (ui.portrait()) {
            const d = Camera.fit(span * 1.5, span * 3.0, ui.w / ui.h);
            target.x += d * 0.17;
            target.z += d * 0.10;
            return .{ .target = target, .distance = d };
        }
        const d = Camera.fit(span * 3.0, span * 1.55, ui.w / ui.h);
        // Nach rechts schieben: das Level steht links von der Bildmitte
        target.x += d * 0.075;
        target.z -= d * 0.13;
        return .{ .target = target, .distance = d };
    }

    pub fn onUpdate(self: *LevelScene, context: *SceneContext, delta_time: f32) anyerror!void {
        const ui = &GlobalState.ui;
        const progress = &GlobalState.progress;
        const stage = GlobalState.stage;
        const info = catalog.stages[stage];
        const open = progress.unlocked(stage) or self.open_all;

        self.preview.update(delta_time);
        self.camera.follow(self.goal(), delta_time);
        try self.preview.draw(&GlobalState.renderer, &self.camera, rl.getScreenWidth(), rl.getScreenHeight());

        ui.navigate();
        ui.beginDraw();
        defer ui.endDraw();
        const portrait = ui.portrait();
        const m: f32 = 48;
        if (ui.button(.{ .x = m, .y = m, .width = 104, .height = 104 }, "", .{ .icon = .back }) or platform.escapePressed())
            try context.switchTo(.menu);

        const total = progress.total();
        ui.icon(.crown, ui.w - m - 54, m + 26, 54, theme.gold);
        ui.print("{d}", .{total}, ui.w - m - 70, m + 26, 54, ui.colors.ink, .right);

        // Kopf: Ebene wechseln
        const area_w = if (portrait) ui.w - 2 * m else @min(900, ui.w * 0.47);
        const area_x = if (portrait) m else ui.w - area_w - m - 10;
        const cell_gap = 30;
        const cols = 3;
        const cell_w = (area_w - (cols - 1) * cell_gap) / cols;
        const cell_h: f32 = 250;
        const grid_h = 2 * cell_h + cell_gap;
        const grid_y = if (portrait) ui.h - grid_h - 90 else (ui.h - grid_h) / 2 + 90;
        const head_y = grid_y - 175;

        if (ui.button(.{ .x = area_x, .y = head_y, .width = 104, .height = 104 }, "", .{ .icon = .back, .disabled = stage == 0 })) self.changeStage(stage - 1);
        if (ui.button(.{ .x = area_x + area_w - 104, .y = head_y, .width = 104, .height = 104 }, "", .{ .icon = .next, .disabled = stage + 1 == catalog.stages.len })) self.changeStage(stage + 1);
        if (stage != GlobalState.stage) return;
        ui.print("Ebene {d}", .{stage + 1}, area_x + area_w / 2, head_y - 8, 40, theme.alpha(ui.colors.ink, 0.65), .center);
        ui.text(info.name, area_x + area_w / 2, head_y + 32, 76, ui.colors.ink, .center);

        if (!open) {
            const r: rl.Rectangle = .{ .x = area_x, .y = grid_y, .width = area_w, .height = grid_h - 10 };
            ui.panel(r);
            const c = area_x + area_w / 2;
            ui.icon(.lock, c - 55, grid_y + 50, 110, ui.colors.ink);
            ui.print("Noch {d} Kronen", .{info.needs - total}, c, grid_y + 190, 60, ui.colors.ink, .center);
            ui.print("Ab {d} Kronen geht es hier weiter.", .{info.needs}, c, grid_y + 265, 40, theme.alpha(ui.colors.ink, 0.7), .center);
            if (ui.button(.{ .x = c - 270, .y = grid_y + 360, .width = 540, .height = 100 }, "Demo: trotzdem öffnen", .{ .size = 42 })) self.open_all = true;
            return;
        }

        for (0..catalog.PerStage) |k| {
            const i = stage * catalog.PerStage + k;
            const r: rl.Rectangle = .{
                .x = area_x + @as(f32, @floatFromInt(k % cols)) * (cell_w + cell_gap),
                .y = grid_y + @as(f32, @floatFromInt(k / cols)) * (cell_h + cell_gap),
                .width = cell_w,
                .height = cell_h - 12,
            };
            const done = progress.crowns(i);
            const hover = rl.checkCollisionPointRec(ui.pos, r) and !ui.pointer.touch;
            const focus = ui.focus_visible and ui.focus == ui.buttons;
            if ((hover or focus) and self.selected != i) self.showLevel(i);
            if (ui.button(r, "", .{ .active = self.selected == i and !ui.pointer.touch })) {
                GlobalState.audio.play(.click, 1);
                GlobalState.playing = .{ .catalog = i };
                try context.switchTo(.game);
            }
            const dy: f32 = if (self.selected == i and !ui.pointer.touch) 9 else 0;
            const cx = r.x + r.width / 2;
            ui.print("{d}", .{k + 1}, cx, r.y + 22 + dy, 84, ui.colors.ink, .center);
            const name_size: f32 = 32;
            const h = ui.paragraph(catalog.levels[i].name(), cx, 0, r.width - 24, name_size, ui.colors.ink, .center, false);
            _ = ui.paragraph(catalog.levels[i].name(), cx, r.y + 135 - h / 2 + 5 + dy, r.width - 24, name_size, theme.alpha(ui.colors.ink, 0.8), .center, true);
            ui.crowns(done, cx, r.y + r.height - 60 + dy, 36, .center);
        }
    }

    fn changeStage(self: *LevelScene, stage: usize) void {
        GlobalState.audio.play(.click, 1);
        GlobalState.stage = stage;
        self.open_all = false;
        self.showStage();
    }

    pub fn onCleanup(self: *LevelScene, context: *SceneContext) anyerror!void {
        _ = self;
        _ = context;
    }
};
