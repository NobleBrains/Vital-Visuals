// Entities (gbuffers_entities) and translucent entities (gbuffers_entities_translucent).
//
// VV_ENTITY_TRANSLUCENT: Iris draws ENTITIES_TRANSLUCENT (players and mannequins with a downloaded skin, slime /
// ghast layers, spectator-invisible bodies) and TEXT / TEXT_BG (name tags) with entities_translucent, in the
// translucent phase AFTER deferred lighting. Before, it fell back to gbuffers_entities: its G-buffer writes were never
// lit (skinned players stayed at the unlit placeholder colour, far too dark) and the tag background was opaque.
// Now everything is forward-lit into colortex0 like stained glass (lib/bedrock/forward_translucent.glsl: sun with the
// shadow map, sky/block ambient, IBL, fog); name tags get a flat ambient light like particles. Alpha 0 on the other
// targets leaves the G-buffer of the surface behind untouched.

uniform mat4 gbufferModelViewInverse;
#include "/lib/iris/mers.glsl"
#if defined(VV_ENTITY_TRANSLUCENT)
#include "/lib/iris/settings.glsl"
#include "/lib/config.glsl"
#include "/lib/data/bedrock_lighting.glsl"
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
uniform mat4 gbufferModelView;
uniform vec3 cameraPosition;
#define VV_COLORED_LIGHT_SAMPLE
#include "/lib/bedrock/colored_light.glsl"
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform float sunAngle;
uniform float rainStrength;
uniform float thunderStrength;
// Declares eyeBrightnessSmooth. water.glsl includes it as well: a second declaration here fails on OpenGL.
#include "/lib/bedrock/ambient.glsl"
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
in vec3 vViewPos;
in vec3 vWorldPos;
#endif

uniform sampler2D gtexture;
uniform sampler2D specular;
uniform sampler2D normals;
uniform vec4 entityColor;
uniform int entityId;
uniform float alphaTestRef;

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in vec3 vNormal;
in vec3 vGeomWorldN;
in mat3 vTBN;

#if defined(VV_ENTITY_TRANSLUCENT)
/* RENDERTARGETS: 0,4,5,6 */
layout(location = 0) out vec4 outScene;
layout(location = 1) out vec4 outLightmap;
layout(location = 2) out vec4 outFrontColor;
layout(location = 3) out vec4 outFrontCover;
#else
/* RENDERTARGETS: 1,2,3,4,13 */
layout(location = 0) out vec4 outAlbedo;
layout(location = 1) out vec4 outNormal;
layout(location = 2) out vec4 outMers;
layout(location = 3) out vec4 outLightmap;
layout(location = 4) out vec4 outGeomNormal;
#endif
#if defined(VV_ENTITY_TRANSLUCENT)

// Unlit-surface radiance of the forward particle path (gbuffers_textured): ambient + soft direct, no shadow map
vec3 vvEntityForwardLight(vec3 albedoLin, vec2 lm) {
    float brTime = fract(sunAngle - 0.25);
    float sunIllumOrbital  = vvSunIlluminance(brTime);
    float moonIllumOrbital = vvMoonIlluminance(brTime);
    vec3 blockAmbient = bedrockBlockAmbient(lm.x);
    vec3 skyAmbient = vec3(0.0);
    vec3 direct = vec3(0.0);
#if defined(VV_DIM_OVERWORLD)
    float sky2 = lm.y * lm.y;
    float sky5 = sky2 * sky2 * lm.y;
    skyAmbient = vvSkyAmbientColor(rainStrength) * (vvSkyAmbientIntensity(sunIllumOrbital, moonIllumOrbital) * sky5);
    direct = (vvSunColor(brTime) * sunIllumOrbital + vvMoonColor(brTime) * moonIllumOrbital)
           * ((1.0 - rainStrength) * 0.45 * VV_INV_PI * sky5);
    vec3 dimAmbient = vec3(VV_OVERWORLD_AMBIENT);
#elif defined(VV_DIM_NETHER)
    vec3 dimAmbient = vec3(VV_NETHER_AMBIENT);
#elif defined(VV_DIM_END)
    vec3 dimAmbient = vec3(VV_END_AMBIENT);
#else
    vec3 dimAmbient = vec3(VV_OVERWORLD_AMBIENT);
#endif
    return albedoLin * (max(blockAmbient + skyAmbient, dimAmbient) + direct);
}
#endif

