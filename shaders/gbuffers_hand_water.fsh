#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — translucent held items (Iris gbuffers_hand_water, drawn after deferred and the translucent
// terrain). Before, they fell back to gbuffers_hand, whose placeholder colour (texture x lightmap, no sun/sky, not
// exposure-scaled) made held glass/ice nearly black. Same Bedrock forward shading as placed translucents
// (lib/bedrock/forward_translucent.glsl); one shadow value for the whole hand like the opaque hand in deferred
// (taken half a block from the eye towards the light, unquantized: the hand has its own projection).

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
uniform float alphaTestRef;
#if !defined(VV_DIM_OVERWORLD)
uniform ivec2 eyeBrightnessSmooth;
#endif
uniform vec3 fogColor;
#if defined(VV_DIM_OVERWORLD)
uniform int isEyeInWater;
#include "/lib/bedrock/water.glsl"
#define VV_HAS_UNDERWATER_MEDIA
#endif
#include "/lib/lod/lod_depth.glsl"
#include "/lib/bedrock/forward_translucent.glsl"

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in vec3 vNormal;
in vec3 vViewPos;

// Like the non-water translucents of gbuffers_water.fsh: blend into colortex0, alpha 0 into colortex2/3/4 (keeps the
// water data behind the item intact) and accumulate into the front layer colortex5/6, which composite1.fsh lays over
// the shaded water again (else water in the background would overwrite the item)
/* RENDERTARGETS: 0,2,3,4,5,6 */
layout(location = 0) out vec4 outScene;
layout(location = 1) out vec4 outNormal;
layout(location = 2) out vec4 outWaterDist;
layout(location = 3) out vec4 outLightmap;
layout(location = 4) out vec4 outFrontColor;
layout(location = 5) out vec4 outFrontCover;

void main() {
    vec4 tex = texture(gtexture, vTexCoord);
    float alpha = tex.a * vColor.a;
    if (alpha < max(alphaTestRef, 0.004)) {
        discard;
    }

    vec2 lm = vLmCoord;
    vec3 N = normalize(vNormal);
    vec3 albedoLin = pow(max(tex.rgb * vColor.rgb, vec3(0.0)), vec3(2.2));
    BedrockMers m = decodeLabPbrMers(texture(specular, vTexCoord));
    vec3 worldNormal = normalize(mat3(gbufferModelViewInverse) * N);

    float shadow = 1.0;
#if defined(VV_DIM_OVERWORLD)
    if (lm.y > 1e-4) {
        float brTime = fract(sunAngle - 0.25);
        vec3 L = normalize(vvDirectionalIsSun(brTime) ? sunPosition : moonPosition);
        vec3 worldLightDir = normalize(mat3(gbufferModelViewInverse) * L);
        shadow = sampleBedrockShadow(worldLightDir * 0.5, worldLightDir, worldLightDir, 0.5);
    }
#endif
    VV_SET_BLOCK_TINT(cameraPosition, worldNormal);
    vec3 color = shadeBedrockForwardTranslucent(albedoLin, m, N, vViewPos, lm, shadow, VV_FOG_FAR);

    outScene = vec4(max(color, vec3(0.0)), alpha);
    outNormal = vec4(0.0);
    outWaterDist = vec4(0.0);
    outLightmap = vec4(0.0);
    outFrontColor = outScene;
    outFrontCover = vec4(1.0, 0.0, 0.0, alpha);
}
