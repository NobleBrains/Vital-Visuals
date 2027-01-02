#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — Beacon Beam vertex shader (core -> deferred G-buffer, outer glow shell -> colortex14 overlay)

#include "/lib/iris/taa_jitter.glsl"
#include "/lib/iris/settings.glsl"
#include "/lib/data/bedrock_lighting.glsl"
#include "/lib/bedrock/exposure.glsl"
#if defined(VV_DIM_OVERWORLD)
#include "/lib/bedrock/biome_medium.glsl"
#endif

uniform float far;
#if defined(VV_DIM_OVERWORLD)
uniform float rainStrength;
#endif

out vec2 vTexCoord;
out vec4 vColor;
out vec3 vViewPos;
flat out float vBeamRad;
flat out vec2 vFogRange;
#if defined(VV_DIM_OVERWORLD)
flat out float vUwFogEnd;
#endif

void main() {
    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    gl_Position = gl_ProjectionMatrix * viewPos;
    vvTaaJitter(gl_Position);

    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vColor = gl_Color;
    vViewPos = viewPos.xyz;

    // Match deferred_lighting.glsl: normalize by avgLum so the outer glow halo keeps consistent Vanilla brightness
    vBeamRad = 14.0 * getBedrockAvgLuminance();

#if defined(VV_DIM_OVERWORLD)
    vFogRange = vec2(
        mix(VV_FOG_AIR_START, VV_FOG_WEATHER_START, rainStrength),
        mix(VV_FOG_AIR_END,   VV_FOG_WEATHER_END,   rainStrength)
    ) * far;
    vUwFogEnd = max(vvGetActiveWaterFogEnd(), 0.25);
#elif defined(VV_DIM_NETHER)
    vFogRange = vec2(VV_FOG_NETHER_START, VV_FOG_NETHER_END);
#elif defined(VV_DIM_END)
    vFogRange = vec2(VV_FOG_END_START, VV_FOG_END_END) * far;
#else
    vFogRange = vec2(VV_FOG_AIR_START, VV_FOG_AIR_END) * far;
#endif
}
