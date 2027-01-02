#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — per-frame update of smoothed per-biome air, water, lighting & sky media
// Spec: bedrock_config/{fogs,lighting,atmospherics,client_biomes}/*.json via bedrock_biome_volumetrics.glsl

layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

#include "/lib/data/bedrock_biome_volumetrics.glsl"
#include "/lib/data/bedrock_biome_sky.glsl"
#define VV_BIOME_MEDIUM_WRITE
#include "/lib/bedrock/biome_medium.glsl"

uniform int biome;
uniform float frameTime;
uniform int isEyeInWater;
uniform float sunAngle;

// Exact Bedrock water.transition_fog curve (default_fog_setting.json):
//   init_fog -> min_percent=0.25 -> mid_percent=0.60 at 5s -> 1.00 at 30s
float bedrockWaterTransitionFogEnd(float uwSec, float fullFogEnd) {
    float splash = smoothstep(0.0, 0.45, uwSec);
    float pct;
    if (uwSec < 5.0) {
        pct = mix(0.25, 0.60, clamp(uwSec / 5.0, 0.0, 1.0));
    } else {
        pct = mix(0.60, 1.00, clamp((uwSec - 5.0) / 25.0, 0.0, 1.0));
    }
    return fullFogEnd * mix(0.08, pct, splash);
}

void main() {
    vec4 targetAlbedoExt;
    float targetG;
    bedrockBiomeAirMedium(biome, targetAlbedoExt, targetG);

    vec4 targetWaterFog;
    bedrockBiomeWaterFog(biome, targetWaterFog);

    vec4 targetSkyMod;   // .a = height-fog ceiling
    bedrockBiomeSkyMod(biome, targetSkyMod);

    // Per-biome Bedrock atmospherics + sun/moon lighting at the current time (CPU-side in Bedrock)
    float brTime = fract(sunAngle - 0.25);
    vec4 tZenRay, tHorMie, tStops, tMisc, tSun, tMoon;
    bedrockBiomeAtmosphere(bedrockBiomeAtmosphereSet(biome), brTime, tZenRay, tHorMie, tStops, tMisc);
    bedrockBiomeLighting(bedrockBiomeLightingSet(biome), brTime, tSun, tMoon);
    tMisc.z = brTime;
    tMisc.w = targetSkyMod.a;

    vec4 targetColorGrade;
    bedrockBiomeColorGrading(biome, targetColorGrade);

    vec3 targetSkyAmbient;
    bedrockBiomeSkyAmbient(biome, targetSkyAmbient);

    bool invalid = !(vvAirPhase.w > 0.5) || any(isnan(vvAirAlbedoExt)) || any(isnan(vvSkyZenithRay))
                || any(isnan(vvSunColIllum)) || any(isnan(vvBiomeColorGrade));
    if (invalid) {
        float initUwSec = (isEyeInWater == 1) ? 0.0 : 0.0;
        float initFogEnd = bedrockWaterTransitionFogEnd(initUwSec, targetWaterFog.a);
        vvAirAlbedoExt      = targetAlbedoExt;
        vvAirPhase          = vec4(targetG, initUwSec, initFogEnd, 1.0);
        vvWaterFogColEnd    = targetWaterFog;
        vvSkyZenithRay      = tZenRay;
        vvSkyHorizonMie     = tHorMie;
        vvSkyBlendStops     = tStops;
        vvSkyMisc           = tMisc;
        vvSunColIllum       = tSun;
        vvMoonColIllum      = tMoon;
        vvBiomeColorGrade   = targetColorGrade;
        vvBiomeSkyAmbient   = vec4(targetSkyAmbient, 1.0);
        return;
    }
    float dt = clamp(frameTime, 0.0, 0.5);
    float k = 1.0 - exp(-dt / VV_BIOME_BLEND_TAU);
    vvAirAlbedoExt      = mix(vvAirAlbedoExt,      targetAlbedoExt,  k);
    vvAirPhase.x        = mix(vvAirPhase.x,        targetG,          k);
    vvWaterFogColEnd    = mix(vvWaterFogColEnd,    targetWaterFog,   k);
    // Biome transitions are smoothed (stands in for Bedrock's spatial biome blend, which mixes the
    // sRGB keyframe values); a time jump (/time set) is applied at once like in Bedrock.
    float dT = abs(brTime - vvSkyMisc.z);
    float kSky = (min(dT, 1.0 - dT) > 0.002) ? 1.0 : k;
    vvSkyZenithRay      = mix(vvSkyZenithRay,  tZenRay, kSky);
    vvSkyHorizonMie     = mix(vvSkyHorizonMie, tHorMie, kSky);
    vvSkyBlendStops     = mix(vvSkyBlendStops, tStops,  kSky);
    vvSkyMisc           = vec4(mix(vvSkyMisc.xy, tMisc.xy, kSky), brTime, mix(vvSkyMisc.w, tMisc.w, k));
    vvSunColIllum       = mix(vvSunColIllum,   tSun,    kSky);
    vvMoonColIllum      = mix(vvMoonColIllum,  tMoon,   kSky);
    vvBiomeColorGrade   = mix(vvBiomeColorGrade,   targetColorGrade, k);
    // stands in for Bedrock's spatial biome blending of the sky colour
    vvBiomeSkyAmbient   = mix(vvBiomeSkyAmbient,   vec4(targetSkyAmbient, 1.0), k);

    float uwSec = (isEyeInWater == 1) ? min(vvAirPhase.y + dt, 60.0) : 0.0;
    vvAirPhase.y = uwSec;
    vvAirPhase.z = bedrockWaterTransitionFogEnd(uwSec, max(vvWaterFogColEnd.a, 1.0));
}
