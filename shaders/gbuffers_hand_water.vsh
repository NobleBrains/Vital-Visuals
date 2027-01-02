#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it
// Translucent held items (glass, ice, stained glass, slime ...): Iris draws them after deferred, so they are shaded
// forward here like placed translucent blocks (gbuffers_water.fsh), see gbuffers_hand_water.fsh
#include "/lib/iris/taa_jitter.glsl"

out vec2 vTexCoord;
out vec2 vLmCoord;
out vec4 vColor;
out vec3 vNormal;
out vec3 vViewPos;

void main() {
    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    gl_Position = gl_ProjectionMatrix * viewPos;
    vvTaaJitter(gl_Position);

    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vec2 rawLm = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    vLmCoord = clamp((rawLm - (0.5 / 16.0)) * (16.0 / 15.0), 0.0, 1.0);
    vColor = gl_Color;
    vNormal = normalize(gl_NormalMatrix * gl_Normal);
    vViewPos = viewPos.xyz;
}
