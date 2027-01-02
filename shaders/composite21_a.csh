#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// 1:1 port of bedrock_shaders/BilateralGrid/FilterBilateralGrid/Compute_3660a4afd2.glsl
// Spatial Gaussian per luminance slice, radius BilateralFilterParams.x = 6 cells,
// weight exp(-d^2 / (0.5 * r * r)); output = normalised (weight, value) into an rg16f 3D image
// that ApplyLocalExposure samples with hardware trilinear filtering.

#include "/lib/config.glsl"
#include "/lib/bedrock/bilateral_grid.glsl"

layout(local_size_x = 16, local_size_y = 10, local_size_z = 1) in;

#if VV_LOCAL_EXPOSURE == 1 && VV_LOCAL_EXPOSURE_STRENGTH > 0
const ivec3 workGroups = ivec3(1, 1, 32);

layout(rg16f) uniform writeonly image3D vvBgFiltered;

shared vec2  sSlice[10][16];
shared vec2  sHoriz[10][16];
shared float sWeight[7];

void main() {
    int x = int(gl_LocalInvocationID.x);
    int y = int(gl_LocalInvocationID.y);
    int z = int(gl_WorkGroupID.z);
    const int r = VV_BG_FILTER_RADIUS;
    const float sigma2 = 0.5 * float(r) * float(r);
    if (gl_LocalInvocationIndex <= 6u) {
        sWeight[gl_LocalInvocationIndex] = exp(-float(gl_LocalInvocationIndex * gl_LocalInvocationIndex) / sigma2);
    }
    int off = bgCellOffset(x, y, z);
    sSlice[y][x] = vec2(float(vvBilateralGrid[off]), float(vvBilateralGrid[off + 1])) * 0.00390625;
    memoryBarrierShared();
    barrier();

    int x0 = max(x - r, 0);
    int x1 = min(x + r, VV_BG_X - 1);
    vec2 sumX = vec2(0.0);
    float sumWX = 0.0;
    for (int xi = x0; xi <= x1; xi++) {
        float w = sWeight[abs(xi - x)];
        sumX += sSlice[y][xi] * w;
        sumWX += w;
    }
    sHoriz[y][x] = sumX / sumWX;
    memoryBarrierShared();
    barrier();

    int y0 = max(y - r, 0);
    int y1 = min(y + r, VV_BG_Y - 1);
    vec2 sumY = vec2(0.0);
    float sumWY = 0.0;
    for (int yi = y0; yi <= y1; yi++) {
        float w = sWeight[abs(yi - y)];
        sumY += sHoriz[yi][x] * w;
        sumWY += w;
    }
    imageStore(vvBgFiltered, ivec3(x, y, z), vec4(sumY / sumWY, 0.0, 0.0));
}
#else
const ivec3 workGroups = ivec3(0, 0, 0);
void main() {}
#endif
