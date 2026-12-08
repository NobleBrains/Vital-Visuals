#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it
#include "/lib/bedrock/exposure.glsl"
#include "/lib/bedrock/bloom.glsl"

uniform sampler2D colortex0;
uniform float viewWidth;
uniform float viewHeight;

in vec2 vTexCoord;

/* RENDERTARGETS: 5 */
layout(location = 0) out vec4 outBloom;

void main() {
    vec3 c = bloomThresholdedDownsample(colortex0, vTexCoord, vec2(viewWidth, viewHeight), 1.0, getBedrockAvgLuminance());
    outBloom = vec4(c, 1.0);
}
