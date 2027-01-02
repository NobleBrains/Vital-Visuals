#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

#include "/lib/config.glsl"
#include "/lib/bedrock/bilateral_grid.glsl"

layout(local_size_x = 8, local_size_y = 8, local_size_z = 4) in;

#if VV_LOCAL_EXPOSURE == 1 && VV_LOCAL_EXPOSURE_STRENGTH > 0
// 16 / 8 = 2, 10 / 8 = 2 (clamped), 32 / 4 = 8
const ivec3 workGroups = ivec3(2, 2, 8);

void main() {
    ivec3 gid = ivec3(gl_GlobalInvocationID);
    if (gid.x >= VV_BG_X || gid.y >= VV_BG_Y || gid.z >= VV_BG_Z) {
        return;
    }
    int off = bgCellOffset(gid.x, gid.y, gid.z);
    vvBilateralGrid[off    ] = 0u;
    vvBilateralGrid[off + 1] = 0u;
}
#else
const ivec3 workGroups = ivec3(0, 0, 0);
void main() {}
#endif
