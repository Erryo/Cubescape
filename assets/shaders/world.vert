in vec3 vertexPosition;
in vec3 vertexNormal;
in vec4 vertexColor;

uniform mat4 mvp;
uniform mat4 matModel;
// w: Art der Flaeche, siehe world.frag
uniform vec4 fx;
uniform vec4 skyFx;

out vec3 worldPos;
out vec3 worldNormal;
out vec4 color;

void main() {
    vec3 p = vertexPosition;
    // Laub wiegt sich im Wind
    if (fx.w > 3.5) {
        float t = skyFx.w * 1.4 + p.x * 0.5 + p.z * 0.35;
        p.x += 0.05 * sin(t);
        p.z += 0.04 * sin(t * 1.3 + 1.0);
    }
    worldPos = (matModel * vec4(p, 1.0)).xyz;
    worldNormal = mat3(matModel) * vertexNormal;
    color = vertexColor;
    gl_Position = mvp * vec4(p, 1.0);
}
