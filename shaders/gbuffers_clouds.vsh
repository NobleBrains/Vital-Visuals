#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it
#include "/lib/iris/taa_jitter.glsl"
#include "/lib/iris/settings.glsl"
#include "/lib/data/bedrock_lighting.glsl"
#include "/lib/bedrock/atmosphere.glsl"
#include "/lib/bedrock/biome_medium.glsl"
#include "/lib/bedrock/sky_ambient.glsl"
#define VV_CLOUD_TRACK_WRITE
#include "/lib/bedrock/cloud_track.glsl"

uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float sunAngle;
uniform float rainStrength;
uniform float thunderStrength;

out vec2 vTexCoord;
out vec4 vColor;
out vec4 vPlayerPosViewZ;     // (playerPos.xyz, viewPos.z)
flat out vec3 vWorldNormal;
flat out vec4 vCloudSun;      // (worldSunDir.xyz, useSun ? 1.0 : 0.0)
flat out vec4 vCloudMoon;     // (worldMoonDir.xyz, 0.0)
flat out vec3 vCloudLightRad;
flat out vec3 vCloudSkyAmb;
flat out vec3 vCloudUpSky;
flat out vec4 vSkySun;
flat out vec4 vSkyMoon;
flat out vec4 vSkyZenith;
flat out vec4 vSkyHorizon;
flat out vec4 vSkyStops;
flat out vec4 vSkyMisc;       // (moonMieStr, glareShape, 0, 0)

void main() {
    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    gl_Position = gl_ProjectionMatrix * viewPos;
    vvTaaJitter(gl_Position);
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vColor = gl_Color;

    vec3 viewN = normalize(gl_NormalMatrix * gl_Normal);
    vec3 worldN = normalize(mat3(gbufferModelViewInverse) * viewN);
    vec3 playerPos = (gbufferModelViewInverse * viewPos).xyz;
    vPlayerPosViewZ = vec4(playerPos, viewPos.z);
    vWorldNormal = worldN;

    // Cloud drift phase for the cloud shadows: every vertex lies on a cell edge (lib/bedrock/cloud_track.glsl)
    // One writer per 256 vertices: thousands of stores to one address serialize (cost ~1 ms)
    if (worldN.y < -0.5 && (gl_VertexID & 255) < 4) {
        vec3 worldPos = cameraPosition + playerPos;
        float phase = mod(-worldPos.x, VV_CLOUD_CELL_SIZE);
        if (phase > VV_CLOUD_CELL_SIZE - 0.02) phase -= VV_CLOUD_CELL_SIZE;   // same representation for every vertex
        vvCloudMeasure = vec4(phase, worldPos.y, 1.0, 0.0);
        vvCloudColor = vec4(clamp(gl_Color.rgb, 0.0, 1.0), 1.0);   // for the cloud reflections (cloud_reflect.glsl)
    }

    vec3 worldSunDir  = normalize(mat3(gbufferModelViewInverse) * normalize(sunPosition));
    vec3 worldMoonDir = normalize(mat3(gbufferModelViewInverse) * normalize(moonPosition));
    float brTime = fract(sunAngle - 0.25);
    float sunIllumOrbital  = vvSunIlluminance(brTime);
    float moonIllumOrbital = vvMoonIlluminance(brTime);
    bool useSun = vvDirectionalIsSun(brTime);

    vCloudSun  = vec4(worldSunDir, useSun ? 1.0 : 0.0);
    vCloudMoon = vec4(worldMoonDir, 0.0);
    vCloudLightRad = (useSun ? vvSunColor(brTime) * (sunIllumOrbital * vvSunDirectionalFade(brTime))
                             : vvMoonColor(brTime) * (moonIllumOrbital * vvMoonDirectionalFade(brTime)))
                   * (1.0 - rainStrength);
    vCloudSkyAmb = vvSkyAmbientColor(rainStrength) * vvSkyAmbientIntensity(sunIllumOrbital, moonIllumOrbital);

    BedrockSkyParams skyP = buildBedrockSkyParams(brTime, rainStrength, thunderStrength);
    vCloudUpSky = evaluateBedrockSkyFast(vec3(0.0, 1.0, 0.0), worldSunDir, worldMoonDir, skyP);
    vSkySun     = vec4(skyP.sunCol, skyP.sunIll);
    vSkyMoon    = vec4(skyP.moonCol, skyP.moonIll);
    vSkyZenith  = vec4(skyP.zenith, skyP.rayleighStr);
    vSkyHorizon = vec4(skyP.horizon, skyP.sunMieStr);
    vSkyStops   = vec4(skyP.fogMin, skyP.fogStart, skyP.fogMieStart, skyP.fogMax);
    vSkyMisc    = vec4(skyP.moonMieStr, skyP.glareShape, 0.0, 0.0);
}
