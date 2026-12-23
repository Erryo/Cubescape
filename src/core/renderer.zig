//! Zeichnet Farbe und Normalen in einem Durchgang. Danach kommen Himmel, Kanten, Leuchten
//! und die Unschaerfe am Bildrand dazu.
const std = @import("std");
const rl = @import("raylib");
const gl = rl.gl;
const platform = @import("platform.zig");
const icons = @import("icons.zig");
const Icon = icons.Icon;
const Theme = @import("theme.zig").Theme;
const Camera = @import("camera.zig").Camera;
const lvl = @import("level.zig");
const voxel = @import("voxel.zig");
const Builder = voxel.Builder;
const sceneries = @import("scenery.zig");
const Scenery = sceneries.Scenery;

const ShaderHeader = if (!platform.is_desktop)
    "#version 300 es\nprecision highp float;\nprecision highp int;\n"
else
    "#version 330 core\n";

pub const MaxBarriers = 4;

/// Wie der Shader eine Flaeche behandelt, siehe world.frag
pub const Kind = enum(u3) { board = 0, scenery = 1, water = 2, leaf = 4 };

pub const Fx = struct { detail: f32 = 0, dither: f32 = 0, glow: f32 = 0, kind: Kind = .board };

pub const Lamp = struct { pos: rl.Vector3 = .{ .x = 0, .y = -100, .z = 0 }, radius: f32 = 1, color: [3]f32 = .{ 0, 0, 0 } };

pub const Scene = struct {
    theme: *const Theme,
    time: f32,
    /// Mitte der Landschaft, von dort aus wird der Nebel dichter
    center: rl.Vector3 = .{ .x = 0, .y = 0, .z = 0 },
    player_inverse: rl.Matrix = @import("player.zig").Identity,
    player_half: rl.Vector3 = .{ .x = 0, .y = 0, .z = 0 },
    barriers: [MaxBarriers]rl.Vector3 = @splat(.{ .x = 0, .y = -100, .z = 0 }),
    lamps: [2]Lamp = .{ .{}, .{} },
    /// Unschaerfe oben und unten im Bild
    miniature: f32 = 0.75,
};

/// Hoechstens so viele Pixel auf der kurzen Seite, damit es auf Handys fluessig bleibt.
/// Ist das Geraet trotzdem zu langsam, geht es in Schritten bis MinShort herunter.
const MaxShort = 1080;
const MinShort = 480;

const White: voxel.Color = .{ 1, 1, 1 };

