#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

#include "/lib/iris/settings.glsl"
#include "/lib/config.glsl"
#include "/lib/data/bedrock_lighting.glsl"
#include "/lib/iris/mers.glsl"
#include "/lib/bedrock/brdf.glsl"
#include "/lib/bedrock/atmosphere.glsl"
#include "/lib/bedrock/ibl.glsl"
#include "/lib/bedrock/fog.glsl"
#if defined(VV_DIM_OVERWORLD)
#define VV_SHADOW_SAMPLE
#include "/lib/bedrock/shadows.glsl"
#endif
#include "/lib/bedrock/water_waves.glsl"
#include "/lib/bedrock/biome_medium.glsl"
#include "/lib/bedrock/sky_ambient.glsl"

uniform sampler2D gtexture;
uniform sampler2D specular;
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
#define VV_COLORED_LIGHT_SAMPLE
#include "/lib/bedrock/colored_light.glsl"
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float sunAngle;
uniform float rainStrength;
uniform float thunderStrength;
uniform float frameTimeCounter;
uniform float alphaTestRef;
#if !defined(VV_DIM_OVERWORLD)
uniform ivec2 eyeBrightnessSmooth;
#endif
uniform vec3 fogColor;
#if defined(VV_DIM_OVERWORLD)
uniform int isEyeInWater;
uniform sampler3D vvVolScatterSampler;
uniform float viewWidth;
uniform float viewHeight;
#include "/lib/bedrock/water.glsl"
#include "/lib/bedrock/volumetrics.glsl"
#define VV_HAS_UNDERWATER_MEDIA
#endif
#include "/lib/lod/lod_depth.glsl"
#include "/lib/bedrock/forward_translucent.glsl"
#include "/lib/bedrock/water_dist.glsl"

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in vec3 vNormal;
in vec3 vTangent;
in float vTangentSign;
in vec3 vViewPos;
in vec3 vWorldPos;
flat in float vBlockId;
#include "/lib/iris/emissive_fallback.glsl"

// Water fills the G-buffer for composite1.fsh (alpha 1 = replace under the alpha blend of shaders.properties):
// normal, water distance (colortex3, 16 bit), lightmap + water flag. Other translucents (glass, ice, ...) blend into
// colortex0 as before (behind the water they are part of the seafloor) and write alpha 0 into colortex2/3/4, which
// leaves the water data intact. They also accumulate into colortex5 (premultiplied colour) / colortex6.r (coverage),
// which every water fragment resets to 0: there remains what lies in front of the nearest water. composite1.fsh
// removes it from colortex0 before shading the water and lays it over the result again. (Before, glass in front of
// water was shaded as seafloor and its colortex4 write erased the water behind it.)
/* RENDERTARGETS: 0,2,3,4,5,6 */
layout(location = 0) out vec4 outScene;
layout(location = 1) out vec4 outNormal;
layout(location = 2) out vec4 outWaterDist;
layout(location = 3) out vec4 outLightmap;
layout(location = 4) out vec4 outFrontColor;
layout(location = 5) out vec4 outFrontCover;

void main() {
#if VV_DEBUG_VIEW == 5 || VV_DEBUG_VIEW == 6
    discard;
#endif
    vec4 tex = texture(gtexture, vTexCoord);
    float alpha = tex.a * vColor.a;
    if (alpha < max(alphaTestRef, 0.004)) {
        discard;
    }

    vec2 lm = vLmCoord;
    float viewDist = length(vViewPos);
    vec3 N = normalize(vNormal);

    if (abs(vBlockId - 10008.0) < 0.5) {
        vec3 waveViewN = N;
#if VV_WATER_RIPPLES > 0
        if (viewDist < 48.0) {
            vec3 Traw = vTangent - N * dot(vTangent, N);
            float tLen2 = dot(Traw, Traw);
            vec3 T = (tLen2 > 1e-6) ? (Traw * inversesqrt(tLen2))
                                    : normalize(cross(abs(N.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0), N));
            vec3 B = cross(N, T) * vTangentSign;
            waveViewN = computeBedrockWaterNormalFromTexture(gtexture, vTexCoord, mat3(T, B, N), N, viewDist);
        }
#endif

        // Leave opaque HDR colortex0 untouched (alpha=0) so composite1.fsh shades refraction/extinction/SSR
        outScene = vec4(0.0, 0.0, 0.0, 0.0);
        outNormal = vec4(waveViewN * 0.5 + 0.5, 1.0);
        outWaterDist = vec4(vvEncodeWaterDist(viewDist), 0.0, 1.0);
        // colortex4.b = 0.5 marks water pixels cleanly for composite1.fsh
        outLightmap = vec4(lm.x, lm.y, 0.5, 1.0);
        outFrontColor = vec4(0.0, 0.0, 0.0, 1.0);   // reset: translucents drawn so far lie behind this water
        outFrontCover = vec4(0.0, 0.0, 0.0, 1.0);
        return;
    }

    // Non-water translucents (ice, stained glass, slime, honey, portals):
    // 1:1 Bedrock Forward PBR Transparent shading (lib/bedrock/forward_translucent.glsl, shared with Voxy LODs)
    vec3 albedoLin = pow(max(tex.rgb * vColor.rgb, vec3(0.0)), vec3(2.2));
    vec4 specSample = texture(specular, vTexCoord);
    BedrockMers m = vvMaterialFallback(decodeLabPbrMers(specSample), specSample, tex.rgb, vBlockId);
    vec3 worldNormal = normalize(mat3(gbufferModelViewInverse) * N);

    // Pixel-aligned directional shadow (Overworld only)
    float shadow = 1.0;
#if defined(VV_DIM_OVERWORLD)
    if (lm.y > 1e-4) {
        float brTime = fract(sunAngle - 0.25);
        vec3 L = normalize(vvDirectionalIsSun(brTime) ? sunPosition : moonPosition);
        vec3 worldLightDir = normalize(mat3(gbufferModelViewInverse) * L);
        vec3 quantPlayerPos = quantizeBedrockWorldPos(vWorldPos, worldNormal) - cameraPosition;
        shadow = sampleBedrockShadow(quantPlayerPos, worldNormal, worldLightDir, viewDist);
    }
#endif
    VV_SET_BLOCK_TINT(vWorldPos, worldNormal);
    vec3 color = shadeBedrockForwardTranslucent(albedoLin, m, N, vViewPos, lm, shadow, VV_FOG_FAR);
#if defined(VV_DIM_OVERWORLD)
    if (isEyeInWater == 1) {
        vec4 vol = sampleBedrockVolumetrics(vvVolScatterSampler, gl_FragCoord.xy / vec2(viewWidth, viewHeight), -vViewPos.z);
        color = max(color * vol.a + vol.rgb, vec3(0.0));
    }
#endif

    outScene = vec4(max(color, vec3(0.0)), alpha);
    outNormal = vec4(0.0);
    outWaterDist = vec4(0.0);
    outLightmap = vec4(0.0);
    outFrontColor = outScene;
    outFrontCover = vec4(1.0, 0.0, 0.0, alpha);
}
