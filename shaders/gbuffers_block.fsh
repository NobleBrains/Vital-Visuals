#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

#include "/lib/iris/color.glsl"
#include "/lib/iris/mers.glsl"

uniform sampler2D gtexture;
uniform sampler2D specular;
uniform sampler2D normals;
uniform float alphaTestRef;
uniform mat4 gbufferModelViewInverse;
uniform int blockEntityId;
uniform float frameTimeCounter;
uniform float viewHeight;

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in vec3 vNormal;
in mat3 vTBN;
in vec3 vViewPos;

/* RENDERTARGETS: 0,1,2,3,4,13 */
layout(location = 0) out vec4 outScene;
layout(location = 1) out vec4 outAlbedo;
layout(location = 2) out vec4 outNormal;
layout(location = 3) out vec4 outMers;
layout(location = 4) out vec4 outLightmap;
layout(location = 5) out vec4 outGeomNormal;

// Vanilla Java End Portal 16-layer parallax starfield palette (rendertype_end_portal.fsh)
const vec3 END_PORTAL_COLORS[16] = vec3[16](
    vec3(0.022087, 0.098399, 0.110818),
    vec3(0.011892, 0.095924, 0.089485),
    vec3(0.027636, 0.101689, 0.100326),
    vec3(0.046564, 0.109883, 0.114838),
    vec3(0.064901, 0.114379, 0.112502),
    vec3(0.063761, 0.099937, 0.119997),
    vec3(0.084973, 0.092899, 0.136953),
    vec3(0.084823, 0.056124, 0.121362),
    vec3(0.104847, 0.059624, 0.126470),
    vec3(0.047901, 0.025360, 0.129006),
    vec3(0.064278, 0.071316, 0.131205),
    vec3(0.079016, 0.059507, 0.159532),
    vec3(0.043593, 0.098125, 0.131325),
    vec3(0.062815, 0.081885, 0.113278),
    vec3(0.138234, 0.086160, 0.102030),
    vec3(0.046920, 0.085629, 0.100094)
);

mat2 rot2d(float a) {
    float s = sin(a);
    float c = cos(a);
    return mat2(c, -s, s, c);
}

vec3 renderVanillaEndPortal() {
    // Exact Vanilla Java screen-space End Portal projection (rendertype_end_portal.vsh/fsh):
    // fixed cosmic window that does not swim with player movement!
    vec2 baseUv = gl_FragCoord.xy / max(viewHeight, 1.0);

    // Deep cosmic background (layer 0)
    vec3 col = texture(gtexture, fract(baseUv * 0.65)).rgb * END_PORTAL_COLORS[0];

    // 15 layered starfield planes with vanilla per-layer scale, rotation & gentle scroll
    for (int i = 1; i < 16; ++i) {
        float fi = float(i);
        float scale = 0.6 + fi * 0.28;
        float angle = (fi * fi * 4321.0 + fi * 9.0) * 0.034906585; // degrees -> radians
        float scroll = frameTimeCounter * (0.008 + 0.0018 * fi);
        vec2 uv = rot2d(angle) * (baseUv * scale) + vec2(0.0, scroll);
        vec3 star = texture(gtexture, fract(uv)).rgb;
        col += star * END_PORTAL_COLORS[i];
    }

    // Linearize and give subtle self-luminous HDR glow for Bloom + Auto-Exposure
    return pow(max(col, vec3(0.0)), vec3(2.2)) * 2.2;
}

void main() {
    if (blockEntityId == 10119) {
        vec3 portalRad = renderVanillaEndPortal();
        outScene      = vec4(portalRad, 1.0);
        outAlbedo     = vec4(0.0, 0.0, 0.0, 1.0);
        outNormal     = vec4(0.5, 1.0, 0.5, 1.0);
        outMers       = vec4(0.0, 1.0, 1.0, 0.0);
        // lmData.a = 0.0 -> forward-shaded HDR (skips deferred shadow/ambient/fog overwrite)
        outLightmap   = vec4(0.0, 0.0, 1.0, 0.0);
        outGeomNormal = vec4(0.5, 1.0, 0.5, 1.0);
        return;
    }

    vec4 tex = texture(gtexture, vTexCoord);
    if (tex.a < max(alphaTestRef, 0.1)) {
        discard;
    }

    vec3 albedoSrgb = tex.rgb * vColor.rgb;
    vec3 albedoLin = pow(max(albedoSrgb, vec3(0.0)), vec3(2.2));
    vec2 lm = clamp((vLmCoord - (0.5 / 16.0)) * (16.0 / 15.0), 0.0, 1.0);
    float ao = vColor.a;

    BedrockMers mers = decodeLabPbrMers(texture(specular, vTexCoord));
    vec3 N = decodeLabPbrNormal(texture(normals, vTexCoord), vTBN, vNormal);

    float simpleLight = max(0.08, max(lm.x, lm.y)) * ao;
    outScene = vec4(albedoLin * simpleLight, tex.a);
    outAlbedo = vec4(albedoSrgb, tex.a);
    outNormal = vec4(N * 0.5 + 0.5, 1.0);
    outMers = vec4(mers.metalness, mers.emissive, mers.roughness, mers.subsurface);
    // B = 1: 0.5 is the water flag of composite1.fsh (see lib/iris/gbuffer_opaque.fsh)
    outLightmap = vec4(lm.x, lm.y, 1.0, 1.0);
    vec3 geomWorldN = normalize(mat3(gbufferModelViewInverse) * vNormal);
    outGeomNormal = vec4(geomWorldN * 0.5 + 0.5, 1.0);
}
