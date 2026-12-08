#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// 1:1 port of bedrock_shaders/BilateralGrid/FilterBilateralGrid/Compute_3660a4afd2.glsl
// Spatial Gaussian per luminance slice, radius BilateralFilterParams.x = 6 cells,
// weight exp(-d^2 / (0.5 * r * r)); output = normalised (weight, value) into an rg16f 3D image
// that ApplyLocalExposure samples with hardware trilinear filtering.

#include "/lib/bedrock/bilateral_grid.glsl"

layout(local_size_x = 8, local_size_y = 8, local_size_z = 4) in;

const ivec3 workGroups = ivec3(2, 2, 8);

layout(rg16f) uniform writeonly image3D vvBgFiltered;

void main() {
    ivec3 gid = ivec3(gl_GlobalInvocationID);
    if (gid.x >= VV_BG_X || gid.y >= VV_BG_Y || gid.z >= VV_BG_Z) {
        return;
    }
    const int r = VV_BG_FILTER_RADIUS;
    const float sigma2 = 0.5 * float(r) * float(r);
    int x0 = clamp(gid.x - r, 0, VV_BG_X - 1);
    int x1 = clamp(gid.x + r, 0, VV_BG_X - 1);
    int y0 = clamp(gid.y - r, 0, VV_BG_Y - 1);
    int y1 = clamp(gid.y + r, 0, VV_BG_Y - 1);
    float sumW = 0.0;
    float sumWeight = 0.0;
    float sumValue = 0.0;
    for (int y = y0; y <= y1; y++) {
        for (int x = x0; x <= x1; x++) {
            vec2 d = vec2(float(x - gid.x), float(y - gid.y));
            float w = exp(-dot(d, d) / sigma2);
            int off = bgCellOffset(x, y, gid.z);
            sumWeight += w * float(vvBilateralGrid[off    ]) * 0.00390625;
            sumValue  += w * float(vvBilateralGrid[off + 1]) * 0.00390625;
            sumW += w;
        }
    }
    imageStore(vvBgFiltered, gid, vec4(sumWeight / sumW, sumValue / sumW, 0.0, 0.0));
}