pub const Renderer = struct {
    world: rl.Shader,
    post: rl.Shader,
    blur: rl.Shader,
    material: rl.Material,
    cube: rl.Mesh,
    /// Spitze aus drei Voxelstufen
    spike: rl.Mesh,
    frame: rl.Mesh,
    /// Spielfeld: abgekantete Platte und der Fels darunter
    slab: rl.Mesh,
    rock: [4]rl.Mesh,
    icon: std.EnumArray(Icon, rl.Mesh),
    target: ?rl.RenderTexture = null,
    /// Verkleinerte Bilder: 0 und 1 fuer die Unschaerfe, 2 und 3 fuer das Leuchten
    small: [4]rl.RenderTexture = undefined,
    normals: rl.Texture2D = undefined,
    walls: rl.Texture2D,
    scenery: Scenery = .{},
    scenery_key: u64 = 0,
    scene: Scene = undefined,
    camera: *const Camera = undefined,
    window: [2]i32 = .{ 0, 0 },
    short: f32 = MaxShort,
    slow: f32 = 0,
    loc: Locations(&WorldUniforms),
    post_loc: Locations(&PostUniforms),
    blur_loc: Locations(&.{ "dir", "glowOnly" }),
    last_fx: ?Fx = null,

    const WorldUniforms = [_][:0]const u8{ "fx", "lightDir", "sunColor", "ambUp", "ambDown", "camPos", "camDir", "depthRange", "fog", "waterDeep", "waterShore", "waterGlow", "lampPos", "lampColor", "playerInverse", "playerHalf", "barriers", "wallMap", "skyTop", "skyMid", "skyLow", "skyFx" };
    const PostUniforms = [_][:0]const u8{ "normalMap", "blurMap", "glowMap", "texel", "outline", "camRight", "camUp", "camDir", "look", "aspect", "skyTop", "skyMid", "skyLow", "skyFx" };

    pub fn init() !Renderer {
        var r: Renderer = undefined;
        r.target = null;
        r.scenery = .{};
        r.scenery_key = 0;
        r.last_fx = null;
        r.short = MaxShort;
        r.slow = 0;
        r.world = try loadShader("assets/shaders/world.vert", "assets/shaders/world.frag");
        r.post = try loadShader(null, "assets/shaders/post.frag");
        r.blur = try loadShader(null, "assets/shaders/blur.frag");
        r.loc = locate(@TypeOf(r.loc), r.world);
        r.post_loc = locate(@TypeOf(r.post_loc), r.post);
        r.blur_loc = locate(@TypeOf(r.blur_loc), r.blur);

        r.material = try rl.loadMaterialDefault();
        r.material.shader = r.world;
        // Die Wandkarte haengt als Metalness-Map am Material, so bindet raylib sie bei jedem drawMesh
        r.world.locs[@intFromEnum(rl.ShaderLocationIndex.map_metalness)] = r.loc.wallMap;

        var pixels: [lvl.MaxCells * 4]u8 = @splat(0);
        r.walls = .{
            .id = gl.rlLoadTexture(&pixels, lvl.MaxSide, lvl.MaxSide, @intFromEnum(rl.PixelFormat.uncompressed_r8g8b8a8), 1),
            .width = lvl.MaxSide,
            .height = lvl.MaxSide,
            .mipmaps = 1,
            .format = .uncompressed_r8g8b8a8,
        };
        rl.setTextureFilter(r.walls, .point);
        r.material.maps[@intFromEnum(rl.MaterialMapIndex.metalness)].texture = r.walls;

        var b: Builder = .{};
        b.box(vec(-0.5, -0.5, -0.5), vec(0.5, 0.5, 0.5), White);
        r.cube = b.finish();
        b = .{};
        for ([_][3]f32{ .{ 0.15, 0, 0.14 }, .{ 0.09, 0.14, 0.30 }, .{ 0.035, 0.30, 0.46 } }) |s|
            b.box(vec(-s[0], s[1], -s[0]), vec(s[0], s[2], s[0]), White);
        r.spike = b.finish();
        b = .{};
        const o = 0.5;
        const i = 0.41;
        b.box(vec(-o, 0, -o), vec(o, 0.05, -i), White);
        b.box(vec(-o, 0, i), vec(o, 0.05, o), White);
        b.box(vec(-o, 0, -i), vec(-i, 0.05, i), White);
        b.box(vec(i, 0, -i), vec(o, 0.05, i), White);
        r.frame = b.finish();
        b = .{};
        b.box(vec(-0.5, -0.24, -0.5), vec(0.5, -0.05, 0.5), .{ 0.86, 0.86, 0.86 });
        b.box(vec(-0.455, -0.05, -0.455), vec(0.455, 0, 0.455), White);
        r.slab = b.finish();
        for (&r.rock, 0..) |*mesh, k| mesh.* = rockMesh(@intCast(k));
        for (std.enums.values(Icon)) |ic| r.icon.set(ic, iconMesh(ic));
        return r;
    }

    pub fn deinit(self: *Renderer) void {
        self.dropTarget();
        self.scenery.deinit();
        rl.unloadShader(self.world);
        rl.unloadShader(self.post);
        rl.unloadShader(self.blur);
        rl.unloadTexture(self.walls);
        for ([_]rl.Mesh{ self.cube, self.spike, self.frame, self.slab } ++ self.rock) |m| rl.unloadMesh(m);
        for (self.icon.values) |m| rl.unloadMesh(m);
    }

    /// Einmal pro Bild. Laeuft das Spiel laenger unter 45 Bildern pro Sekunde, wird die 3D-Welt groeber gerechnet.
    pub fn tune(self: *Renderer, dt: f32) void {
        self.slow = std.math.clamp(self.slow + if (dt > 1.0 / 45.0) dt else -dt * 1.5, 0, 2);
        if (self.slow < 1.2 or self.short <= MinShort) return;
        self.short = @max(MinShort, @min(self.short, @as(f32, @floatFromInt(@min(self.window[0], self.window[1])))) * 0.8);
        self.slow = 0;
    }

    /// Baut die Landschaft nur neu, wenn sie sich geaendert hat.
    pub fn useScenery(self: *Renderer, look: @import("theme.zig").Look, cells: []const rl.Vector3, seed: i32) void {
        var h = std.hash.Wyhash.init(@intCast(@as(u32, @bitCast(seed))));
        h.update(std.mem.asBytes(&look));
        for (cells) |c| h.update(std.mem.asBytes(&[2]f32{ c.x, c.z }));
        const key = h.final() | 1;
        if (key == self.scenery_key) return;
        self.scenery.deinit();
        self.scenery = sceneries.build(look, cells, seed);
        self.scenery_key = key;
    }

    /// Weltkoordinate = Feldkoordinate, Oberkante des Bodens ist y = 0.
    pub fn setWalls(self: *Renderer, is_wall: *const std.StaticBitSet(lvl.MaxCells)) void {
        var pixels: [lvl.MaxCells * 4]u8 = @splat(0);
        for (0..lvl.MaxCells) |i| {
            if (is_wall.isSet(i)) pixels[i * 4] = 255;
        }
        rl.updateTexture(self.walls, &pixels);
    }

    pub fn begin(self: *Renderer, width: i32, height: i32, camera: *const Camera, scene: Scene) !void {
        const shrink = @min(1.0, self.short / @as(f32, @floatFromInt(@min(width, height))));
        self.window = .{ width, height };
        try self.resize(@intFromFloat(@round(@as(f32, @floatFromInt(width)) * shrink)), @intFromFloat(@round(@as(f32, @floatFromInt(height)) * shrink)));
        self.scene = scene;
        self.camera = camera;
        rl.beginTextureMode(self.target.?);
        gl.rlActiveDrawBuffers(2);
        // Alpha 1 im Normalenbild heisst: hier ist nichts, also Himmel
        rl.clearBackground(.white);
        rl.beginMode3D(camera.camera);
        gl.rlDisableColorBlend();

        const t = scene.theme;
        const l = &self.loc;
        const s = self.world;
        const range = [2]f32{ @max(0.5, camera.distance - 13), camera.distance + 15 };
        const sun = rgb(t.sun);
        const p = t.sun_power;
        rl.setShaderValue(s, l.lightDir, &sceneries.Light, .vec3);
        rl.setShaderValue(s, l.sunColor, &[3]f32{ sun[0] * p, sun[1] * p, sun[2] * p }, .vec3);
        rl.setShaderValue(s, l.ambUp, &rgb(t.amb_up), .vec3);
        rl.setShaderValue(s, l.ambDown, &rgb(t.amb_down), .vec3);
        rl.setShaderValue(s, l.camPos, &camera.camera.position, .vec3);
        rl.setShaderValue(s, l.camDir, &camera.direction(), .vec3);
        rl.setShaderValue(s, l.depthRange, &range, .vec2);
        rl.setShaderValue(s, l.fog, &[4]f32{ scene.center.x, 16, scene.center.z, 29 }, .vec4);
        rl.setShaderValue(s, l.waterDeep, &rgb(t.water_deep), .vec3);
        rl.setShaderValue(s, l.waterShore, &rgb(t.water_shore), .vec3);
        rl.setShaderValue(s, l.waterGlow, &t.water_glow, .float);
        var lamp_pos: [2][4]f32 = undefined;
        var lamp_color: [2][3]f32 = undefined;
        for (scene.lamps, &lamp_pos, &lamp_color) |lamp, *at, *c| {
            at.* = .{ lamp.pos.x, lamp.pos.y, lamp.pos.z, lamp.radius };
            c.* = lamp.color;
        }
        rl.setShaderValueV(s, l.lampPos, &lamp_pos, .vec4, 2);
        rl.setShaderValueV(s, l.lampColor, &lamp_color, .vec3, 2);
        rl.setShaderValueMatrix(s, l.playerInverse, scene.player_inverse);
        rl.setShaderValue(s, l.playerHalf, &scene.player_half, .vec3);
        rl.setShaderValueV(s, l.barriers, &scene.barriers, .vec3, MaxBarriers);
        self.setSky(s, l);
        self.last_fx = null;
    }

    fn setSky(self: *Renderer, shader: rl.Shader, l: anytype) void {
        const t = self.scene.theme;
        rl.setShaderValue(shader, l.skyTop, &rgb(t.sky_top), .vec3);
        rl.setShaderValue(shader, l.skyMid, &rgb(t.sky_mid), .vec3);
        rl.setShaderValue(shader, l.skyLow, &rgb(t.sky_bottom), .vec3);
        rl.setShaderValue(shader, l.skyFx, &[4]f32{ t.stars, t.aurora, t.disc, self.scene.time }, .vec4);
    }

    pub fn draw(self: *Renderer, mesh: rl.Mesh, transform: rl.Matrix, color: rl.Color, fx: Fx) void {
        if (self.last_fx == null or !std.meta.eql(fx, self.last_fx.?)) {
            const v = [4]f32{ fx.detail, fx.dither, fx.glow, @floatFromInt(@intFromEnum(fx.kind)) };
            rl.setShaderValue(self.world, self.loc.fx, &v, .vec4);
            self.last_fx = fx;
        }
        self.material.maps[@intFromEnum(rl.MaterialMapIndex.albedo)].color = color;
        rl.drawMesh(mesh, self.material, transform);
    }

    /// Quader mit Mittelpunkt und Groesse
    pub fn box(self: *Renderer, center: rl.Vector3, size: rl.Vector3, color: rl.Color, fx: Fx) void {
        self.draw(self.cube, rl.Matrix.scale(size.x, size.y, size.z).multiply(.translate(center.x, center.y, center.z)), color, fx);
    }

    /// Beendet die 3D-Welt und zeichnet sie fertig bearbeitet in das aktuelle Fenster.
    pub fn end(self: *Renderer) void {
        rl.endMode3D();
        gl.rlActiveDrawBuffers(1);
        rl.endTextureMode();

        const t = self.target.?;
        const w: f32 = @floatFromInt(t.texture.width);
        const h: f32 = @floatFromInt(t.texture.height);
        const sw: f32 = @floatFromInt(self.small[0].texture.width);
        const sh: f32 = @floatFromInt(self.small[0].texture.height);
        self.pass(t.texture, self.small[1], .{ 1 / sw, 0 }, false);
        self.pass(self.small[1].texture, self.small[0], .{ 0, 1 / sh }, false);
        self.pass(t.texture, self.small[3], .{ 1.3 / sw, 0 }, true);
        self.pass(self.small[3].texture, self.small[2], .{ 0, 1.3 / sh }, false);
        self.pass(self.small[2].texture, self.small[3], .{ 3.2 / sw, 0 }, false);
        self.pass(self.small[3].texture, self.small[2], .{ 0, 3.2 / sh }, false);

        const l = &self.post_loc;
        const s = self.post;
        const theme = self.scene.theme;
        const px = @max(1.0, @min(w, h) / 900.0);
        rl.setShaderValue(s, l.texel, &[2]f32{ px / w, px / h }, .vec2);
        rl.setShaderValue(s, l.outline, &rgb(theme.outline), .vec3);
        rl.setShaderValue(s, l.look, &[4]f32{ theme.bloom, if (theme.look == .studio) 0 else self.scene.miniature, if (theme.look == .studio) 0 else 0.32, 0 }, .vec4);
        rl.setShaderValue(s, l.aspect, &(w / h), .float);
        const dir = self.camera.direction();
        const right = dir.crossProduct(.{ .x = 0, .y = 1, .z = 0 }).normalize();
        const up = right.crossProduct(dir);
        const tan = @tan(std.math.degreesToRadians(self.camera.camera.fovy) / 2);
        rl.setShaderValue(s, l.camDir, &dir, .vec3);
        rl.setShaderValue(s, l.camRight, &right.scale(tan * w / h), .vec3);
        rl.setShaderValue(s, l.camUp, &up.scale(tan), .vec3);
        self.setSky(s, l);
        gl.rlEnableColorBlend();
        rl.beginShaderMode(s);
        rl.setShaderValueTexture(s, l.normalMap, self.normals);
        rl.setShaderValueTexture(s, l.blurMap, self.small[0].texture);
        rl.setShaderValueTexture(s, l.glowMap, self.small[2].texture);
        rl.drawTexturePro(t.texture, .{ .x = 0, .y = 0, .width = w, .height = -h }, .{ .x = 0, .y = 0, .width = @floatFromInt(self.window[0]), .height = @floatFromInt(self.window[1]) }, .{ .x = 0, .y = 0 }, 0, .white);
        rl.endShaderMode();
    }

    fn pass(self: *Renderer, from: rl.Texture2D, to: rl.RenderTexture, dir: [2]f32, glow_only: bool) void {
        rl.beginTextureMode(to);
        // Im Alphakanal steht das Leuchten, er darf nicht zum Mischen benutzt werden
        gl.rlDisableColorBlend();
        const only: f32 = if (glow_only) 1 else 0;
        rl.setShaderValue(self.blur, self.blur_loc.dir, &dir, .vec2);
        rl.setShaderValue(self.blur, self.blur_loc.glowOnly, &only, .float);
        rl.beginShaderMode(self.blur);
        rl.drawTexturePro(from, .{ .x = 0, .y = 0, .width = @floatFromInt(from.width), .height = @floatFromInt(-from.height) }, .{ .x = 0, .y = 0, .width = @floatFromInt(to.texture.width), .height = @floatFromInt(to.texture.height) }, .{ .x = 0, .y = 0 }, 0, .white);
        rl.endShaderMode();
        gl.rlEnableColorBlend();
        rl.endTextureMode();
    }

    fn resize(self: *Renderer, width: i32, height: i32) !void {
        if (self.target) |t| if (t.texture.width == width and t.texture.height == height) return;
        self.dropTarget();
        const t = try rl.loadRenderTexture(width, height);
        rl.setTextureFilter(t.texture, .bilinear);
        rl.setTextureWrap(t.texture, .clamp);
        self.normals = .{
            .id = gl.rlLoadTexture(null, width, height, @intFromEnum(rl.PixelFormat.uncompressed_r8g8b8a8), 1),
            .width = width,
            .height = height,
            .mipmaps = 1,
            .format = .uncompressed_r8g8b8a8,
        };
        rl.setTextureFilter(self.normals, .bilinear);
        rl.setTextureWrap(self.normals, .clamp);
        gl.rlFramebufferAttach(t.id, self.normals.id, @intFromEnum(gl.rlFramebufferAttachType.rl_attachment_color_channel1), @intFromEnum(gl.rlFramebufferAttachTextureType.rl_attachment_texture2d), 0);
        for (&self.small) |*s| {
            s.* = try rl.loadRenderTexture(@divTrunc(width, 4), @divTrunc(height, 4));
            rl.setTextureFilter(s.texture, .bilinear);
            rl.setTextureWrap(s.texture, .clamp);
        }
        self.target = t;
    }

    fn dropTarget(self: *Renderer) void {
        const t = self.target orelse return;
        rl.unloadTexture(self.normals);
        rl.unloadRenderTexture(t);
        for (self.small) |s| rl.unloadRenderTexture(s);
        self.target = null;
    }
};

