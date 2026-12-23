const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const opts = .{ .target = target, .optimize = optimize };
    // Fuer Benchmarking/Optimization
    const zbench_module = b.dependency("zbench", opts).module("zbench");

    const is_android = target.result.abi.isAndroid();
    const ndk = b.option([]const u8, "android_ndk", "Pfad zum Android NDK") orelse b.graph.env_map.get("ANDROID_NDK_HOME");
    const raylib_dep = if (is_android) b.dependency("raylib_zig", .{
        .target = target,
        .optimize = optimize,
        .opengl_version = .gles_3,
        .android_ndk = ndk orelse {
            std.log.err("Pfad zum NDK fehlt: -Dandroid_ndk=... oder ANDROID_NDK_HOME", .{});
            std.process.exit(1);
        },
        .android_api_version = @as([]const u8, AndroidApi),
    }) else b.dependency("raylib_zig", .{
        .target = target,
        .optimize = optimize,
    });

    const raylib = raylib_dep.module("raylib"); // main raylib module
    const raygui = raylib_dep.module("raygui"); // raygui module
    const raylib_artifact = raylib_dep.artifact("raylib"); // raylib C library
    //
    const exe_mod = b.addModule("cubescape", .{
        .optimize = optimize,
        .target = target,
        .root_source_file = b.path("src/main.zig"),
    });

    exe_mod.addImport("zbench", zbench_module);
    exe_mod.addImport("raylib", raylib);
    exe_mod.addImport("raygui", raygui);

    if (target.result.os.tag == .emscripten) return buildWeb(b, exe_mod, raylib_artifact);
    if (is_android) return buildAndroid(b, exe_mod, raylib_artifact, ndk.?);

    const exe = b.addExecutable(.{
        .root_module = exe_mod,
        .name = "cubescape",
    });
    exe.root_module.linkLibrary(raylib_artifact);
    exe.root_module.link_libc = true;
    b.installArtifact(exe);

    // Run step
    const run_cmd = b.addRunArtifact(exe);
    if (b.args) |args| {
        run_cmd.addArgs(args);
    }

    const run_step = b.step("run", "Build and run the game");
    run_step.dependOn(&run_cmd.step);

    // =========================
    // Tests
    // =========================
    const tests = b.addTest(.{
        .root_module = exe_mod,
    });

    const run_tests = b.addRunArtifact(tests);

    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_tests.step);

    // Rechnet alle Level durch
    const check = b.addExecutable(.{
        .name = "check_levels",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/check_levels.zig"),
            .target = target,
            .optimize = .ReleaseFast,
        }),
    });
    const run_check = b.addRunArtifact(check);
    run_check.setCwd(b.path("."));
    run_check.has_side_effects = true;
    const check_step = b.step("check", "Check that every level can be solved");
    check_step.dependOn(&run_check.step);
}

/// Browser-Version: zig build -Dtarget=wasm32-emscripten -Doptimize=ReleaseSmall
/// Braucht ein installiertes emsdk, EMSDK muss auf den Ordner zeigen (source emsdk_env.sh).
/// Ergebnis: zig-out/web/index.html und cubescape.js
/// Aelteste unterstuetzte Android-Version (24 = Android 7), muss zum Manifest passen
const AndroidApi = "24";

