#include "/lib/iris/mers.glsl"

uniform sampler2D gtexture;
uniform sampler2D specular;
uniform sampler2D normals;
#if !defined(VV_NO_ALPHA_TEST)
uniform float alphaTestRef;
#endif

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in vec3 vGeomWorldN;
in vec3 vNormal;
in vec4 vTangent;
#if defined(VV_EMISSIVE_FALLBACK)
#include "/lib/iris/emissive_fallback.glsl"
flat in float vBlockId;
#endif

// Opaque terrain skips colortex0: deferred lights every pixel flagged colortex4.a = 1 without reading colortex0
// (saves 8 bytes/fragment). The hand (VV_HAND_PASS) keeps its simple forward colour: Iris draws translucent held
// items (glass, ice; gbuffers_hand_water falls back to gbuffers_hand) after deferred, so colortex0 is all they show.
#if defined(VV_HAND_PASS)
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
#if !defined(VV_NO_ALPHA_TEST)
    if (tex.a < max(alphaTestRef, 0.1)) {
        discard;
    }
#endif

    // Bedrock RenderChunkPrepass: albedo = texture * vertex colour, where the vertex colour carries biome
    // tint x face shading x AO (all in sRGB, linearised later with pow 2.2 -> AO/shade hit every light).
    // Iris separateAo=true delivers the AO in vColor.a, oldLighting=true the face shading in vColor.rgb.
    float ao = vColor.a;
    vec3 albedoSrgb = tex.rgb * vColor.rgb * ao;
    vec2 lm = vLmCoord;

    vec4 specSample = texture(specular, vTexCoord);
    BedrockMers mers = decodeLabPbrMers(specSample);
#if defined(VV_EMISSIVE_FALLBACK)
    mers = vvMaterialFallback(mers, specSample, tex.rgb, vBlockId);
#endif
    vec4 normSample = texture(normals, vTexCoord);
    vec3 N = normalize(vNormal);
    if (dot(normSample.rgb, normSample.rgb) >= 1e-4) {
        vec2 nxy = normSample.xy * 2.0 - 1.0;
        float nxy2 = dot(nxy, nxy);
        if (nxy2 >= 1e-4) {
            vec3 T = vTangent.xyz - N * dot(vTangent.xyz, N);
            float tLen = length(T);
            if (tLen > 1e-4) {
                T /= tLen;
            } else {
                vec3 up = abs(N.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
                T = normalize(cross(up, N));
            }
            vec3 B = cross(N, T) * (vTangent.w < 0.0 ? -1.0 : 1.0);
            float nz = sqrt(max(1.0 - nxy2, 0.0));
            N = normalize(T * nxy.x + B * nxy.y + N * max(nz, 1e-4));
        }
    }

#if defined(VV_HAND_PASS)
    float simpleLight = max(0.08, max(lm.x, lm.y)) * ao;
    outScene = vec4(pow(max(albedoSrgb, vec3(0.0)), vec3(2.2)) * simpleLight, tex.a);
#endif
    outAlbedo = vec4(albedoSrgb, tex.a);
    outNormal = vec4(N * 0.5 + 0.5, 1.0);
    outMers = vec4(mers.metalness, sqrt(mers.emissive), mers.roughness, mers.subsurface);
    // B = 1: 0.5 is the water flag of composite1.fsh, and glass in front keeps this value now (the AO is in the albedo)
#if defined(VV_HAND_PASS)
    // B = 0.75 marks the first-person hand for deferred (stable shadow, see deferred_lighting.glsl)
    outLightmap = vec4(lm.x, lm.y, 0.75, 1.0);
#else
    outLightmap = vec4(lm.x, lm.y, 1.0, 1.0);
#endif
    // Interpolated vertex normal = flat face normal (unaffected by normal maps / screen-space derivatives)
    outGeomNormal = vec4(normalize(vGeomWorldN) * 0.5 + 0.5, 1.0);
}
