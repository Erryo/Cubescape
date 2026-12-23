//! Zeichnet Farbe und Normalen in einem Durchgang und legt danach die Kanten darueber.
const std = @import("std");
const rl = @import("raylib");
const gl = rl.gl;
const platform = @import("platform.zig");
const icons = @import("icons.zig");
const Icon = icons.Icon;
const Theme = @import("theme.zig").Theme;
const Camera = @import("camera.zig").Camera;
const lvl = @import("level.zig");

const ShaderHeader = if (platform.is_web)
    "#version 300 es\nprecision highp float;\nprecision highp int;\n"
else
    "#version 330 core\n";

pub const MaxBarriers = 4;

pub const Fx = struct { lines: f32 = 0, dither: f32 = 0, glow: f32 = 0 };

pub const Shadows = struct {
    player_inverse: rl.Matrix,
    player_half: rl.Vector3,
    barriers: [MaxBarriers]rl.Vector3 = @splat(.{ .x = 0, .y = -100, .z = 0 }),
};

pub const Renderer = struct {
    world: rl.Shader,
    post: rl.Shader,
    material: rl.Material,
    cube: rl.Mesh,
    /// Spitze aus drei Voxelstufen
    spike: rl.Mesh,
    frame: rl.Mesh,
    icon: std.EnumArray(Icon, rl.Mesh),
    target: ?rl.RenderTexture = null,
    normals: rl.Texture2D = undefined,
    walls: rl.Texture2D,
    loc: struct { fx: i32, light: i32, cam_pos: i32, cam_dir: i32, depth: i32, inverse: i32, half: i32, barriers: i32, walls: i32 },
    post_loc: struct { normals: i32, texel: i32, top: i32, bottom: i32, outline: i32 },
    last_fx: Fx = .{ .lines = -1 },

    pub fn init() !Renderer {
        var r: Renderer = undefined;
        r.target = null;
        r.world = try loadShader("assets/shaders/world.vert", "assets/shaders/world.frag");
        r.post = try loadShader(null, "assets/shaders/post.frag");
        inline for (.{ .{ "fx", "fx" }, .{ "light", "lightDir" }, .{ "cam_pos", "camPos" }, .{ "cam_dir", "camDir" }, .{ "depth", "depthRange" }, .{ "inverse", "playerInverse" }, .{ "half", "playerHalf" }, .{ "barriers", "barriers" }, .{ "walls", "wallMap" } }) |l|
            @field(r.loc, l[0]) = rl.getShaderLocation(r.world, l[1]);
        inline for (.{ .{ "normals", "normalMap" }, .{ "texel", "texel" }, .{ "top", "skyTop" }, .{ "bottom", "skyBottom" }, .{ "outline", "outline" } }) |l|
            @field(r.post_loc, l[0]) = rl.getShaderLocation(r.post, l[1]);

        r.material = try rl.loadMaterialDefault();
        r.material.shader = r.world;
        // Die Wandkarte haengt als Metalness-Map am Material, so bindet raylib sie bei jedem drawMesh
        r.world.locs[@intFromEnum(rl.ShaderLocationIndex.map_metalness)] = r.loc.walls;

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
        b.box(.{ -0.5, -0.5, -0.5 }, .{ 0.5, 0.5, 0.5 });
        r.cube = b.finish();
        b = .{};
        for ([_][3]f32{ .{ 0.15, 0, 0.14 }, .{ 0.09, 0.14, 0.30 }, .{ 0.035, 0.30, 0.46 } }) |s|
            b.box(.{ -s[0], s[1], -s[0] }, .{ s[0], s[2], s[0] });
        r.spike = b.finish();
        b = .{};
        const o = 0.5;
        const i = 0.41;
        b.box(.{ -o, 0, -o }, .{ o, 0.05, -i });
        b.box(.{ -o, 0, i }, .{ o, 0.05, o });
        b.box(.{ -o, 0, -i }, .{ -i, 0.05, i });
        b.box(.{ i, 0, -i }, .{ o, 0.05, i });
        r.frame = b.finish();
        for (std.enums.values(Icon)) |ic| r.icon.set(ic, iconMesh(ic));
        return r;
    }

    pub fn deinit(self: *Renderer) void {
        self.dropTarget();
        rl.unloadShader(self.world);
        rl.unloadShader(self.post);
        rl.unloadTexture(self.walls);
        rl.unloadMesh(self.cube);
        rl.unloadMesh(self.spike);
        rl.unloadMesh(self.frame);
        for (self.icon.values) |m| rl.unloadMesh(m);
    }

    /// Weltkoordinate = Feldkoordinate, Oberkante des Bodens ist y = 0.
    pub fn setWalls(self: *Renderer, is_wall: *const std.StaticBitSet(lvl.MaxCells)) void {
        var pixels: [lvl.MaxCells * 4]u8 = @splat(0);
        for (0..lvl.MaxCells) |i| {
            if (is_wall.isSet(i)) pixels[i * 4] = 255;
        }
        rl.updateTexture(self.walls, &pixels);
    }

    pub fn begin(self: *Renderer, width: i32, height: i32, camera: *const Camera, shadows: Shadows) !void {
        try self.resize(width, height);
        const t = self.target.?;
        rl.beginTextureMode(t);
        gl.rlActiveDrawBuffers(2);
        // Alpha 1 im Normalenbild heisst: hier ist nichts, also Himmel
        rl.clearBackground(.white);
        rl.beginMode3D(camera.camera);
        gl.rlDisableColorBlend();

        const light = (rl.Vector3{ .x = -0.42, .y = 1, .z = 0.62 }).normalize();
        const dir = camera.direction();
        const range = [2]f32{ @max(0.5, camera.distance - 13), camera.distance + 15 };
        rl.setShaderValue(self.world, self.loc.light, &light, .vec3);
        rl.setShaderValue(self.world, self.loc.cam_pos, &camera.camera.position, .vec3);
        rl.setShaderValue(self.world, self.loc.cam_dir, &dir, .vec3);
        rl.setShaderValue(self.world, self.loc.depth, &range, .vec2);
        rl.setShaderValueMatrix(self.world, self.loc.inverse, shadows.player_inverse);
        rl.setShaderValue(self.world, self.loc.half, &shadows.player_half, .vec3);
        rl.setShaderValueV(self.world, self.loc.barriers, &shadows.barriers, .vec3, MaxBarriers);
        self.last_fx = .{ .lines = -1 };
    }

    pub fn draw(self: *Renderer, mesh: rl.Mesh, transform: rl.Matrix, color: rl.Color, fx: Fx) void {
        if (!std.meta.eql(fx, self.last_fx)) {
            const v = [3]f32{ fx.lines, fx.dither, fx.glow };
            rl.setShaderValue(self.world, self.loc.fx, &v, .vec3);
            self.last_fx = fx;
        }
        self.material.maps[@intFromEnum(rl.MaterialMapIndex.albedo)].color = color;
        rl.drawMesh(mesh, self.material, transform);
    }

    /// Quader mit Mittelpunkt und Groesse
    pub fn box(self: *Renderer, center: rl.Vector3, size: rl.Vector3, color: rl.Color, fx: Fx) void {
        self.draw(self.cube, rl.Matrix.scale(size.x, size.y, size.z).multiply(.translate(center.x, center.y, center.z)), color, fx);
    }

    /// Beendet die 3D-Welt und zeichnet sie mit Kanten in das aktuelle Fenster.
    pub fn end(self: *Renderer, theme: *const Theme) void {
        rl.endMode3D();
        gl.rlEnableColorBlend();
        gl.rlActiveDrawBuffers(1);
        rl.endTextureMode();

        const t = self.target.?;
        const w: f32 = @floatFromInt(t.texture.width);
        const h: f32 = @floatFromInt(t.texture.height);
        const px = @max(1.0, @min(w, h) / 900.0);
        const texel = [2]f32{ px / w, px / h };
        rl.setShaderValue(self.post, self.post_loc.texel, &texel, .vec2);
        rl.setShaderValue(self.post, self.post_loc.top, &rgb(theme.sky_top), .vec3);
        rl.setShaderValue(self.post, self.post_loc.bottom, &rgb(theme.sky_bottom), .vec3);
        rl.setShaderValue(self.post, self.post_loc.outline, &rgb(theme.outline), .vec3);
        rl.beginShaderMode(self.post);
        rl.setShaderValueTexture(self.post, self.post_loc.normals, self.normals);
        rl.drawTextureRec(t.texture, .{ .x = 0, .y = 0, .width = w, .height = -h }, .{ .x = 0, .y = 0 }, .white);
        rl.endShaderMode();
    }

    fn resize(self: *Renderer, width: i32, height: i32) !void {
        if (self.target) |t| if (t.texture.width == width and t.texture.height == height) return;
        self.dropTarget();
        const t = try rl.loadRenderTexture(width, height);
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
        self.target = t;
    }

    fn dropTarget(self: *Renderer) void {
        const t = self.target orelse return;
        rl.unloadTexture(self.normals);
        rl.unloadRenderTexture(t);
        self.target = null;
    }
};