/// Baut libcubescape.so fuer einen Prozessortyp. android/build.sh macht daraus das APK.
fn buildAndroid(b: *std.Build, mod: *std.Build.Module, raylib: *std.Build.Step.Compile, ndk: []const u8) void {
    const target = mod.resolved_target.?.result;
    const triple, const abi = switch (target.cpu.arch) {
        .aarch64 => .{ "aarch64-linux-android", "arm64-v8a" },
        .arm => .{ "arm-linux-androideabi", "armeabi-v7a" },
        .x86_64 => .{ "x86_64-linux-android", "x86_64" },
        else => @panic("Prozessortyp wird auf Android nicht unterstuetzt"),
    };
    const sysroot = b.pathJoin(&.{ ndk, "toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr" });
    const include = b.pathJoin(&.{ sysroot, "include" });
    const libs = b.pathJoin(&.{ sysroot, "lib", triple, AndroidApi });
    const glue = b.pathJoin(&.{ ndk, "sources/android/native_app_glue" });
    const libc = b.addWriteFiles().add("android-libc.txt", b.fmt(
        \\include_dir={s}
        \\sys_include_dir={s}/{s}
        \\crt_dir={s}
        \\msvc_lib_dir=
        \\kernel32_lib_dir=
        \\gcc_dir=
        \\
    , .{ include, include, triple, libs }));

    // raylibs eigene libc-Datei bleibt in dieser Version leer
    raylib.setLibCFile(libc);
    raylib.root_module.pic = true;
    mod.pic = true;
    mod.link_libc = true;
    mod.strip = true;
    mod.addSystemIncludePath(.{ .cwd_relative = include });
    mod.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ include, triple }) });
    mod.addSystemIncludePath(.{ .cwd_relative = glue });
    mod.addLibraryPath(.{ .cwd_relative = libs });
    mod.addCSourceFile(.{ .file = .{ .cwd_relative = b.pathJoin(&.{ glue, "android_native_app_glue.c" }) } });
    mod.addCSourceFile(.{ .file = b.path("android/android.c") });
    mod.linkLibrary(raylib);
    for ([_][]const u8{ "android", "log", "EGL", "GLESv3", "dl", "m" }) |name| mod.linkSystemLibrary(name, .{});

    const lib = b.addLibrary(.{ .name = "cubescape", .root_module = mod, .linkage = .dynamic });
    lib.setLibCFile(libc);
    // Neuere Geraete haben Speicherseiten mit 16 KB
    lib.link_z_max_page_size = 16384;
    b.getInstallStep().dependOn(&b.addInstallArtifact(lib, .{
        .dest_dir = .{ .override = .{ .custom = b.fmt("android/lib/{s}", .{abi}) } },
    }).step);
}

fn buildWeb(b: *std.Build, mod: *std.Build.Module, raylib: *std.Build.Step.Compile) void {
    const emsdk = b.graph.env_map.get("EMSDK") orelse {
        std.log.err("EMSDK ist nicht gesetzt, siehe https://emscripten.org/docs/getting_started/downloads.html", .{});
        std.process.exit(1);
    };
    const include: std.Build.LazyPath = .{ .cwd_relative = b.pathJoin(&.{ emsdk, "upstream/emscripten/cache/sysroot/include" }) };
    raylib.root_module.addSystemIncludePath(include);
    mod.addSystemIncludePath(include);
    mod.link_libc = true;
    const lib = b.addLibrary(.{ .name = "cubescape", .root_module = mod, .linkage = .static });

    const emcc = b.addSystemCommand(&.{b.pathJoin(&.{ emsdk, "upstream/emscripten/emcc" })});
    emcc.addArtifactArg(lib);
    emcc.addArtifactArg(raylib);
    emcc.addArg("--js-library");
    emcc.addFileArg(b.path("web/library.js"));
    emcc.addArgs(&.{
        "-O2",                   "-sUSE_GLFW=3",
        "-sMAX_WEBGL_VERSION=2", "-sMIN_WEBGL_VERSION=2",
        "-sALLOW_MEMORY_GROWTH", "-sSTACK_SIZE=2MB",
        "-sSINGLE_FILE",         "-sEXPORTED_RUNTIME_METHODS=HEAPF32",
        "-sENVIRONMENT=web",
    });
    for ([_][]const u8{ "game_binds.json", "fonts/rubik_bold.ttf", "shaders/world.vert", "shaders/world.frag", "shaders/post.frag", "shaders/blur.frag", "shaders/sky.glsl" }) |f|
        emcc.addArg(b.fmt("--embed-file={s}@assets/{s}", .{ b.pathFromRoot(b.pathJoin(&.{ "assets", f })), f }));
    emcc.addArg(b.fmt("--embed-file={s}@assets/levels", .{b.pathFromRoot("assets/levels")}));
    emcc.addArg("-o");
    const js = emcc.addOutputFileArg("cubescape.js");
    b.getInstallStep().dependOn(&b.addInstallFile(js, "web/cubescape.js").step);
    b.getInstallStep().dependOn(&b.addInstallFile(b.path("web/index.html"), "web/index.html").step);
}
