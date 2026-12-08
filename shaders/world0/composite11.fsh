#version 330 compatibility
#define VV_DIM_OVERWORLD
#include "/lib/bedrock/bloom.glsl"

uniform sampler2D colortex5;
uniform float viewWidth;
uniform float viewHeight;

in vec2 vTexCoord;

/* RENDERTARGETS: 6 */
layout(location = 0) out vec4 outBloom;

void main() {
    outBloom = vec4(bloomDfDownsample(colortex5, vTexCoord, vec2(viewWidth, viewHeight), 0.5), 1.0);
}
