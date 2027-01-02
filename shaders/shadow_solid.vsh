#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

#include "/lib/config.glsl"
#include "/lib/bedrock/shadows.glsl"

#if VV_COLORED_LIGHT == 1
#include "/lib/bedrock/colored_light.glsl"
layout(rgba8) uniform writeonly image3D vvVoxel;
uniform int renderStage;
uniform mat4 shadowModelViewInverse;
uniform sampler2D gtexture;
uniform vec3 cameraPosition;
in vec4 at_midBlock;       // xyz: offset to the block centre in 1/64 block, w: light emission 0..15
in vec4 mc_midTexCoord;    // centre of the quad's texture region

void vvVoxelize(vec2 uv) {
    if ((gl_VertexID & 3) != 0) return;
    vec3 playerPos = (shadowModelViewInverse * (gl_ModelViewMatrix * gl_Vertex)).xyz;
    ivec3 idx = ivec3(floor(cameraPosition + playerPos + at_midBlock.xyz / 64.0)) - vvLightVolOrigin(cameraPosition);
    if (!vvInLightVol(idx)) return;
    if (at_midBlock.w > 0.5) {
        vec2 mid = mc_midTexCoord.xy;
        vec2 halfSize = abs(uv - mid);
        vec3 sum = vec3(0.0);
        float wSum = 0.0;
        for (int j = 0; j < 4; j++) {
            for (int i = 0; i < 4; i++) {
                vec4 t = textureLod(gtexture, mid + halfSize * ((vec2(i, j) + 0.5) * 0.5 - 1.0), 0.0);
                vec3 lin = pow(t.rgb, vec3(2.2));
                float bright = max(lin.r, max(lin.g, lin.b));
                float w = t.a * bright * bright * bright * bright;
                sum += lin * w;
                wSum += w;
            }
        }
        vec3 col = (wSum > 1e-6) ? sum / wSum : VV_LIGHT_REF;
        col /= max(max(col.r, max(col.g, col.b)), 1e-4);
        imageStore(vvVoxel, idx, vec4(col * (at_midBlock.w / 15.0), 0.0));
    } else if (renderStage == MC_RENDER_STAGE_TERRAIN_SOLID) {
        imageStore(vvVoxel, idx, vec4(0.0, 0.0, 0.0, 1.0));   // occluder
    }
}
#endif

void main() {
#if VV_COLORED_LIGHT == 1
    vvVoxelize((gl_TextureMatrix[0] * gl_MultiTexCoord0).xy);
#endif
    // Solid terrain has no alpha test: skip texture UV output entirely
    vec4 clip = ftransform();
    clip.xy = distortShadowClip(clip.xy);
    clip.z *= 0.5;
    gl_Position = clip;
}
