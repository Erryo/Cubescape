// Zeichnet Farbe (Licht + Schatten) und Normale + Tiefe in einem Durchgang.
in vec3 worldPos;
in vec3 worldNormal;

layout(location = 0) out vec4 outColor;
layout(location = 1) out vec4 outNormal;

uniform vec4 colDiffuse;
// x: Feldlinien, y: durchsichtig gerastert (Portal), z: leuchtet selbst
uniform vec3 fx;
uniform vec3 lightDir;
uniform vec3 camPos;
uniform vec3 camDir;
uniform vec2 depthRange;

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
    return smoothstep(0.0, 0.05, far - near);
}

float wallShadow(vec3 p, vec2 cell) {
    float wall = texture(wallMap, (cell + 0.5) / GRID).r;
    if (wall < 0.5) return 0.0;
    vec3 center = vec3(cell.x, WALL_HEIGHT * 0.5, cell.y);
    return throughBox(p - center, lightDir, vec3(0.5, WALL_HEIGHT * 0.5, 0.5));
}

void main() {
    if (fx.y > 0.0) {
        vec2 c = floor(gl_FragCoord.xy / 3.0);
        if (mod(c.x + c.y, 2.0) < fx.y) discard;
    }
    vec3 n = normalize(worldNormal);
    vec3 base = colDiffuse.rgb;

    if (fx.x > 0.0 && n.y > 0.9) {
        vec2 f = abs(fract(worldPos.xz) - 0.5);
        float line = 1.0 - smoothstep(0.012, 0.035, min(f.x, f.y));
        base = mix(base, vec3(1.0), 0.22 * line * fx.x);
    }

    float diffuse = max(dot(n, lightDir), 0.0);
    vec3 p = worldPos + n * 0.02;
    float shadow = 0.0;
    if (diffuse > 0.0 && p.y > -1.2) {
        shadow = throughBox((playerInverse * vec4(p, 1.0)).xyz, normalize(mat3(playerInverse) * lightDir), playerHalf);
        vec2 cell = floor(p.xz + 0.5);
        vec2 s = sign(lightDir.xz);
        shadow = max(shadow, wallShadow(p, cell));
        shadow = max(shadow, wallShadow(p, cell + vec2(s.x, 0.0)));
        shadow = max(shadow, wallShadow(p, cell + vec2(0.0, s.y)));
        shadow = max(shadow, wallShadow(p, cell + s));
        for (int i = 0; i < 4; i++)
            shadow = max(shadow, throughBox(p - barriers[i], lightDir, vec3(0.42, 0.5, 0.42)));
    }
    float light = 0.58 + 0.56 * diffuse * (1.0 - 0.8 * shadow);
    light = mix(light, 1.0, fx.z);
    outColor = vec4(base * light, 1.0);

    float depth = clamp((dot(worldPos - camPos, camDir) - depthRange.x) / (depthRange.y - depthRange.x), 0.0, 0.98);
    outNormal = vec4(n * 0.5 + 0.5, depth);
}
