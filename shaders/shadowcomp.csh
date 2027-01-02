#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — coloured block light flood fill (lib/bedrock/colored_light.glsl), after the shadow pass
// voxelized the terrain. Disabled with VV_COLORED_LIGHT 0 (shaders.properties).

#include "/lib/config.glsl"
#include "/lib/bedrock/colored_light.glsl"

#if VV_COLORED_LIGHT == 1
layout(local_size_x = 8, local_size_y = 8, local_size_z = 8) in;
const ivec3 workGroups = ivec3(16, 8, 16);

layout(rgba8)   uniform readonly image3D vvVoxel;
layout(rgba16f) uniform image3D vvLightA;
layout(rgba16f) uniform image3D vvLightB;
uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;
uniform int frameCounter;

vec3 vvLoadPrev(ivec3 q) {
    if (!vvInLightVol(q)) return vec3(0.0);
    return (frameCounter % 2 == 0) ? imageLoad(vvLightA, q).rgb : imageLoad(vvLightB, q).rgb;
}

// Neighbour d: last frame's light at q + d (camera-shifted), counted only if that block is open (not an occluder)
void vvGather(ivec3 p, ivec3 q, ivec3 d, inout vec3 sum, inout float n) {
    ivec3 pn = p + d;
    if (vvInLightVol(pn) && imageLoad(vvVoxel, pn).a > 0.5) return;
    sum += vvLoadPrev(q + d);
    n += 1.0;
}

void main() {
    ivec3 p = ivec3(gl_GlobalInvocationID);
    vec4 vox = imageLoad(vvVoxel, p);
    vec3 c = vec3(0.0);
    if (vox.a < 0.5) {
        // Last frame's volume, moved with the camera (same block grid, origin = floor(camera) - size / 2)
        ivec3 q = p + ivec3(floor(cameraPosition)) - ivec3(floor(previousCameraPosition));
        // Average over the open neighbours: colours of several lights mix by distance (a per-channel maximum
        // turned torch + soul light into lavender); walls do not dilute a corridor
        vec3 sum = vec3(0.0);
        float n = 0.0;
        vvGather(p, q, ivec3(1, 0, 0), sum, n);
        vvGather(p, q, ivec3(-1, 0, 0), sum, n);
        vvGather(p, q, ivec3(0, 1, 0), sum, n);
        vvGather(p, q, ivec3(0, -1, 0), sum, n);
        vvGather(p, q, ivec3(0, 0, 1), sum, n);
        vvGather(p, q, ivec3(0, 0, -1), sum, n);
        c = vox.rgb + ((n > 0.0) ? sum / n : vec3(0.0)) * VV_LIGHT_DECAY;
    }
    if (frameCounter % 2 == 0) imageStore(vvLightB, p, vec4(c, 1.0));
    else                       imageStore(vvLightA, p, vec4(c, 1.0));
}
#else
layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(0, 0, 0);
void main() {}
#endif
