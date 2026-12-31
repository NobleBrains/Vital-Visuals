#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it
#include "/lib/iris/taa_jitter.glsl"

in vec4 mc_Entity;
in vec4 at_tangent;

uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;

out vec2 vTexCoord;
out vec2 vLmCoord;
out vec4 vColor;
out vec3 vNormal;
out vec3 vTangent;
out float vTangentSign;
out vec3 vViewPos;
out vec3 vWorldPos;
out float vIsWater;
flat out float vBlockId;   // material fallback without a PBR pack (lib/iris/emissive_fallback.glsl)

void main() {
    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    gl_Position = gl_ProjectionMatrix * viewPos;
    vvTaaJitter(gl_Position);

    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vLmCoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    vColor = gl_Color;
    vNormal = normalize(gl_NormalMatrix * gl_Normal);
    vec3 rawT = gl_NormalMatrix * at_tangent.xyz;
    if (dot(rawT, rawT) > 1e-6) {
        vTangent = normalize(rawT);
    } else {
        vec3 up = (abs(vNormal.y) < 0.99) ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
        vTangent = normalize(cross(up, vNormal));
    }
    vTangentSign = (at_tangent.w < 0.0) ? -1.0 : 1.0;
    vViewPos = viewPos.xyz;

    vec3 playerPos = (gbufferModelViewInverse * viewPos).xyz;
    vWorldPos = playerPos + cameraPosition;
    vIsWater = (abs(mc_Entity.x - 10008.0) < 0.5) ? 1.0 : 0.0;
    vBlockId = mc_Entity.x;
}
