#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it
#include "/lib/bedrock/bloom.glsl"

uniform sampler2D colortex6;
uniform sampler2D colortex11;
uniform float viewWidth;
uniform float viewHeight;

in vec2 vTexCoord;

/* RENDERTARGETS: 12 */
layout(location = 0) out vec4 outBloom;

void main() {
    vec2 downUv = min(vTexCoord * 0.25, bloomMaxUv(vec2(viewWidth, viewHeight), 0.25));
    vec3 baseMip = texture(colortex6, downUv).rgb;
    vec3 upMip   = bloomDfUpsample(colortex11, vTexCoord, vec2(viewWidth, viewHeight), 0.125);
    outBloom = vec4(baseMip + upMip, 1.0);
}
