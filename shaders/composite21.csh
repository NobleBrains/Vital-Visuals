#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// 1:1 port of bedrock_shaders/BilateralGrid/BuildBilateralGrid/Compute_664912fccd.glsl
// Input: bloom pyramid 1/4 level (colortex6, Bedrock SceneResolution 540x337 at 2160x1350).
// Every texel of that level is splatted into two luminance slices (8.8 fixed point).

#include "/lib/config.glsl"
#include "/lib/bedrock/bilateral_grid.glsl"

layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;

#if VV_LOCAL_EXPOSURE == 1 && VV_LOCAL_EXPOSURE_STRENGTH > 0
const vec2 workGroupsRender = vec2(0.25, 0.25);

uniform sampler2D colortex6;
uniform float viewWidth;
uniform float viewHeight;

void main() {
    ivec2 sceneRes = ivec2(floor(vec2(viewWidth, viewHeight) * 0.25));
    ivec2 pix = ivec2(gl_GlobalInvocationID.xy);
    if (pix.x >= sceneRes.x || pix.y >= sceneRes.y) {
        return;
    }
    vec3 c = texelFetch(colortex6, pix, 0).rgb;
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    if (isnan(luma)) {
        luma = 0.0;
    }
    float normLog = (log2(clamp(luma, VV_BG_LUM_MIN, VV_BG_LUM_MAX)) - VV_BG_LOG_MIN) / VV_BG_LOG_RANGE;
    float zf = float(VV_BG_Z - 1) * normLog;
    ivec2 cell = clamp(ivec2((vec2(pix) + 0.5) / vec2(sceneRes) * vec2(VV_BG_X, VV_BG_Y)),
                       ivec2(0), ivec2(VV_BG_X - 1, VV_BG_Y - 1));
    int z0 = clamp(int(zf), 0, VV_BG_Z - 2);
    float w1 = clamp(zf - float(z0), 0.0, 1.0);
    float w0 = 1.0 - w1;
    int off0 = bgCellOffset(cell.x, cell.y, z0);
    int off1 = bgCellOffset(cell.x, cell.y, z0 + 1);
    atomicAdd(vvBilateralGrid[off0    ], uint(w0 * 256.0));
    atomicAdd(vvBilateralGrid[off0 + 1], uint(w0 * normLog * 256.0));
    atomicAdd(vvBilateralGrid[off1    ], uint(w1 * 256.0));
    atomicAdd(vvBilateralGrid[off1 + 1], uint(w1 * normLog * 256.0));
}
#else
const ivec3 workGroups = ivec3(0, 0, 0);
void main() {}
#endif
