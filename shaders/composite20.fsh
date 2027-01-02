#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it
#include "/lib/bedrock/bloom.glsl"

uniform sampler2D colortex5;
uniform sampler2D colortex12;
uniform float viewWidth;
uniform float viewHeight;

in vec2 vTexCoord;

/* RENDERTARGETS: 11 */
layout(location = 0) out vec4 outBloom;

void main() {
    vec3 baseMip = texelFetch(colortex5, ivec2(gl_FragCoord.xy), 0).rgb;
    vec3 upMip   = bloomDfUpsample(colortex12, vTexCoord, vec2(viewWidth, viewHeight), 0.25);
    outBloom = vec4(baseMip + upMip, 1.0);
}
