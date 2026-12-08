#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

#include "/lib/config.glsl"
#include "/lib/bedrock/shadows.glsl"

uniform int renderStage;
uniform mat4 shadowModelViewInverse;

in vec4 mc_Entity;

out vec2 vTexCoord;

void main() {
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
        vec3 playerPos = (shadowModelViewInverse * (gl_ModelViewMatrix * gl_Vertex)).xyz;
        if (dot(playerPos, playerPos) > float(VV_SHADOW_ENTITY_DIST * VV_SHADOW_ENTITY_DIST)) {
            gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
            vTexCoord = vec2(0.0);
            return;
        }
    }
#endif
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vec4 clip = ftransform();
    clip.xy = distortShadowClip(clip.xy);
    clip.z *= 0.5;
    gl_Position = clip;
}
