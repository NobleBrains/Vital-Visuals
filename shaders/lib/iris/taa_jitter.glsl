// Vital Visuals — TAA sub-pixel jitter for G-buffer / forward vertex shaders
// Bedrock adds SubPixelOffset to the projection (bedrock_shaders/*Prepass/GeometryPrepass/Vertex_*.glsl).
// Not used in the shadow pass (Bedrock jitters only the camera projection).
#ifndef VV_TAA_JITTER_GLSL
#define VV_TAA_JITTER_GLSL

#include "/lib/config.glsl"
#include "/lib/bedrock/taa.glsl"

uniform float viewWidth;
uniform float viewHeight;
uniform int frameCounter;

void vvTaaJitter(inout vec4 clipPos) {
#if VV_TAA == 1
    clipPos.xy += vvTaaJitterNdc(frameCounter, vec2(viewWidth, viewHeight)) * clipPos.w;
#endif
}

#endif
