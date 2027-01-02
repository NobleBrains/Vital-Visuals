#include "/lib/iris/taa_jitter.glsl"
uniform mat4 gbufferModelViewInverse;

in vec4 at_tangent;

out vec2 vTexCoord;
out vec2 vLmCoord;
out vec4 vColor;
out vec3 vGeomWorldN;
out vec3 vNormal;
out vec4 vTangent;

#if defined(VV_EMISSIVE_FALLBACK)
in vec4 mc_Entity;
flat out float vBlockId;   // material fallback without a PBR pack (lib/iris/emissive_fallback.glsl)
#endif

void main() {
    gl_Position = ftransform();
    vvTaaJitter(gl_Position);
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vec2 rawLm = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    vLmCoord = clamp((rawLm - (0.5 / 16.0)) * (16.0 / 15.0), 0.0, 1.0);
    vColor = gl_Color;
#if defined(VV_EMISSIVE_FALLBACK)
    vBlockId = mc_Entity.x;
#endif

    vec3 N = normalize(gl_NormalMatrix * gl_Normal);
    vNormal = N;
    vTangent = vec4(gl_NormalMatrix * at_tangent.xyz, at_tangent.w);
    vGeomWorldN = normalize(mat3(gbufferModelViewInverse) * N);
}
