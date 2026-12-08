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
uniform mat4 gbufferModelViewInverse;
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float sunAngle;
uniform float rainStrength;
uniform float thunderStrength;
uniform vec3 fogColor;

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in vec3 vViewPos;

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
    vec2 lm = clamp((vLmCoord - (0.5 / 16.0)) * (16.0 / 15.0), 0.0, 1.0);
    float blockLight = lm.x;
    float skyLight   = lm.y;

    float brTime = fract(sunAngle - 0.25);
    float sunIllumOrbital  = vvSunIlluminance(brTime);
    float moonIllumOrbital = vvMoonIlluminance(brTime);

    vec3 skyTint = vvSkyAmbientColor(rainStrength);
    float skyIntensity = vvSkyAmbientIntensity(sunIllumOrbital, moonIllumOrbital);
    float sky2 = skyLight * skyLight;
    float sky5 = sky2 * sky2 * skyLight;

    vec3 blockAmbient = bedrockBlockAmbient(blockLight);
    // WeatherForwardPBR line 131: mix(sky^5, sky^3, CameraLightIntensity.y)
    vec3 skyAmbient   = skyTint * (skyIntensity * bedrockSkyAmbientCurve(skyLight, VV_CAMERA_SKY_LIGHT));
    vec3 totalAmbient = max(blockAmbient + skyAmbient, vec3(VV_OVERWORLD_AMBIENT));

    vec3 color = albedoLin * totalAmbient;

    // Distance fog so rain/snow blends smoothly into the overcast horizon
    vec3 viewDir = normalize(vViewPos);
    vec3 worldDir = normalize((gbufferModelViewInverse * vec4(viewDir, 0.0)).xyz);
    vec3 worldSunDir  = normalize(mat3(gbufferModelViewInverse) * normalize(sunPosition));
    vec3 worldMoonDir = normalize(mat3(gbufferModelViewInverse) * normalize(moonPosition));
    float eyeSkyLight = clamp(float(eyeBrightnessSmooth.y) / 240.0, 0.0, 1.0);
    color = applyBedrockDistanceFog(
        color, length(vViewPos), far,
        worldDir, worldSunDir, worldMoonDir,
        brTime, rainStrength, thunderStrength,
        skyLight, eyeSkyLight, fogColor
    );

    outScene = vec4(max(color, vec3(0.0)), alpha);
}