/// Ein Feld pro Uniform, das genauso heisst wie im Shader.
fn Locations(comptime names: []const [:0]const u8) type {
    var fields: [names.len]std.builtin.Type.StructField = undefined;
    for (names, &fields) |name, *f| f.* = .{ .name = name, .type = i32, .default_value_ptr = null, .is_comptime = false, .alignment = @alignOf(i32) };
    return @Type(.{ .@"struct" = .{ .layout = .auto, .fields = &fields, .decls = &.{}, .is_tuple = false } });
}

fn locate(comptime T: type, shader: rl.Shader) T {
    var out: T = undefined;
    inline for (std.meta.fields(T)) |f| @field(out, f.name) = rl.getShaderLocation(shader, f.name);
    return out;
}

fn vec(x: f32, y: f32, z: f32) rl.Vector3 {
    return .{ .x = x, .y = y, .z = z };
}

/// Der Fels unter einem Spielfeld wird nach unten schmaler.
fn rockMesh(variant: i32) rl.Mesh {
    var b: Builder = .{};
    const layers: usize = 3 + @as(usize, @intCast(@mod(variant, 2)));
    for (0..layers) |k| {
        const f: f32 = @floatFromInt(k);
        const shade = 1 - 0.13 * f;
        const in = 0.03 + 0.105 * f + 0.05 * voxel.hash(variant, @intCast(k), 2);
        const slip = (voxel.hash(variant, @intCast(k), 9) - 0.5) * 0.10 * f;
        const y = -0.24 - 0.26 * f;
        b.box(vec(-0.5 + in + slip, y - 0.26, -0.5 + in), vec(0.5 - in + slip, y, 0.5 - in), .{ shade, shade, shade });
    }
    return b.finish();
}

