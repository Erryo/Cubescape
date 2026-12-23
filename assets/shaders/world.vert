in vec3 vertexPosition;
in vec3 vertexNormal;

uniform mat4 mvp;
uniform mat4 matModel;

out vec3 worldPos;
out vec3 worldNormal;

void main() {
    worldPos = (matModel * vec4(vertexPosition, 1.0)).xyz;
    worldNormal = mat3(matModel) * vertexNormal;
    gl_Position = mvp * vec4(vertexPosition, 1.0);
}
