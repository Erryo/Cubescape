//! Alles, was im Browser und auf Android anders funktioniert als auf dem Desktop:
//! Dateien, Speichern, Zeiger (Maus/Touch), Zurueck-Taste und Fenstergroesse.
const std = @import("std");
const builtin = @import("builtin");
const rl = @import("raylib");

pub const is_web = builtin.os.tag == .emscripten;
pub const is_android = builtin.abi.isAndroid();
pub const is_desktop = !is_web and !is_android;

// Implementiert in web/library.js und android/android.c
extern fn cs_save(key: [*]const u8, key_len: usize, data: [*]const u8, len: usize) void;
extern fn cs_load(key: [*]const u8, key_len: usize, buf: [*]u8, max: usize) usize;
extern fn cs_vibrate(ms: c_int) void;
extern fn cs_pointer(out: *[4]f32) void;
// Nur im Browser
extern fn cs_canvas_size(out: *[2]i32) void;
extern fn cs_ready() void;
// Nur auf Android
extern fn cs_init() void;
extern fn cs_back() c_int;
extern fn cs_leave() void;

const SaveDir = "save/";

/// Speichert einen kleinen Text: im Browser im localStorage, auf Android im Speicher der App, sonst in save/<key>.
pub fn save(key: []const u8, data: []const u8) void {
    if (!is_desktop) return cs_save(key.ptr, key.len, data.ptr, data.len);
    std.fs.cwd().makePath(SaveDir) catch return;
    var path: [64]u8 = undefined;
    const p = std.fmt.bufPrint(&path, SaveDir ++ "{s}", .{key}) catch return;
    std.fs.cwd().writeFile(.{ .sub_path = p, .data = data }) catch |err|
        std.log.err("Speichern von {s} fehlgeschlagen: {}", .{ p, err });
}

/// null, wenn es noch nichts Gespeichertes gibt.
pub fn load(key: []const u8, buf: []u8) ?[]u8 {
    if (!is_desktop) {
        const n = cs_load(key.ptr, key.len, buf.ptr, buf.len);
        return if (n == 0) null else buf[0..n];
    }
    var path: [64]u8 = undefined;
    const p = std.fmt.bufPrint(&path, SaveDir ++ "{s}", .{key}) catch return null;
    return std.fs.cwd().readFile(p, buf) catch null;
}

/// Kurzes Brummen am Handy, auf dem Desktop passiert nichts.
pub fn vibrate(ms: u32) void {
    if (!is_desktop) cs_vibrate(@intCast(ms));
}

pub const Pointer = struct {
    /// Pixel im Fenster
    pos: rl.Vector2 = .{ .x = -1, .y = -1 },
    down: bool = false,
    pressed: bool = false,
    released: bool = false,
    touch: bool = false,

    pub fn update(self: *Pointer) void {
        const was_down = self.down;
        if (!is_desktop) {
            var v: [4]f32 = undefined;
            cs_pointer(&v);
            self.pos = .{ .x = v[0], .y = v[1] };
            self.down = v[2] > 0;
            self.touch = v[3] > 0;
        } else {
            self.pos = rl.getMousePosition();
            self.down = rl.isMouseButtonDown(.left);
        }
        self.pressed = self.down and !was_down;
        self.released = !self.down and was_down;
    }
};

/// Direkt nachdem das Fenster offen ist.
pub fn init() void {
    if (is_android) cs_init();
}

/// Am Anfang jedes Bilds.
pub fn beginFrame() void {
    if (is_android) back = cs_back() != 0;
    if (!is_web) return;
    var size: [2]i32 = undefined;
    cs_canvas_size(&size);
    if (size[0] != rl.getScreenWidth() or size[1] != rl.getScreenHeight()) rl.setWindowSize(size[0], size[1]);
}

/// Sagt der Webseite, dass das erste Bild fertig ist.
pub fn ready() void {
    if (is_web) cs_ready();
}

/// Zurueck-Taste im Hauptmenue: die Android-App geht in den Hintergrund, sonst passiert nichts.
pub fn leave() void {
    if (is_android) cs_leave();
}

var back = false;

/// Escape oder die Zurueck-Taste von Android.
pub fn escapePressed() bool {
    return back or rl.isKeyPressed(.escape);
}

/// Textdatei aus assets/, mit rl.unloadFileText freigeben. null, wenn es sie nicht gibt.
pub fn loadText(path: [:0]const u8) ?[:0]u8 {
    // Dateien in einem APK sieht fileExists nicht
    if (!is_android and !rl.fileExists(path)) return null;
    const text = rl.cdef.LoadFileText(path.ptr);
    return if (text == null) null else std.mem.span(@as([*:0]u8, @ptrCast(text)));
}
