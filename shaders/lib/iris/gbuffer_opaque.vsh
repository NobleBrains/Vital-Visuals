#include "/lib/iris/taa_jitter.glsl"
in vec4 at_tangent;

out vec2 vTexCoord;
out vec2 vLmCoord;
out vec4 vColor;
out vec3 vNormal;
out mat3 vTBN;

#if defined(VV_EMISSIVE_FALLBACK)
#include "/lib/iris/emissive_fallback.glsl"
in vec4 mc_Entity;
in vec4 mc_midTexCoord;
uniform sampler2D gtexture;
flat out vec3 vEmit;
#endif

void main() {
    gl_Position = ftransform();
    vvTaaJitter(gl_Position);
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vLmCoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    vColor = gl_Color;
#if defined(VV_EMISSIVE_FALLBACK)
    vEmit = vvEmissiveFallbackSetup(gtexture, mc_Entity.x, vTexCoord, mc_midTexCoord.xy);
#endif

    vec3 N = normalize(gl_NormalMatrix * gl_Normal);
    vec3 T = gl_NormalMatrix * at_tangent.xyz;
    T = T - N * dot(T, N);
    float tLen = length(T);
    if (tLen > 1e-4) {
        T /= tLen;
    } else {
        vec3 up = abs(N.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
        T = normalize(cross(up, N));
    }
    vec3 B = cross(N, T) * (at_tangent.w < 0.0 ? -1.0 : 1.0);
    vNormal = N;
    vTBN = mat3(T, B, N);
}
