#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it
#include "/lib/bedrock/bloom.glsl"

uniform sampler2D colortex8;
uniform float viewWidth;
uniform float viewHeight;

in vec2 vTexCoord;

/* RENDERTARGETS: 9 */
layout(location = 0) out vec4 outBloom;

void main() {
    outBloom = vec4(bloomDfDownsample(colortex8, vTexCoord, vec2(viewWidth, viewHeight), 0.0625), 1.0);
}
