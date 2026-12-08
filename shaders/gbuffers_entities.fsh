#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

#include "/lib/iris/color.glsl"
#include "/lib/iris/mers.glsl"

uniform sampler2D gtexture;
uniform sampler2D specular;
uniform sampler2D normals;
uniform vec4 entityColor;
uniform float alphaTestRef;
uniform mat4 gbufferModelViewInverse;

in vec2 vTexCoord;
in vec2 vLmCoord;
in vec4 vColor;
in vec3 vNormal;
in mat3 vTBN;

/* RENDERTARGETS: 0,1,2,3,4,13 */
layout(location = 0) out vec4 outScene;
layout(location = 1) out vec4 outAlbedo;
layout(location = 2) out vec4 outNormal;
layout(location = 3) out vec4 outMers;
layout(location = 4) out vec4 outLightmap;
layout(location = 5) out vec4 outGeomNormal;

void main() {
    vec4 tex = texture(gtexture, vTexCoord);
    if (tex.a < alphaTestRef) {
        discard;
    }

    vec3 albedoSrgb = mix(tex.rgb * vColor.rgb, entityColor.rgb, entityColor.a);
    vec3 albedoLin = pow(max(albedoSrgb, vec3(0.0)), vec3(2.2));
    vec2 lm = clamp((vLmCoord - (0.5 / 16.0)) * (16.0 / 15.0), 0.0, 1.0);

    BedrockMers mers = decodeLabPbrMers(texture(specular, vTexCoord));
    vec3 N = decodeLabPbrNormal(texture(normals, vTexCoord), vTBN, vNormal);

    float simpleLight = max(0.08, max(lm.x, lm.y));
    outScene = vec4(albedoLin * simpleLight, tex.a);
    outAlbedo = vec4(albedoSrgb, tex.a);
    outNormal = vec4(N * 0.5 + 0.5, 1.0);
    outMers = vec4(mers.metalness, mers.emissive, mers.roughness, mers.subsurface);
    outLightmap = vec4(lm.x, lm.y, 1.0, 1.0);
    // Interpolated vertex normal = flat face normal (unaffected by normal maps / screen-space derivatives)
    vec3 geomWorldN = normalize(mat3(gbufferModelViewInverse) * vNormal);
    outGeomNormal = vec4(geomWorldN * 0.5 + 0.5, 1.0);
}
