#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

#include "/lib/iris/settings.glsl"
#include "/lib/data/bedrock_lighting.glsl"
#include "/lib/bedrock/atmosphere.glsl"
#include "/lib/bedrock/biome_medium.glsl"
#include "/lib/bedrock/sky_ambient.glsl"

uniform mat4 gbufferModelViewInverse;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float sunAngle;
uniform float rainStrength;
uniform float thunderStrength;
uniform ivec2 eyeBrightnessSmooth;
#if defined(VV_DIM_OVERWORLD)
uniform int isEyeInWater;
#endif

out vec2 vTexCoord;

// Screen-constant lighting & sky parameters computed once per fullscreen vertex (<= 15 locations)
flat out vec4 vTimeEye;       // (brTime, sunIllumOrbital, moonIllumOrbital, eyeSkyLight)
flat out vec4 vWorldSunUse;   // (worldSunDir.xyz, useSun ? 1.0 : 0.0)
flat out vec4 vWorldMoonInt;  // (worldMoonDir.xyz, skyIntensity)
#if defined(VV_DIM_OVERWORLD)
flat out vec3 vDirectLightDir;
flat out vec3 vWorldLightDir;
flat out vec3 vDirectLightRad;
flat out vec3 vSkyTint;
flat out vec4 vSkySun;        // (skyP.sunCol, skyP.sunIll)
flat out vec4 vSkyMoon;       // (skyP.moonCol, skyP.moonIll)
flat out vec4 vSkyZenith;     // (skyP.zenith, skyP.rayleighStr)
flat out vec4 vSkyHorizon;    // (skyP.horizon, skyP.sunMieStr)
flat out vec4 vSkyStops;      // (skyP.fogMin, skyP.fogStart, skyP.fogMieStart, skyP.fogMax)
flat out vec4 vUpSkyMie;      // (upSky.xyz, skyP.moonMieStr)
flat out vec4 vUwFogGlare;    // (uwFogRad.xyz, skyP.glareShape)
#endif

void main() {
    gl_Position = ftransform();
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;

    // Iris sunAngle (0.0=sunrise, 0.25=noon, 0.5=sunset, 0.75=midnight) -> Bedrock normalized time
    float brTime = fract(sunAngle - 0.25);
    float sunIllumOrbital  = vvSunIlluminance(brTime);
    float moonIllumOrbital = vvMoonIlluminance(brTime);
    vec3 sunCol  = vvSunColor(brTime);
    vec3 moonCol = vvMoonColor(brTime);

    vec3 worldSunDir  = normalize(mat3(gbufferModelViewInverse) * normalize(sunPosition));
    vec3 worldMoonDir = normalize(mat3(gbufferModelViewInverse) * normalize(moonPosition));
    float eyeSkyLight = clamp(float(eyeBrightnessSmooth.y) / 240.0, 0.0, 1.0);
    bool useSun = vvDirectionalIsSun(brTime);
    float skyIntensity = vvSkyAmbientIntensity(sunIllumOrbital, moonIllumOrbital);

    vTimeEye      = vec4(brTime, sunIllumOrbital, moonIllumOrbital, eyeSkyLight);
    vWorldSunUse  = vec4(worldSunDir, useSun ? 1.0 : 0.0);
    vWorldMoonInt = vec4(worldMoonDir, skyIntensity);

#if defined(VV_DIM_OVERWORLD)
    float sunIllum  = sunIllumOrbital  * (1.0 - rainStrength);
    float moonIllum = moonIllumOrbital * (1.0 - rainStrength);
    vec3 L = normalize(useSun ? sunPosition : moonPosition);
    vDirectLightDir = L;
    vWorldLightDir  = normalize(mat3(gbufferModelViewInverse) * L);
    vDirectLightRad = useSun
        ? (sunCol * sunIllum * vvSunDirectionalFade(brTime))
        : (moonCol * moonIllum * vvMoonDirectionalFade(brTime));
    vSkyTint = (isEyeInWater == 1)
        ? vec3(0.083125, 0.49386, 0.860588)
        : vvSkyAmbientColor(rainStrength);

    BedrockSkyParams skyP = buildBedrockSkyParams(brTime, rainStrength, thunderStrength);
    vec3 upSky = evaluateBedrockSkyFast(vec3(0.0, 1.0, 0.0), worldSunDir, worldMoonDir, skyP);
    vec3 uwFogRad = vec3(0.083125, 0.49386, 0.860588) * (skyIntensity * 0.12 * VV_INV_4PI + VV_OVERWORLD_AMBIENT);

    vSkySun     = vec4(skyP.sunCol, skyP.sunIll);
    vSkyMoon    = vec4(skyP.moonCol, skyP.moonIll);
    vSkyZenith  = vec4(skyP.zenith, skyP.rayleighStr);
    vSkyHorizon = vec4(skyP.horizon, skyP.sunMieStr);
    vSkyStops   = vec4(skyP.fogMin, skyP.fogStart, skyP.fogMieStart, skyP.fogMax);
    vUpSkyMie   = vec4(upSky, skyP.moonMieStr);
    vUwFogGlare = vec4(uwFogRad, skyP.glareShape);
#endif
}
