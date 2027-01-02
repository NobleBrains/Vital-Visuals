#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it
#include "/lib/iris/taa_jitter.glsl"

in vec4 at_tangent;

uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;

out vec2 vTexCoord;
out vec2 vLmCoord;
out vec4 vColor;
out vec3 vNormal;
out vec3 vGeomWorldN;
out mat3 vTBN;
out vec3 vViewPos;
out vec3 vWorldPos;

void main() {
    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    gl_Position = gl_ProjectionMatrix * viewPos;
    vvTaaJitter(gl_Position);
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vec2 rawLm = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    vLmCoord = clamp((rawLm - (0.5 / 16.0)) * (16.0 / 15.0), 0.0, 1.0);
    vColor = gl_Color;

    vec3 N = normalize(gl_NormalMatrix * gl_Normal);
    vec3 T = gl_NormalMatrix * at_tangent.xyz;
    T = T - N * dot(T, N);
    float tLen = length(T);
    if (tLen > 1e-4) {
        T /= tLen;
    } else {
        vec3 up = abs(N.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
        T = normalize(cross(up, N));
    }
    vec3 B = cross(N, T) * (at_tangent.w < 0.0 ? -1.0 : 1.0);
    vNormal = N;
    vGeomWorldN = normalize(mat3(gbufferModelViewInverse) * N);
    vTBN = mat3(T, B, N);
    vViewPos = viewPos.xyz;
    vWorldPos = (gbufferModelViewInverse * viewPos).xyz + cameraPosition;
}