void main() {
    vec4 tex = texture(gtexture, vTexCoord);
#if defined(VV_ENTITY_TRANSLUCENT)
    float alpha = tex.a * vColor.a;
    // Tag background (TEXT_BG): untextured black quad, opacity = vertex alpha only (the texel it reads is arbitrary)
    // Name tags: entityId 1 = Iris' name_tag pseudo entity (entity.properties), set for their text and background
    bool nameTag = entityId == 1;
    bool textBg = nameTag && vColor.a < 0.99 && max(vColor.r, max(vColor.g, vColor.b)) < 0.02;
    if (textBg) {
        alpha = vColor.a;
        tex = vec4(1.0);
    }
    // Only fully transparent texels: Iris' alpha-test reference for TEXT_BG is above the 25 % tag background
    // (vanilla's text background shader has no alpha test), which discarded the whole background.
    if (alpha < 1.0 / 255.0) {
        discard;
    }
#else
    if (tex.a < alphaTestRef) {
        discard;
    }
#endif

    vec3 albedoSrgb = mix(tex.rgb * vColor.rgb, entityColor.rgb, entityColor.a);
    vec2 lm = vLmCoord;

#if defined(VV_ENTITY_TRANSLUCENT)
    vec3 albedoLin = pow(max(albedoSrgb, vec3(0.0)), vec3(2.2));
    outLightmap = outFrontColor = outFrontCover = vec4(0.0);
    if (nameTag) {
        // Flat light like particles (no sun shading on the text). Vanilla draws a tag twice: see-through (faint text +
        // background, Iris draws it after deferred) and depth-tested with opaque text, which Iris draws BEFORE deferred.
        // Opaque texels therefore get the forward flag colortex4.b = 0.25: deferred keeps colortex0 there instead of
        // relighting the terrain G-buffer behind the tag (the text only survived in front of the sky).
        outScene = vec4(max(vvEntityForwardLight(albedoLin, lm), vec3(0.0)), alpha);
        if (alpha > 0.99) {
            outLightmap = vec4(0.0, 0.0, 0.25, 1.0);
        } else {
            outFrontColor = outScene;
            outFrontCover = vec4(1.0, 0.0, 0.0, alpha);
        }
        return;
    }
    BedrockMers fm = decodeLabPbrMers(texture(specular, vTexCoord));
    vec3 fN = decodeLabPbrNormal(texture(normals, vTexCoord), vTBN, vNormal);
    vec3 worldNormal = normalize(vGeomWorldN);
    float shadow = 1.0;
#if defined(VV_DIM_OVERWORLD)
    if (lm.y > 1e-4) {
        float brTime = fract(sunAngle - 0.25);
        vec3 L = normalize(vvDirectionalIsSun(brTime) ? sunPosition : moonPosition);
        vec3 worldLightDir = normalize(mat3(gbufferModelViewInverse) * L);
        shadow = sampleBedrockShadow(vWorldPos - cameraPosition, worldNormal, worldLightDir, length(vViewPos));
    }
#endif
    VV_SET_BLOCK_TINT(vWorldPos, worldNormal);
    vec3 color = shadeBedrockForwardTranslucent(albedoLin, fm, fN, vViewPos, lm, shadow, VV_FOG_FAR);
#if defined(VV_DIM_OVERWORLD)
    if (isEyeInWater == 1) {
        vec4 vol = sampleBedrockVolumetrics(vvVolScatterSampler, gl_FragCoord.xy / vec2(viewWidth, viewHeight), -vViewPos.z);
        color = max(color * vol.a + vol.rgb, vec3(0.0));
    }
#endif
    outScene = vec4(max(color, vec3(0.0)), alpha);
    outFrontColor = outScene;
    outFrontCover = vec4(1.0, 0.0, 0.0, alpha);
#else
    BedrockMers mers = decodeLabPbrMers(texture(specular, vTexCoord));
    vec3 N = decodeLabPbrNormal(texture(normals, vTexCoord), vTBN, vNormal);

    outAlbedo = vec4(albedoSrgb, tex.a);
    outNormal = vec4(N * 0.5 + 0.5, 1.0);
    outMers = vec4(mers.metalness, sqrt(mers.emissive), mers.roughness, mers.subsurface);
    outLightmap = vec4(lm.x, lm.y, 1.0, 1.0);
    // Interpolated vertex normal = flat face normal (unaffected by normal maps / screen-space derivatives)
    outGeomNormal = vec4(normalize(vGeomWorldN) * 0.5 + 0.5, 1.0);
#endif
}
