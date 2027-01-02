#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

#include "/lib/config.glsl"
#include "/lib/bedrock/shadows.glsl"

uniform int renderStage;
uniform mat4 shadowModelViewInverse;

in vec4 mc_Entity;

out vec2 vTexCoord;
uniform int entityId;   // 1 = name tag (Iris name_tag pseudo entity, entity.properties)

#if VV_COLORED_LIGHT == 1
#include "/lib/bedrock/colored_light.glsl"
layout(rgba8) uniform writeonly image3D vvVoxel;
uniform sampler2D gtexture;
uniform vec3 cameraPosition;
in vec4 at_midBlock;       // xyz: offset to the block centre in 1/64 block, w: light emission 0..15
in vec4 mc_midTexCoord;    // centre of the quad's texture region

// Coloured block light: write this vertex's block into the light volume (lib/bedrock/colored_light.glsl)
void vvVoxelize(vec2 uv) {
    if ((gl_VertexID & 3) != 0) return;
    if (renderStage != MC_RENDER_STAGE_TERRAIN_SOLID && renderStage != MC_RENDER_STAGE_TERRAIN_CUTOUT &&
        renderStage != MC_RENDER_STAGE_TERRAIN_CUTOUT_MIPPED && renderStage != MC_RENDER_STAGE_TERRAIN_TRANSLUCENT) {
        return;
    }
    vec3 playerPos = (shadowModelViewInverse * (gl_ModelViewMatrix * gl_Vertex)).xyz;
    ivec3 idx = ivec3(floor(cameraPosition + playerPos + at_midBlock.xyz / 64.0)) - vvLightVolOrigin(cameraPosition);
    if (!vvInLightVol(idx)) return;
    if (at_midBlock.w > 0.5) {
        // Light colour = the bright texels of the face (flame, lamp glow), 4 x 4 samples over the quad's texture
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
    // Name tags cast no shadow (Iris draws SHADOW_TEXT / SHADOW_TEXT_BG into the shadow map): cull before transforms
    if (entityId == 1) {
        gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
        vTexCoord = vec2(0.0);
        return;
    }
#if VV_COLORED_LIGHT == 1
    vec2 texUv = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vvVoxelize(texUv);
#endif
    // Water (block.10008) must not cast opaque shadows onto the seafloor; water plants (block.10010:
    // seagrass, kelp) cast no shadows in Bedrock (RenderDoc kelp_dusk_t12500, direct-light target)
    if (abs(mc_Entity.x - 10008.0) < 0.5 || abs(mc_Entity.x - 10010.0) < 0.5) {
        gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
        vTexCoord = vec2(0.0);
        return;
    }

#if VV_SHADOW_ENTITY_DIST < 128
    // Distant entities / block entities cast no shadow (VV_SHADOW_ENTITY_DIST); every vertex of a model lies in the
    // same cull state except across the boundary, where whole triangles at worst lose part of the shadow
    if (renderStage == MC_RENDER_STAGE_ENTITIES || renderStage == MC_RENDER_STAGE_BLOCK_ENTITIES) {
        vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
        vec3 playerPos = (shadowModelViewInverse * viewPos).xyz;
        if (dot(playerPos, playerPos) > float(VV_SHADOW_ENTITY_DIST * VV_SHADOW_ENTITY_DIST)) {
            gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
            vTexCoord = vec2(0.0);
            return;
        }
        vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
        vec4 clip = gl_ProjectionMatrix * viewPos;
        clip.xy = distortShadowClip(clip.xy);
        clip.z *= 0.5;
        gl_Position = clip;
        return;
    }
#endif
#if VV_COLORED_LIGHT == 1
    vTexCoord = texUv;
#else
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
#endif
    vec4 clip = ftransform();
    clip.xy = distortShadowClip(clip.xy);
    clip.z *= 0.5;
    gl_Position = clip;
}