fn rgb(c: rl.Color) [3]f32 {
    return .{ @as(f32, @floatFromInt(c.r)) / 255, @as(f32, @floatFromInt(c.g)) / 255, @as(f32, @floatFromInt(c.b)) / 255 };
}

/// Die Shader haben keine #version-Zeile, weil Browser und Desktop verschiedene brauchen.
fn loadShader(vert: ?[:0]const u8, frag: [:0]const u8) !rl.Shader {
    const gpa = std.heap.c_allocator;
    const body = platform.loadText(frag) orelse return error.ShaderMissing;
    defer rl.unloadFileText(body);
    // Weltshader und Nachbearbeitung brauchen denselben Himmel
    const sky = platform.loadText("assets/shaders/sky.glsl") orelse return error.ShaderMissing;
    defer rl.unloadFileText(sky);
    const fs = try std.mem.concatWithSentinel(gpa, u8, &.{ ShaderHeader, sky, body }, 0);
    defer gpa.free(fs);
    if (vert) |v| {
        const vs = try shaderText(gpa, v);
        defer gpa.free(vs);
        return rl.loadShaderFromMemory(vs, fs);
    }
    return rl.loadShaderFromMemory(null, fs);
}

fn shaderText(gpa: std.mem.Allocator, path: [:0]const u8) ![:0]u8 {
    const text = platform.loadText(path) orelse return error.ShaderMissing;
    defer rl.unloadFileText(text);
    return std.mem.concatWithSentinel(gpa, u8, &.{ ShaderHeader, text }, 0);
}

/// Voxelbild von 1x1 Groesse, liegt flach auf y = 0. Die erste Zeile zeigt nach Norden.
fn iconMesh(icon: Icon) rl.Mesh {
    var b: Builder = .{};
    const s = 1.0 / @as(f32, icons.Size);
    for (icon.rows(), 0..) |row, y| {
        var x: usize = 0;
        while (x < icons.Size) : (x += 1) {
            if (row[x] != '#') continue;
            const start = x;
            while (x < icons.Size and row[x] == '#') x += 1;
            // Zeilen gehen nach +x (Sueden), Spalten nach -z (Osten)
            const x0 = @as(f32, @floatFromInt(y)) * s - 0.5;
            const z1 = 0.5 - @as(f32, @floatFromInt(start)) * s;
            const z0 = 0.5 - @as(f32, @floatFromInt(x)) * s;
            b.box(.{ .x = x0, .y = 0, .z = z0 }, .{ .x = x0 + s, .y = 1, .z = z1 }, White);
        }
    }
    return b.finish();
}
