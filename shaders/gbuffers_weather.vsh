#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it
#include "/lib/iris/taa_jitter.glsl"
#include "/lib/data/bedrock_lighting.glsl"
#include "/lib/bedrock/atmosphere.glsl"
#include "/lib/bedrock/ambient.glsl"
#include "/lib/bedrock/biome_medium.glsl"
#include "/lib/bedrock/sky_ambient.glsl"

// Rain/snow column de-aliasing.
// Vanilla (net.minecraft.client.renderer.WeatherEffectRenderer#prepareInstances) draws one vertical
// quad per block column, centred on the block centre and oriented perpendicular to the direction
// from the camera's *block* centre. Along the 4 cardinal and 4 diagonal directions all columns lie
// on one line through the player, so their quads stack on top of each other on screen: measured
// rain density there is 53 % (vanilla without shaders 67 %) of the other directions.
// Fix: recover the column centre from each vertex, move the column by a fixed per-column random
// offset (breaks the grid alignment) and face the quad exactly towards the camera.

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float sunAngle;
uniform float rainStrength;
uniform float thunderStrength;

out vec2 vTexCoord;
out vec2 vLmCoord;
out vec4 vColor;
out vec3 vWorldVec;
flat out vec4 vWeatherSun;     // (worldSunDir.xyz, brTime)
flat out vec4 vWeatherMoon;    // (worldMoonDir.xyz, eyeSkyLight)
flat out vec4 vWeatherSky;     // (skyTint * skyIntensity, cameraSkyLight)
#if defined(VV_DIM_OVERWORLD)
flat out vec4 vSkySun;
flat out vec4 vSkyMoon;
flat out vec4 vSkyZenith;
flat out vec4 vSkyHorizon;
flat out vec4 vSkyStops;
flat out vec4 vSkyMisc;        // (moonMieStr, glareShape, 0, 0)
#endif

const float VV_WEATHER_JITTER = 0.35; // max lateral column offset in blocks (columns stay inside their block)

vec2 vvWeatherHash(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.xx + q.yz) * q.zy);
}

vec3 vvDeAliasWeather(vec3 playerPos) {
    vec2 camFloor = floor(cameraPosition.xz);
    vec2 camFrac = cameraPosition.xz - camFloor;
    vec2 camBlockCentre = vec2(0.5);
    vec2 w = playerPos.xz + camFrac;                // vertex relative to camFloor (keeps float32 precision at |x|,|z| > 100k)
    vec2 base = floor(w - 0.5) + 0.5;               // the 4 block centres around the vertex
    for (int i = 0; i < 4; i++) {
        vec2 c = base + vec2(float(i & 1), float(i >> 1));
        vec2 d = w - c;
        vec2 toCol = c - camBlockCentre;
        float lenTo = length(toCol);
        if (lenTo < 0.5 || abs(length(d) - 0.5) > 0.01) {
            continue;
        }
        vec2 h0 = 0.5 * vec2(-toCol.y, toCol.x) / lenTo; // vanilla half-extent (x1 - centre)
        if (abs(dot(d, h0)) < 0.24) {
            continue;                                // d is not parallel to the vanilla quad
        }
        float side = sign(dot(d, h0));
        vec2 cNew = c + (vvWeatherHash(mod(camFloor + floor(c), 4096.0) + 0.5 * vec2(17.0, 31.0)) * 2.0 - 1.0) * VV_WEATHER_JITTER;
        vec2 toCam = cNew - camFrac;
        float lenCam = max(length(toCam), 1e-3);
        vec2 hNew = 0.5 * vec2(-toCam.y, toCam.x) / lenCam;
        vec2 wNew = cNew + side * hNew;
        return vec3(wNew.x - camFrac.x, playerPos.y, wNew.y - camFrac.y);
    }
    return playerPos;
}

void main() {
    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    vec3 playerPos = mat3(gbufferModelViewInverse) * viewPos.xyz + gbufferModelViewInverse[3].xyz;
    vec3 newPlayer = vvDeAliasWeather(playerPos);
    viewPos.xyz += mat3(gbufferModelView) * (newPlayer - playerPos);

    gl_Position = gl_ProjectionMatrix * viewPos;
    vvTaaJitter(gl_Position);
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vec2 rawLm = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    vLmCoord = clamp((rawLm - (0.5 / 16.0)) * (16.0 / 15.0), 0.0, 1.0);
    vColor = gl_Color;
    vWorldVec = mat3(gbufferModelViewInverse) * viewPos.xyz;

    float brTime = fract(sunAngle - 0.25);
    float sunIllumOrbital  = vvSunIlluminance(brTime);
    float moonIllumOrbital = vvMoonIlluminance(brTime);
    vec3 worldSunDir  = normalize(mat3(gbufferModelViewInverse) * normalize(sunPosition));
    vec3 worldMoonDir = normalize(mat3(gbufferModelViewInverse) * normalize(moonPosition));
    float eyeSkyLight = clamp(float(eyeBrightnessSmooth.y) / 240.0, 0.0, 1.0);

    vWeatherSun  = vec4(worldSunDir, brTime);
    vWeatherMoon = vec4(worldMoonDir, eyeSkyLight);
    vWeatherSky  = vec4(vvSkyAmbientColor(rainStrength) * vvSkyAmbientIntensity(sunIllumOrbital, moonIllumOrbital),
                        VV_CAMERA_SKY_LIGHT);
#if defined(VV_DIM_OVERWORLD)
    BedrockSkyParams skyP = buildBedrockSkyParams(brTime, rainStrength, thunderStrength);
    vSkySun     = vec4(skyP.sunCol, skyP.sunIll);
    vSkyMoon    = vec4(skyP.moonCol, skyP.moonIll);
    vSkyZenith  = vec4(skyP.zenith, skyP.rayleighStr);
    vSkyHorizon = vec4(skyP.horizon, skyP.sunMieStr);
    vSkyStops   = vec4(skyP.fogMin, skyP.fogStart, skyP.fogMieStart, skyP.fogMax);
    vSkyMisc    = vec4(skyP.moonMieStr, skyP.glareShape, 0.0, 0.0);
#endif
}
