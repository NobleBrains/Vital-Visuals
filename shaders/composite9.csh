#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// 1:1 port of bedrock_shaders/LuminanceHistogram/BuildHistogram/Compute_aebfbb2f7e.glsl
// One invocation per screen pixel (Bedrock ScreenSize = full render target, RenderDoc calib2_t00
// eid 17861: 2160x1350), centre-weighted exp(-CenterWeight * |uv - 0.5|^2) in 8.8 fixed point.
// Bedrock divides its pre-exposed s_GameColor by the pre-exposure; colortex0 is not pre-exposed.

#include "/lib/bedrock/exposure.glsl"
#include "/lib/bedrock/luminance_histogram.glsl"

layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;

const vec2 workGroupsRender = vec2(0.5, 0.5);

uniform sampler2D colortex0;
uniform float viewWidth;
uniform float viewHeight;

const vec3 VV_HIST_LUMA_W = vec3(0.2126, 0.7152, 0.0722);
// exp(-25.0 * r2) * 256.0 < 1.0 (uint == 0u) whenever r2 >= ln(256)/25 = 0.2218071 (~30.3% of screen)
const float VV_HIST_MAX_R2 = 0.2218071;

shared uint sHist[VV_HIST_BINS];

void main() {
    vec2 screen = vec2(viewWidth, viewHeight);
    vec2 invScreen = 1.0 / screen;
    ivec2 basePix = ivec2(gl_GlobalInvocationID.xy) * 2;
    ivec2 tileOrigin = ivec2(gl_WorkGroupID.xy) * 32;
    vec2 uvMin = (vec2(tileOrigin) + 0.5) * invScreen;
    vec2 uvMax = (vec2(tileOrigin) + 31.5) * invScreen;
    vec2 dTile = clamp(vec2(0.5), uvMin, uvMax) - vec2(0.5);
    if (dot(dTile, dTile) >= VV_HIST_MAX_R2) {
        return;
    }

    uint tid = gl_LocalInvocationIndex;   // 0..255
    sHist[tid] = 0u;
    barrier();

    ivec2 iScreen = ivec2(screen);
    for (int oy = 0; oy < 2; oy++) {
        int py = basePix.y + oy;
        if (py >= iScreen.y) continue;
        float dy = (float(py) + 0.5) * invScreen.y - 0.5;
        float dy2 = dy * dy;
        if (dy2 >= VV_HIST_MAX_R2) continue;
        for (int ox = 0; ox < 2; ox++) {
            int px = basePix.x + ox;
            if (px >= iScreen.x) continue;
            float dx = (float(px) + 0.5) * invScreen.x - 0.5;
            float r2 = dx * dx + dy2;
            if (r2 >= VV_HIST_MAX_R2) continue;
            uint w = uint(exp(-VV_HIST_CENTER_WEIGHT * r2) * 256.0);
            if (w == 0u) continue;

            vec3 c = texelFetch(colortex0, ivec2(px, py), 0).rgb;
            float luma = dot(c, VV_HIST_LUMA_W);
            uint bin = 0u;
            if (!isnan(luma) && !isinf(luma) && luma >= VV_HIST_MIN_LUMA) {
                float norm = clamp((log2(luma) - VV_HIST_MIN_LOG2) * (1.0 / VV_HIST_LOG2_RANGE), 0.0, 1.0);
                bin = uint(clamp(int(norm * 254.0 + 1.0), 1, VV_HIST_BINS - 1));
            } else if (isinf(luma) && luma > 0.0) {
                bin = uint(VV_HIST_BINS - 1);
            }
            // composite9_a.csh loops i = 1..255 and never reads bin 0
            if (bin != 0u) {
                atomicAdd(sHist[bin], w);
            }
        }
    }
    barrier();

    if (tid != 0u && sHist[tid] != 0u) {
        atomicAdd(vvHistogram[tid], sHist[tid]);
    }
}