fn rgb(c: rl.Color) [3]f32 {
    return .{ @as(f32, @floatFromInt(c.r)) / 255, @as(f32, @floatFromInt(c.g)) / 255, @as(f32, @floatFromInt(c.b)) / 255 };
}

/// Die Shader haben keine #version-Zeile, weil Browser und Desktop verschiedene brauchen.
fn loadShader(vert: ?[:0]const u8, frag: [:0]const u8) !rl.Shader {
    const gpa = std.heap.c_allocator;
    const fs = try shaderText(gpa, frag);
    defer gpa.free(fs);
    if (vert) |v| {
        const vs = try shaderText(gpa, v);
        defer gpa.free(vs);
        return rl.loadShaderFromMemory(vs, fs);
    }
    return rl.loadShaderFromMemory(null, fs);
}

fn shaderText(gpa: std.mem.Allocator, path: [:0]const u8) ![:0]u8 {
    if (!rl.fileExists(path)) return error.ShaderMissing;
    const text = rl.loadFileText(path);
    defer rl.unloadFileText(text);
    return std.mem.concatWithSentinel(gpa, u8, &.{ ShaderHeader, text }, 0);
}

/// Baut ein Mesh aus achsenparallelen Quadern.
const Builder = struct {
    const MaxBoxes = 80;
    const Verts = MaxBoxes * 36;
    pos: [Verts * 3]f32 = undefined,
    nrm: [Verts * 3]f32 = undefined,
    n: usize = 0,

    fn box(self: *Builder, lo: [3]f32, hi: [3]f32) void {
        for (0..3) |axis| for (0..2) |side| {
            const u = (axis + 1) % 3;
            const v = (axis + 2) % 3;
            // Ecken gegen den Uhrzeigersinn, von aussen gesehen
            const order = if (side == 1) [6][2]u1{ .{ 0, 0 }, .{ 1, 0 }, .{ 1, 1 }, .{ 0, 0 }, .{ 1, 1 }, .{ 0, 1 } } else [6][2]u1{ .{ 0, 0 }, .{ 1, 1 }, .{ 1, 0 }, .{ 0, 0 }, .{ 0, 1 }, .{ 1, 1 } };
            for (order) |o| {
                var p: [3]f32 = undefined;
                p[axis] = if (side == 1) hi[axis] else lo[axis];
                p[u] = if (o[0] == 1) hi[u] else lo[u];
                p[v] = if (o[1] == 1) hi[v] else lo[v];
                var normal: [3]f32 = @splat(0);
                normal[axis] = if (side == 1) 1 else -1;
                @memcpy(self.pos[self.n * 3 ..][0..3], &p);
                @memcpy(self.nrm[self.n * 3 ..][0..3], &normal);
                self.n += 1;
            }
        };
    }

    fn finish(self: *Builder) rl.Mesh {
        var mesh = std.mem.zeroes(rl.Mesh);
        mesh.vertexCount = @intCast(self.n);
        mesh.triangleCount = @intCast(self.n / 3);
        mesh.vertices = copy(self.pos[0 .. self.n * 3]);
        mesh.normals = copy(self.nrm[0 .. self.n * 3]);
        rl.uploadMesh(&mesh, false);
        return mesh;
    }

    /// unloadMesh gibt den Speicher wieder frei, deshalb muss er von raylib kommen
    fn copy(data: []const f32) [*c]f32 {
        const out: [*]f32 = @ptrCast(@alignCast(rl.memAlloc(@intCast(data.len * @sizeOf(f32)))));
        @memcpy(out[0..data.len], data);
        return out;
    }
};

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
            b.box(.{ x0, 0, z0 }, .{ x0 + s, 1, z1 });
        }
    }
    return b.finish();
}
