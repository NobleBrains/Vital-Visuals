#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it
#include "/lib/iris/taa_jitter.glsl"
#include "/lib/iris/settings.glsl"
#include "/lib/data/bedrock_lighting.glsl"
#include "/lib/bedrock/brdf.glsl"
#include "/lib/bedrock/biome_medium.glsl"
#include "/lib/bedrock/sky_ambient.glsl"

uniform float sunAngle;
uniform float rainStrength;
uniform vec3 fogColor;

out vec2 vTexCoord;
out vec2 vLmCoord;
out vec4 vColor;
out vec3 vNormal;
flat out vec3 vSkyScale;
flat out vec3 vDirectScale;
flat out vec3 vDimAmbient;

void main() {
    gl_Position = ftransform();
    vvTaaJitter(gl_Position);
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vec2 rawLm = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    vLmCoord = clamp((rawLm - (0.5 / 16.0)) * (16.0 / 15.0), 0.0, 1.0);
    vColor = gl_Color;
    vNormal = normalize(gl_NormalMatrix * gl_Normal);

    float brTime = fract(sunAngle - 0.25);
    float sunIllumOrbital  = vvSunIlluminance(brTime);
    float moonIllumOrbital = vvMoonIlluminance(brTime);
    float sunIllum  = sunIllumOrbital  * (1.0 - rainStrength);
    float moonIllum = moonIllumOrbital * (1.0 - rainStrength);

#if defined(VV_DIM_OVERWORLD)
    vSkyScale = vvSkyAmbientColor(rainStrength) * vvSkyAmbientIntensity(sunIllumOrbital, moonIllumOrbital);
    vDirectScale = (vvSunColor(brTime) * sunIllum + vvMoonColor(brTime) * moonIllum) * (0.45 * VV_INV_PI);
    vDimAmbient = vec3(VV_OVERWORLD_AMBIENT);
#elif defined(VV_DIM_NETHER)
    vSkyScale = vec3(0.0);
    vDirectScale = vec3(0.0);
    vDimAmbient = vec3(VV_NETHER_AMBIENT);
#elif defined(VV_DIM_END)
    vSkyScale = vec3(0.0);
    vDirectScale = vec3(0.0);
    vDimAmbient = vec3(VV_END_AMBIENT);
#else
    vSkyScale = vec3(0.0);
    vDirectScale = vec3(0.0);
    vDimAmbient = vec3(VV_OVERWORLD_AMBIENT);
#endif
}
