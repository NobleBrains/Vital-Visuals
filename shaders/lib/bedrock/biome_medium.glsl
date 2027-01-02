// Vital Visuals — Smoothed per-biome air, water, lighting & sky media (persistent SSBO 2)
//
// Spec:
//   - bedrock_shaders/PopulateVolume/Populate/Compute_57a7eff14d.glsl lines 155-159
//   - bedrock_config/fogs/*_fog_setting.json (volumetric.air + distance.water)
//   - bedrock_config/{atmospherics,lighting}/*.json (per-biome sky & sun/moon curves, lib/data/bedrock_biome_sky.glsl)

#ifndef VV_BIOME_MEDIUM_GLSL
#define VV_BIOME_MEDIUM_GLSL

const float VV_BIOME_BLEND_TAU = 2.0;

#include "/lib/data/bedrock_lighting.glsl"

// Voxy LOD shaders (VOXY_PATCH): Voxy declares this buffer itself from voxy.json "ssbos" (binding 2, same members)
#ifndef VOXY_PATCH
#ifdef VV_BIOME_MEDIUM_WRITE
#define VV_BIOME_MEDIUM_QUAL
#else
#define VV_BIOME_MEDIUM_QUAL readonly
#endif
layout(std430, binding = 2) VV_BIOME_MEDIUM_QUAL buffer VitalBiomeMediumBuffer {
    vec4 vvAirAlbedoExt;     // rgb = air scattering albedo, a = extinction per block
    vec4 vvAirPhase;         // x = HG g (air), y = underwaterSeconds, z = activeWaterFogEnd, w = 1.0 once initialized
    vec4 vvWaterFogColEnd;   // rgb = linear water fog color, a = water fog_end (meters)
    vec4 vvBiomeColorGrade;  // x = temperatureKelvin, y = contrast, z = saturation, w = gamma
    vec4 vvBiomeSkyAmbient;  // rgb = SkyAmbientLightColorIntensity.rgb (biome sky colour, max-normalised)
    // Per-biome atmospherics / lighting evaluated at the current time (bedrock_biome_sky.glsl, prepare.csh):
    vec4 vvSkyZenithRay;     // rgb = SkyZenithColor in sRGB (blended before linearisation), w = rayleigh strength
    vec4 vvSkyHorizonMie;    // rgb = SkyHorizonColor in sRGB, w = sun mie strength
    vec4 vvSkyBlendStops;    // FogSkyBlend: min, start, mie_start, max
    vec4 vvSkyMisc;          // x = moon mie strength, y = sun glare shape, z = brTime of the last update, w = height-fog ceiling Y
    vec4 vvSunColIllum;      // SunColor: rgb, w = illuminance before the below-horizon fade
    vec4 vvMoonColIllum;     // MoonColor: rgb, w = illuminance
};
#endif

bool vvBiomeSkyValid() { return vvAirPhase.w > 0.5; }

// Below the horizon Bedrock scales SunColor.w by clamp(1 + 2 * sunDir.y) (see gen_lighting.py)
float vvSunHorizonFade(float brTime) { return clamp(1.0 + 2.0 * cos(6.28318531 * brTime), 0.0, 1.0); }

vec3  vvSunColor(float brTime)        { return vvBiomeSkyValid() ? vvSunColIllum.rgb  : bedrockSunColor(brTime); }
float vvSunIlluminance(float brTime)  { return (vvBiomeSkyValid() ? vvSunColIllum.w : bedrockSunIlluminanceCurve(brTime)) * vvSunHorizonFade(brTime); }
vec3  vvMoonColor(float brTime)       { return vvBiomeSkyValid() ? vvMoonColIllum.rgb : bedrockMoonColor(brTime); }
float vvMoonIlluminance(float brTime) { return vvBiomeSkyValid() ? vvMoonColIllum.w  : bedrockMoonIlluminance(brTime); }
vec3  vvSkyZenithColor(float brTime)  { return vvBiomeSkyValid() ? pow(max(vvSkyZenithRay.rgb,  vec3(0.0)), vec3(2.2)) : bedrockSkyZenithColor(brTime); }
vec3  vvSkyHorizonColor(float brTime) { return vvBiomeSkyValid() ? pow(max(vvSkyHorizonMie.rgb, vec3(0.0)), vec3(2.2)) : bedrockSkyHorizonColor(brTime); }

// Bedrock's DirectionalLightSource is the sun while it is above the horizon, otherwise the moon
// (RenderDoc calib2_t12 sunDir.y +0.215 -> sun, t13 sunDir.y -0.061 -> moon although SunColor.w = 9.26).
bool vvDirectionalIsSun(float brTime) { return cos(6.28318531 * brTime) > 0.0; }
// Moon as directional light just above the horizon: t13 / t23 (moonDir.y +0.061) 0.278 / 0.4 = 0.179 / 0.258 = 0.695,
// full from t14 (y 0.342). Linear ramp fitted to that one elevation — shape UNVERIFIED.
float vvMoonDirectionalFade(float brTime) { return clamp(-cos(6.28318531 * brTime) / 0.0872, 0.0, 1.0); }
// Sun as directional light over its last 5 degrees above the horizon: fades to 0 at the sun -> moon switch (mirror of
// the moon ramp). Bedrock keeps the full SunColor.w down to the horizon and then switches to the moon, which made
// sun-facing slopes and the clouds drop abruptly at sunset (Java tick ~12783) and jump at sunrise.
float vvSunDirectionalFade(float brTime) { return clamp(cos(6.28318531 * brTime) / 0.0872, 0.0, 1.0); }

float vvGetBiomeFogCeiling() {
    return vvBiomeSkyValid() ? max(vvSkyMisc.w, 64.0) : 320.0;
}

float vvGetActiveWaterFogEnd() {
    return (vvAirPhase.w > 0.5 && vvAirPhase.z > 0.01) ? vvAirPhase.z : 60.0;
}

vec4 vvGetBiomeColorGrade() {
    return (vvAirPhase.w > 0.5 && vvBiomeColorGrade.x > 1000.0)
        ? vvBiomeColorGrade
        : vec4(6500.0, 1.15, 1.05, 2.2);
}

#endif
