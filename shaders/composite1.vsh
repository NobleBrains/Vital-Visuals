#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

#include "/lib/iris/settings.glsl"
#include "/lib/config.glsl"
#include "/lib/data/bedrock_lighting.glsl"
#include "/lib/bedrock/atmosphere.glsl"
uniform vec3 fogColor;
#include "/lib/bedrock/water.glsl"

uniform mat4 gbufferModelViewInverse;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float sunAngle;
uniform float rainStrength;
uniform float thunderStrength;

out vec2 vTexCoord;

// Screen-constant water shading & sky parameters computed once per fullscreen vertex (<= 15 locations)
flat out vec4 vWaterTimeEye;  // (brTime, eyeSkyLight, useSun ? 1.0 : 0.0, skyIntensity)
flat out vec4 vWaterSun;      // (worldSunDir, sunIllumDirect)
flat out vec4 vWaterMoon;     // (worldMoonDir, moonIllumDirect)
flat out vec4 vWaterSunCol;   // (sunCol, sunDirectionalFade)
flat out vec4 vWaterMoonCol;  // (moonCol, moonDirectionalFade)
flat out vec4 vWaterSkyAmb;   // (skyAmbientColor, 0.0)
flat out vec3 vDimAmbient;    // vvWaterDimAmbient()
#if defined(VV_DIM_OVERWORLD)
flat out vec4 vSkySun;
flat out vec4 vSkyMoon;
flat out vec4 vSkyZenith;
flat out vec4 vSkyHorizon;
flat out vec4 vSkyStops;
flat out vec4 vSkyMisc;       // (moonMieStr, glareShape, 0, 0)
flat out vec3 vUwFogRad;
#endif

void main() {
    gl_Position = ftransform();
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;

    float brTime = fract(sunAngle - 0.25);
    float eyeSkyLight = clamp(float(eyeBrightnessSmooth.y) / 240.0, 0.0, 1.0);
    float sunIllumOrbital  = vvSunIlluminance(brTime);
    float moonIllumOrbital = vvMoonIlluminance(brTime);
    float sunIllumDirect   = sunIllumOrbital  * (1.0 - rainStrength);
    float moonIllumDirect  = moonIllumOrbital * (1.0 - rainStrength);
    vec3 sunCol  = vvSunColor(brTime);
    vec3 moonCol = vvMoonColor(brTime);
    vec3 worldSunDir  = normalize(mat3(gbufferModelViewInverse) * normalize(sunPosition));
    vec3 worldMoonDir = normalize(mat3(gbufferModelViewInverse) * normalize(moonPosition));
    bool useSun = vvDirectionalIsSun(brTime);
    float skyIntensity = VV_SKY_INDIRECT_MULT * (sunIllumOrbital + moonIllumOrbital);

    vWaterTimeEye = vec4(brTime, eyeSkyLight, useSun ? 1.0 : 0.0, skyIntensity);
    vWaterSun     = vec4(worldSunDir, sunIllumDirect);
    vWaterMoon    = vec4(worldMoonDir, moonIllumDirect);
    vWaterSunCol  = vec4(sunCol, vvSunDirectionalFade(brTime));
    vWaterMoonCol = vec4(moonCol, vvMoonDirectionalFade(brTime));
    vWaterSkyAmb  = vec4(vvSkyAmbientColor(rainStrength), 0.0);
    vDimAmbient   = vvWaterDimAmbient();

#if defined(VV_DIM_OVERWORLD)
    BedrockSkyParams skyP = buildBedrockSkyParams(brTime, rainStrength, thunderStrength);
    vSkySun     = vec4(skyP.sunCol, skyP.sunIll);
    vSkyMoon    = vec4(skyP.moonCol, skyP.moonIll);
    vSkyZenith  = vec4(skyP.zenith, skyP.rayleighStr);
    vSkyHorizon = vec4(skyP.horizon, skyP.sunMieStr);
    vSkyStops   = vec4(skyP.fogMin, skyP.fogStart, skyP.fogMieStart, skyP.fogMax);
    vSkyMisc    = vec4(skyP.moonMieStr, skyP.glareShape, 0.0, 0.0);
    float uwSkyInt = vvSkyAmbientIntensity(sunIllumOrbital, moonIllumOrbital);
    vUwFogRad   = vec3(0.083125, 0.49386, 0.860588) * (uwSkyInt * 0.12 * VV_INV_4PI + VV_OVERWORLD_AMBIENT);
#endif
}
