#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — 1:1 Port of Bedrock WeatherForwardPBR (Rain & Snow)
//
// Spec:
//   - bedrock_shaders/WeatherForwardPBR/ForwardPBRTransparent/Fragment_cc5647e4cc.glsl
//       line 58 (pow 2.2 albedo decode),
//       line 169 (sky^5 indirect sky ambient + blocklight + ambient floor)

#include "/lib/data/bedrock_lighting.glsl"
#include "/lib/bedrock/atmosphere.glsl"
#include "/lib/bedrock/fog.glsl"
#include "/lib/bedrock/ambient.glsl"
#include "/lib/bedrock/biome_medium.glsl"
#include "/lib/bedrock/sky_ambient.glsl"

uniform sampler2D gtexture;
uniform float rainStrength;
#if !defined(VV_DIM_OVERWORLD)
uniform float thunderStrength;
uniform vec3 fogColor;
#endif

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in vec3 vWorldVec;
flat in vec4 vWeatherSun;
flat in vec4 vWeatherMoon;
flat in vec4 vWeatherSky;
#if defined(VV_DIM_OVERWORLD)
flat in vec4 vSkySun;
flat in vec4 vSkyMoon;
flat in vec4 vSkyZenith;
flat in vec4 vSkyHorizon;
flat in vec4 vSkyStops;
flat in vec4 vSkyMisc;
#endif

// Rain/snow go to their own buffer (colortex14, free until composite22): composite1.fsh re-shades every water pixel
// from the G-buffer and would overwrite rain blended into colortex0. Blend (shaders.properties) accumulates
// premultiplied colour + coverage; composite1.fsh lays it over the finished scene.
/* RENDERTARGETS: 14 */
layout(location = 0) out vec4 outScene;

void main() {
    vec4 tex = texture(gtexture, vTexCoord);
    float alpha = tex.a * vColor.a;
    if (alpha < 0.01) {
        discard;
    }

    vec3 albedoLin = pow(max(tex.rgb * vColor.rgb, vec3(0.0)), vec3(2.2));
    float blockLight = vLmCoord.x;
    float skyLight   = vLmCoord.y;

    vec3 blockAmbient = bedrockBlockAmbient(blockLight);
    // WeatherForwardPBR line 131: mix(sky^5, sky^3, CameraLightIntensity.y)
    vec3 skyAmbient   = vWeatherSky.rgb * bedrockSkyAmbientCurve(skyLight, vWeatherSky.w);
    vec3 totalAmbient = max(blockAmbient + skyAmbient, vec3(VV_OVERWORLD_AMBIENT));

    vec3 color = albedoLin * totalAmbient;

    // Distance fog so rain/snow blends smoothly into the overcast horizon
    float viewDist = length(vWorldVec);
    vec3 worldDir  = vWorldVec / max(viewDist, 1e-6);
#if defined(VV_DIM_OVERWORLD)
    BedrockSkyParams skyP;
    skyP.sunCol      = vSkySun.rgb;
    skyP.sunIll      = vSkySun.a;
    skyP.moonCol     = vSkyMoon.rgb;
    skyP.moonIll     = vSkyMoon.a;
    skyP.zenith      = vSkyZenith.rgb;
    skyP.rayleighStr = vSkyZenith.a;
    skyP.horizon     = vSkyHorizon.rgb;
    skyP.sunMieStr   = vSkyHorizon.a;
    skyP.fogMin      = vSkyStops.x;
    skyP.fogStart    = vSkyStops.y;
    skyP.fogMieStart = vSkyStops.z;
    skyP.fogMax      = vSkyStops.w;
    skyP.moonMieStr  = vSkyMisc.x;
    skyP.glareShape  = vSkyMisc.y;
    float unusedFog;
    color = applyBedrockDistanceFogFast(
        color, viewDist, far,
        worldDir, vWeatherSun.xyz, vWeatherMoon.xyz,
        rainStrength, skyLight, vWeatherMoon.w, skyP, unusedFog
    );
#else
    color = applyBedrockDistanceFog(
        color, viewDist, far,
        worldDir, vWeatherSun.xyz, vWeatherMoon.xyz,
        vWeatherSun.w, rainStrength, thunderStrength,
        skyLight, vWeatherMoon.w, fogColor
    );
#endif

    outScene = vec4(max(color, vec3(0.0)), alpha);
}
