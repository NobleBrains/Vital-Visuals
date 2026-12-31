#include "/lib/iris/color.glsl"
#include "/lib/iris/mers.glsl"

uniform sampler2D gtexture;
uniform sampler2D specular;
uniform sampler2D normals;
uniform float alphaTestRef;
uniform mat4 gbufferModelViewInverse;

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in vec3 vNormal;
in mat3 vTBN;
#if defined(VV_EMISSIVE_FALLBACK)
#include "/lib/iris/emissive_fallback.glsl"
flat in vec3 vEmit;
#endif

// Terrain skips colortex0: deferred lights every pixel flagged colortex4.a = 1 without reading colortex0 (saves
// 8 bytes per fragment, ~0.3 ms of terrain at 2057x1286). The hand keeps its simple forward colour.
#if defined(VV_OPAQUE_FORWARD_SCENE)
/* RENDERTARGETS: 0,1,2,3,4,13 */
layout(location = 0) out vec4 outScene;
layout(location = 1) out vec4 outAlbedo;
layout(location = 2) out vec4 outNormal;
layout(location = 3) out vec4 outMers;
layout(location = 4) out vec4 outLightmap;
layout(location = 5) out vec4 outGeomNormal;
#else
/* RENDERTARGETS: 1,2,3,4,13 */
layout(location = 0) out vec4 outAlbedo;
layout(location = 1) out vec4 outNormal;
layout(location = 2) out vec4 outMers;
layout(location = 3) out vec4 outLightmap;
layout(location = 4) out vec4 outGeomNormal;
#endif

void main() {
    vec4 tex = texture(gtexture, vTexCoord);
    if (tex.a < max(alphaTestRef, 0.1)) {
        discard;
    }

    // Bedrock RenderChunkPrepass: albedo = texture * vertex colour, where the vertex colour carries biome
    // tint x face shading x AO (all in sRGB, linearised later with pow 2.2 -> AO/shade hit every light).
    // Iris separateAo=true delivers the AO in vColor.a, oldLighting=true the face shading in vColor.rgb.
    float ao = vColor.a;
    vec3 albedoSrgb = tex.rgb * vColor.rgb * ao;
    vec2 lm = clamp((vLmCoord - (0.5 / 16.0)) * (16.0 / 15.0), 0.0, 1.0);

    vec4 specSample = texture(specular, vTexCoord);
    BedrockMers mers = decodeLabPbrMers(specSample);
#if defined(VV_EMISSIVE_FALLBACK)
    mers.emissive = vvEmissiveFallback(mers.emissive, specSample, tex.rgb, vEmit);
#endif
    vec3 N = decodeLabPbrNormal(texture(normals, vTexCoord), vTBN, vNormal);

#if defined(VV_OPAQUE_FORWARD_SCENE)
    float simpleLight = max(0.08, max(lm.x, lm.y)) * ao;
    outScene = vec4(pow(max(albedoSrgb, vec3(0.0)), vec3(2.2)) * simpleLight, tex.a);
#endif
    outAlbedo = vec4(albedoSrgb, tex.a);
    outNormal = vec4(N * 0.5 + 0.5, 1.0);
    outMers = vec4(mers.metalness, mers.emissive, mers.roughness, mers.subsurface);
    // B = 1: 0.5 is the water flag of composite1.fsh, and glass in front keeps this value now (the AO is in the albedo)
#if defined(VV_OPAQUE_FORWARD_SCENE)
    // B = 0.75 marks the first-person hand for deferred (stable shadow, see deferred_lighting.glsl)
    outLightmap = vec4(lm.x, lm.y, 0.75, 1.0);
#else
    outLightmap = vec4(lm.x, lm.y, 1.0, 1.0);
#endif
    // Interpolated vertex normal = flat face normal (unaffected by normal maps / screen-space derivatives)
    vec3 geomWorldN = normalize(mat3(gbufferModelViewInverse) * vNormal);
    outGeomNormal = vec4(geomWorldN * 0.5 + 0.5, 1.0);
}
