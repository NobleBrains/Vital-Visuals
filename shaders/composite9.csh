#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// 1:1 port of bedrock_shaders/LuminanceHistogram/BuildHistogram/Compute_aebfbb2f7e.glsl
// One invocation per screen pixel (Bedrock ScreenSize = full render target, RenderDoc calib2_t00
// eid 17861: 2160x1350), centre-weighted exp(-CenterWeight * |uv - 0.5|^2) in 8.8 fixed point.
// Bedrock divides its pre-exposed s_GameColor by the pre-exposure; colortex0 is not pre-exposed.

#include "/lib/bedrock/exposure.glsl"
#include "/lib/bedrock/luminance_histogram.glsl"

layout(local_size_x = 16, local_size_y = 8, local_size_z = 1) in;

const vec2 workGroupsRender = vec2(1.0, 1.0);

uniform sampler2D colortex0;
uniform float viewWidth;
uniform float viewHeight;

const vec3 VV_HIST_LUMA_W = vec3(0.2126, 0.7152, 0.0722);

shared uint sHist[VV_HIST_BINS];

void main() {
    uint tid = gl_LocalInvocationIndex;   // 0..127
    sHist[tid] = 0u;
    sHist[tid + 128u] = 0u;
    barrier();

    ivec2 pix = ivec2(gl_GlobalInvocationID.xy);
    vec2 screen = vec2(viewWidth, viewHeight);
    if (pix.x < int(screen.x) && pix.y < int(screen.y)) {
        vec2 uv = (vec2(pix) + 0.5) / screen;
        vec3 c = texelFetch(colortex0, pix, 0).rgb;
        float luma = dot(c, VV_HIST_LUMA_W);
        // GLSL gives no NaN guarantees: never let a non-finite value form a bin index
        uint bin = 0u;
        if (!isnan(luma) && !isinf(luma) && luma >= VV_HIST_MIN_LUMA) {
            float norm = clamp((log2(luma) - VV_HIST_MIN_LOG2) / VV_HIST_LOG2_RANGE, 0.0, 1.0);
            bin = uint(clamp(int(norm * 254.0 + 1.0), 1, VV_HIST_BINS - 1));
        } else if (isinf(luma) && luma > 0.0) {
            bin = uint(VV_HIST_BINS - 1);
        }
        vec2 d = uv - vec2(0.5);
        atomicAdd(sHist[bin], uint(exp(-VV_HIST_CENTER_WEIGHT * dot(d, d)) * 256.0));
    }
    barrier();

    // Skip empty bins: ~40k workgroups x 256 global atomics would otherwise all contend
    if (sHist[tid] != 0u) {
        atomicAdd(vvHistogram[tid], sHist[tid]);
    }
    if (sHist[tid + 128u] != 0u) {
        atomicAdd(vvHistogram[tid + 128u], sHist[tid + 128u]);
    }
}
