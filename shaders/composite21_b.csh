#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// 1:1 port of bedrock_shaders/LocalExposure/GaussianDownsample/Fragment_d61d874ed9.glsl
// Gaussian-weighted mean of log2 luminance over the bloom pyramid 1/16 level (colortex8,
// Bedrock 135x84), radius GaussianBlurParams.x = 12 taps, step .y = 1, sigma^2 = 0.5 * 12^2.
// Output: vvLeLogLum (r16f, 1/16 screen), sampled bilinearly by ApplyLocalExposure.

#include "/lib/config.glsl"
#include "/lib/bedrock/bilateral_grid.glsl"
#include "/lib/bedrock/bloom.glsl"

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

#if VV_LOCAL_EXPOSURE == 1 && VV_LOCAL_EXPOSURE_STRENGTH > 0
const vec2 workGroupsRender = vec2(0.0625, 0.0625);

layout(r16f) uniform writeonly image2D vvLeLogLum;

uniform sampler2D colortex8;
uniform float viewWidth;
uniform float viewHeight;

shared float sTile[32][32];
shared float sHoriz[32][8];
shared float sWeight[13];

void main() {
    ivec2 levelSizeI = max(ivec2(floor(vec2(viewWidth, viewHeight) * 0.0625)), ivec2(1));
    ivec2 outSize = imageSize(vvLeLogLum);
    ivec2 pix = ivec2(gl_GlobalInvocationID.xy);
    uint lid = gl_LocalInvocationIndex;

    const float sigma2 = 0.5 * float(VV_LE_BLUR_RADIUS * VV_LE_BLUR_RADIUS);
    if (lid <= 12u) {
        sWeight[lid] = exp(-float(lid * lid) / sigma2);
    }

    ivec2 wgOrigin = ivec2(gl_WorkGroupID.xy) * 8 - ivec2(12);
    for (int idx = int(lid); idx < 1024; idx += 64) {
        int lx = idx & 31;
        int ly = idx >> 5;
        ivec2 sp = clamp(wgOrigin + ivec2(lx, ly), ivec2(0), levelSizeI - 1);
        vec3 c = texelFetch(colortex8, sp, 0).rgb;
        float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
        if (isnan(luma) || isinf(luma)) {
            luma = 0.0;
        }
        sTile[ly][lx] = log2(clamp(luma, VV_BG_LUM_MIN, VV_BG_LUM_MAX));
    }
    memoryBarrierShared();
    barrier();

    int lx = int(gl_LocalInvocationID.x);
    for (int row = int(gl_LocalInvocationID.y); row < 32; row += 8) {
        float acc = sTile[row][lx + 12] * sWeight[0];
        float wSum = sWeight[0];
        for (int k = 1; k <= 12; k++) {
            float w = sWeight[k];
            acc += (sTile[row][lx + 12 - k] + sTile[row][lx + 12 + k]) * w;
            wSum += 2.0 * w;
        }
        sHoriz[row][lx] = acc / wSum;
    }
    memoryBarrierShared();
    barrier();

    if (pix.x < outSize.x && pix.y < outSize.y) {
        int ly = int(gl_LocalInvocationID.y);
        float acc = sHoriz[ly + 12][lx] * sWeight[0];
        float wSum = sWeight[0];
        for (int k = 1; k <= 12; k++) {
            float w = sWeight[k];
            acc += (sHoriz[ly + 12 - k][lx] + sHoriz[ly + 12 + k][lx]) * w;
            wSum += 2.0 * w;
        }
        imageStore(vvLeLogLum, pix, vec4(acc / wSum, 0.0, 0.0, 0.0));
    }
}
#else
const ivec3 workGroups = ivec3(0, 0, 0);
void main() {}
#endif
