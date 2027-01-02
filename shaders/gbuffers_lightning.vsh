#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — Lightning bolt vertex shader. Without this program Iris used gbuffers_entities: the untextured,
// additive bolt landed in the G-buffer as an opaque surface without albedo and cut sky-coloured holes into clouds
// and water.

#include "/lib/iris/taa_jitter.glsl"
#include "/lib/iris/settings.glsl"
#include "/lib/data/bedrock_lighting.glsl"
#include "/lib/bedrock/exposure.glsl"

out vec4 vColor;
flat out float vBoltRad;

void main() {
    gl_Position = gl_ProjectionMatrix * (gl_ModelViewMatrix * gl_Vertex);
    vvTaaJitter(gl_Position);
    vColor = gl_Color;
    // Same emissive scale as the beacon core (deferred_lighting.glsl), x 2: the bolt is the brightest thing on screen
    vBoltRad = 28.0 * getBedrockAvgLuminance();
}
