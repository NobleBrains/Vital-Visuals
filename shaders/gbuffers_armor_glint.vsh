#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it
#include "/lib/iris/taa_jitter.glsl"

out vec2 vTexCoord;
out vec4 vColor;

void main() {
    gl_Position = ftransform();
    vvTaaJitter(gl_Position);
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vColor = gl_Color;
}
