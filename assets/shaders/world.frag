// Zeichnet Farbe + Leuchten und Normale + Tiefe in einem Durchgang.
in vec3 worldPos;
in vec3 worldNormal;
in vec4 color;

layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outNormal;

uniform vec4 colDiffuse;
// x: Steinstruktur, y: durchsichtig gerastert (Portal), z: leuchtet selbst
// w: 0 Spielfeld, 1 Landschaft, 2 Wasser, 4 Laub
uniform vec4 fx;
uniform vec3 lightDir;
uniform vec3 sunColor;
uniform vec3 ambUp;
uniform vec3 ambDown;
uniform vec3 camPos;
uniform vec3 camDir;
uniform vec2 depthRange;
// xz: Mitte, y: Anfang, w: Ende des Nebels
uniform vec4 fog;
uniform vec3 waterDeep;
uniform vec3 waterShore;
uniform float waterGlow;
// Lampen: Stein und Ziel
uniform vec4 lampPos[2];
uniform vec3 lampColor[2];

// Schatten werden pro Pixel als Strahl gegen Quader berechnet
uniform mat4 playerInverse;
uniform vec3 playerHalf;
uniform sampler2D wallMap;
uniform vec3 barriers[4];

const float GRID = 24.0;
const float WALL_HEIGHT = 1.0;

float throughBox(vec3 ro, vec3 rd, vec3 halfSize) {
    vec3 m = 1.0 / rd;
    vec3 n = m * ro;
    vec3 k = abs(m) * halfSize;
    vec3 a = -n - k;
    vec3 b = -n + k;
    float near = max(max(max(a.x, a.y), a.z), 0.0);
    float far = min(min(b.x, b.y), b.z);
    return smoothstep(0.0, 0.07, far - near);
}

float wallShadow(vec3 p, vec2 cell) {
    float wall = texture(wallMap, (cell + 0.5) / GRID).r;
    if (wall < 0.5) return 0.0;
    vec3 center = vec3(cell.x, WALL_HEIGHT * 0.5, cell.y);
    return throughBox(p - center, lightDir, vec3(0.5, WALL_HEIGHT * 0.5, 0.5));
}

float playerShadow(vec3 p) {
    if (playerHalf.x <= 0.0) return 0.0;
    return throughBox((playerInverse * vec4(p, 1.0)).xyz, normalize(mat3(playerInverse) * lightDir), playerHalf);
}

void main() {
    if (fx.y > 0.0) {
        vec2 c = floor(gl_FragCoord.xy / 3.0);
        if (mod(c.x + c.y, 2.0) < fx.y) discard;
    }
    vec3 n = normalize(worldNormal);
    vec3 view = normalize(worldPos - camPos);
    vec3 base = colDiffuse.rgb * color.rgb;
    float glow = fx.z;
    float sun = color.a;
    float detail = 1.0;
    bool scenery = fx.w > 0.5;

    if (fx.w > 1.5 && fx.w < 2.5) {
        // Wasser oder Lava: r ist die Naehe zum Ufer
        vec2 q = (floor(worldPos.xz * 4.0) + 0.5) / 4.0;
        float t = skyFx.w;
        float w = sin(q.x * 1.1 + t * 0.9) + sin(q.y * 1.5 - t * 0.7) + sin((q.x - q.y) * 0.7 + t * 0.5);
        base = mix(waterDeep, waterShore, clamp(color.r * 0.9 + floor(w * 2.0) * 0.045, 0.0, 1.0));
        float foam = step(0.80 + 0.10 * sin(t * 1.1 + q.x * 1.7 + q.y * 1.3), color.r);
        base = mix(base, mix(waterShore, vec3(1.0), 0.75), foam * 0.8);
        float spark = step(0.992, hash(q + floor(t * 1.5 + hash(q) * 4.0))) * (1.0 - foam);
        base += spark * 0.35 * sunColor;
        float f = pow(1.0 - max(-view.y, 0.0), 3.0);
        base = mix(base, skyBase(vec3(view.x, -view.y, view.z)), 0.55 * f * (1.0 - waterGlow));
        glow = waterGlow * (0.55 + 0.45 * smoothstep(0.2, 1.8, w)) + spark * 0.4;
        n = vec3(0.0, 1.0, 0.0);
    } else if (fx.x > 0.0) {
        // Feine Struktur aus kleinen Kloetzchen
        vec3 q = floor(worldPos * 8.0 - n * 0.01);
        detail = 0.955 + 0.09 * hash(q.xz + q.y * 17.0) * fx.x;
    }

    float diffuse = max(dot(n, lightDir), 0.0);
    vec3 p = worldPos + n * 0.02;
    float shadow = 0.0;
    if (diffuse > 0.0 && p.y > -5.0) {
        shadow = playerShadow(p);
        if (!scenery && p.y > -1.2) {
            vec2 cell = floor(p.xz + 0.5);
            vec2 s = sign(lightDir.xz);
            shadow = max(shadow, wallShadow(p, cell));
            shadow = max(shadow, wallShadow(p, cell + vec2(s.x, 0.0)));
            shadow = max(shadow, wallShadow(p, cell + vec2(0.0, s.y)));
            shadow = max(shadow, wallShadow(p, cell + s));
            for (int i = 0; i < 4; i++)
                shadow = max(shadow, throughBox(p - barriers[i], lightDir, vec3(0.42, 0.5, 0.42)));
        }
    }
    vec3 light = mix(ambDown, ambUp, n.y * 0.5 + 0.5) + sunColor * diffuse * sun * (1.0 - 0.88 * shadow);
    for (int i = 0; i < 2; i++) {
        vec3 to = lampPos[i].xyz - worldPos;
        float d2 = dot(to, to);
        float fall = clamp(1.0 - d2 / (lampPos[i].w * lampPos[i].w), 0.0, 1.0);
        light += lampColor[i] * fall * fall * (0.35 + 0.65 * max(dot(n, to) / sqrt(d2 + 0.01), 0.0));
    }
    light = mix(light, vec3(1.0), clamp(glow, 0.0, 1.0));
    vec3 lit = base * detail * light;
    if (!scenery) {
        float rim = pow(1.0 - max(dot(n, -view), 0.0), 4.0);
        lit += rim * 0.10 * ambUp;
    }

    // Nebel: nach unten und nach aussen
    float far = length(worldPos.xz - fog.xz);
    float haze = scenery ? smoothstep(fog.y, fog.w, far) : 0.0;
    haze = max(haze, 0.55 * smoothstep(-3.2, -9.0, worldPos.y));
    lit = mix(lit, skyBase(view), haze);
    outColor = vec4(lit, clamp(glow, 0.0, 1.0) * (1.0 - haze));

    float depth = clamp((dot(worldPos - camPos, camDir) - depthRange.x) / (depthRange.y - depthRange.x), 0.0, 0.98);
    // Die Landschaft bekommt nur ganz schwache Kanten, damit das Spielfeld heraussticht
    float weight = scenery ? 0.10 * (1.0 - haze) : 1.0;
    outNormal = vec4(n * 0.5 * weight + 0.5, scenery ? 0.5 + depth * 0.2 : depth * 0.5);
}
