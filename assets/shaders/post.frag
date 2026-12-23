// Kanten aus Normalen und Tiefe, dahinter der Himmel.
in vec2 fragTexCoord;
out vec4 outColor;

uniform sampler2D texture0;
uniform sampler2D normalMap;
uniform vec2 texel;
uniform vec3 skyTop;
uniform vec3 skyBottom;
uniform vec3 outline;

float edgeAt(vec2 uv, vec2 d) {
    vec4 l = texture(normalMap, uv - vec2(d.x, 0.0));
    vec4 r = texture(normalMap, uv + vec2(d.x, 0.0));
    vec4 u = texture(normalMap, uv + vec2(0.0, d.y));
    vec4 b = texture(normalMap, uv - vec2(0.0, d.y));
    float bend = length(r.rgb - l.rgb) + length(u.rgb - b.rgb);
    float jump = abs(r.a - l.a) + abs(u.a - b.a);
    return max(smoothstep(0.12, 0.35, bend), smoothstep(0.035, 0.07, jump));
}

void main() {
    vec2 uv = fragTexCoord;
    float depth = texture(normalMap, uv).a;
    vec3 sky = mix(skyBottom, skyTop, smoothstep(0.0, 0.9, uv.y));
    vec3 color = depth > 0.99 ? sky : texture(texture0, uv).rgb;
    float edge = 0.5 * edgeAt(uv, texel) + 0.5 * edgeAt(uv, texel * 0.5);
    outColor = vec4(mix(color, outline, edge * 0.92), 1.0);
}
