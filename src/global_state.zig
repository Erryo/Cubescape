// Alle Scenen können auf Variablen hier drinnen zugreifen
const std = @import("std");
const Ui = @import("ui/ui.zig").Ui;
const Renderer = @import("core/renderer.zig").Renderer;
const Audio = @import("core/audio.zig").Audio;
const Progress = @import("core/progress.zig").Progress;
const Level = @import("core/level.zig").Level;
const skins = @import("core/skins.zig");
const Keybinds = @import("scene/keybinds.zig");

pub var ui: Ui = undefined;
pub var renderer: Renderer = undefined;
pub var audio: Audio = undefined;
pub var progress: Progress = .{};
pub var game_binds: Keybinds.BindList = undefined;

/// Was die Spielszene laden soll
pub const Playing = union(enum) {
    catalog: usize,
    /// Das selbst gebaute Level aus dem Editor
    custom,
};
pub var playing: Playing = .{ .catalog = 0 };
pub var custom_level: Level = .{};
/// Ebene, die in der Levelauswahl zuletzt offen war
pub var stage: usize = 0;
/// Kommt gerade aus einem Level zurueck auf die Karte
pub var returning: bool = false;
pub var quit: bool = false;

/// Der ausgewaehlte Spielstein
pub fn skin() *const skins.Skin {
    return &skins.all[@min(progress.skin, skins.all.len - 1)];
}
