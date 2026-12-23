// Weichzeichner in eine Richtung, auf einem Viertel der Aufloesung.
in vec2 fragTexCoord;
out vec4 outColor;
uniform sampler2D texture0;
uniform vec2 dir;
// 1: nur das, was leuchtet
uniform float glowOnly;

vec4 at(vec2 uv) {
    vec4 c = texture(texture0, uv);
    return mix(c, vec4(c.rgb * c.a, 1.0), glowOnly);
}

void main() {
    vec4 c = at(fragTexCoord) * 0.2270;
    c += (at(fragTexCoord + dir * 1.385) + at(fragTexCoord - dir * 1.385)) * 0.3162;
    c += (at(fragTexCoord + dir * 3.231) + at(fragTexCoord - dir * 3.231)) * 0.0703;
    outColor = c;
}
