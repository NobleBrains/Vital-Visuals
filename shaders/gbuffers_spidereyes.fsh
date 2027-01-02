#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

#include "/lib/iris/settings.glsl"
#include "/lib/data/bedrock_lighting.glsl"

uniform sampler2D gtexture;

in vec2 vTexCoord;
in vec4 vColor;

/* RENDERTARGETS: 0,1,3,4 */
layout(location = 0) out vec4 outScene;
layout(location = 1) out vec4 outAlbedo;
layout(location = 2) out vec4 outMers;
layout(location = 3) out vec4 outLightmap;

void main() {
#if VV_DEBUG_VIEW == 5
    discard;
#endif
    vec4 tex = texture(gtexture, vTexCoord);
    vec3 albedoSrgb = tex.rgb * vColor.rgb;
    float alpha = tex.a * vColor.a;
    // Vanilla *_eyes.png stores black (rgb=0, a=1) on non-eye pixels: discard so mob faces stay intact
    if (alpha < 0.01 || max(albedoSrgb.r, max(albedoSrgb.g, albedoSrgb.b)) < 0.02) {
        discard;
    }
    const float eyeEmissive = 0.15;
    vec3 albedoLin = pow(max(albedoSrgb, vec3(0.0)), vec3(2.2));
    outScene = vec4(albedoLin * (eyeEmissive * VV_EMISSIVE_MULT), 1.0);
    outAlbedo = vec4(albedoSrgb, 1.0);
    outMers = vec4(0.0, sqrt(eyeEmissive), 1.0, 0.0);
    outLightmap = vec4(1.0, 1.0, 1.0, 1.0);
}
