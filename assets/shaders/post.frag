// Fertiges Bild: Himmel, Kanten, Leuchten, Unschaerfe wie bei einer Miniatur.
in vec2 fragTexCoord;
out vec4 outColor;

uniform sampler2D texture0;
uniform sampler2D normalMap;
uniform sampler2D blurMap;
uniform sampler2D glowMap;
uniform vec2 texel;
uniform vec3 outline;
uniform vec3 camRight;
uniform vec3 camUp;
uniform vec3 camDir;
// x: Staerke des Leuchtens, y: Miniatur-Unschaerfe, z: Rand abdunkeln, w: Ueberblendung
uniform vec4 look;
uniform float aspect;

float edgeAt(vec2 uv, vec2 d) {
    vec4 l = texture(normalMap, uv - vec2(d.x, 0.0));
    vec4 r = texture(normalMap, uv + vec2(d.x, 0.0));
    vec4 u = texture(normalMap, uv + vec2(0.0, d.y));
    vec4 b = texture(normalMap, uv - vec2(0.0, d.y));
    float bend = length(r.rgb - l.rgb) + length(u.rgb - b.rgb);
    float jump = abs(r.a - l.a) + abs(u.a - b.a);
    return max(smoothstep(0.12, 0.35, bend), smoothstep(0.018, 0.035, jump));
}

void main() {
    vec2 uv = fragTexCoord;
    float depth = texture(normalMap, uv).a;
    bool sky = depth > 0.99;
    vec3 color = texture(texture0, uv).rgb;
    if (sky) {
        vec2 s = uv * 2.0 - 1.0;
        color = skyFull(normalize(camDir + camRight * s.x + camUp * s.y));
    }
    float edge = 0.5 * edgeAt(uv, texel) + 0.5 * edgeAt(uv, texel * 0.5);
    // Landschaft gegen Himmel oder Landschaft: keine Kante
    if (depth > 0.499) edge *= 0.0;
    color = mix(color, outline, edge * 0.85);

    vec4 soft = texture(blurMap, uv);
    float away = smoothstep(0.26, 0.60, abs(uv.y - 0.52)) * look.y * (depth > 0.499 ? 1.0 : 0.4);
    if (!sky) color = mix(color, soft.rgb, away);
    vec4 g = texture(glowMap, uv);
    color += g.rgb * look.x;

    vec2 v = (uv - 0.5) * vec2(min(aspect, 1.0), min(1.0 / aspect, 1.0));
    color *= 1.0 - look.z * smoothstep(0.35, 0.95, length(v) * 1.5);
    // Leichte Koernung gegen Streifen im Farbverlauf
    color += (hash(gl_FragCoord.xy) - 0.5) / 160.0;
    outColor = vec4(color, 1.0);
}
