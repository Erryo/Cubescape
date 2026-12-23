// Himmel in einer Blickrichtung. Der Nebel benutzt dieselbe Farbe, deshalb sieht man keinen Rand.
uniform vec3 skyTop;
uniform vec3 skyMid;
uniform vec3 skyLow;
// x: Sterne, y: Polarlicht, z: Sonne oder Mond, w: Zeit
uniform vec4 skyFx;

float hash(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

vec3 skyBase(vec3 d) {
    vec3 up = mix(skyMid, skyTop, pow(clamp(d.y, 0.0, 1.0), 0.55));
    return d.y > 0.0 ? up : mix(skyMid, skyLow, smoothstep(0.0, 0.7, -d.y));
}

vec3 skyFull(vec3 d) {
    vec3 c = skyBase(d);
    vec3 disc = normalize(vec3(-0.72, 0.34, -0.60));
    float s = max(dot(d, disc), 0.0);
    c += skyFx.z * (0.16 * pow(s, 36.0) + 0.9 * smoothstep(0.9965, 0.9972, s)) * vec3(1.0, 0.93, 0.8);
    if (d.y > 0.0) {
        vec2 g = d.xz / (d.y + 0.25);
        if (skyFx.x > 0.0) {
            vec2 cell = floor(g * 42.0);
            float star = step(0.975, hash(cell));
            c += skyFx.x * star * (0.5 + 0.5 * sin(skyFx.w * 1.7 + hash(cell + 7.0) * 40.0)) * smoothstep(0.02, 0.3, d.y);
        }
        if (skyFx.y > 0.0) {
            float w = g.x * 1.3 + 0.5 * sin(g.y * 1.6 + skyFx.w * 0.16);
            float band = pow(0.5 + 0.5 * sin(w * 3.0 + sin(g.y * 2.0 + skyFx.w * 0.1)), 6.0);
            c += skyFx.y * band * mix(vec3(0.1, 0.9, 0.6), vec3(0.6, 0.25, 0.9), clamp(g.y * 0.4 + 0.7, 0.0, 1.0)) * smoothstep(0.03, 0.35, d.y);
        }
        // Wolken in Stufen, passend zu den Voxeln
        vec2 q = floor((g + vec2(skyFx.w * 0.006, 0.0)) * vec2(16.0, 34.0));
        float cloud = sin(q.x * 0.35) + sin(q.x * 0.17 + q.y * 0.5) + sin(q.y * 0.6 - q.x * 0.09);
        c = mix(c, mix(skyMid, vec3(1.0), 0.45), 0.55 * smoothstep(1.7, 1.85, cloud) * smoothstep(0.03, 0.2, d.y) * (1.0 - skyFx.x));
    }
    return c;
}
