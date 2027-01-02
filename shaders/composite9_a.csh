#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// 1:1 port of bedrock_shaders/LuminanceHistogram/CalculateAverage/Compute_a25211088b.glsl
// + CleanUp (histogram cleared for the next frame).
// Uniforms (RenderDoc calib2_t00): QuantileBounds = (0.8, 1.0), MinLogLuminance = -3,
// LogLuminanceRange = 20, AdaptiveParameters = (1, 1, 1) (rate, light, dark), Adaptation.y = dt.

#define VV_EXPOSURE_WRITE
#include "/lib/bedrock/exposure.glsl"
#include "/lib/bedrock/luminance_histogram.glsl"

layout(local_size_x = 256, local_size_y = 1, local_size_z = 1) in;

const ivec3 workGroups = ivec3(1, 1, 1);

uniform float frameTime;
uniform int frameCounter;

const float VV_ADAPT_RATE  = 1.0; // AdaptiveParameters.x
const float VV_ADAPT_LIGHT = 1.0; // AdaptiveParameters.y (target brighter)
const float VV_ADAPT_DARK  = 1.0; // AdaptiveParameters.z (target darker)

shared uint sHist[VV_HIST_BINS];

void main() {
    uint tid = gl_LocalInvocationIndex;
    sHist[tid] = vvHistogram[tid];
    vvHistogram[tid] = 0u;   // CleanUp
    barrier();

    if (tid != 0u) {
        return;
    }

    float total = 0.0;
    for (int i = 1; i < VV_HIST_BINS; i++) {
        total += float(sHist[i]) * 0.00390625;
    }
    float lo = total * VV_HIST_LOW_QUANTILE;
    float hi = total * VV_HIST_HIGH_QUANTILE;
    float acc = 0.0;
    float binSum = 0.0;
    float wSum = 0.0;
    for (int i = 1; i < VV_HIST_BINS; i++) {
        float count = float(sHist[i]) * 0.00390625;
        float a = max(acc, lo);
        float span = max(min(acc + count, hi), a) - a;
        binSum += span * float(i);
        wSum += span;
        acc += count;
    }
    float targetLogLum = ((binSum / max(wSum, 1.0)) - 1.0) * (VV_HIST_LOG2_RANGE / 254.0) + VV_HIST_MIN_LOG2;

    float adaptedLogLum;
    if (!(vvExposure.z > 0.5) || frameCounter < 2 || isnan(vvExposure.w) || isinf(vvExposure.w)) {
        adaptedLogLum = targetLogLum;
    } else {
        // Bedrock reads log2(max(prev, 0.00095)) of the stored adapted luminance
        float prevLogLum = clamp(vvExposure.w, VV_HIST_MIN_LOG2, VV_HIST_MIN_LOG2 + VV_HIST_LOG2_RANGE);
        float rate = (targetLogLum > prevLogLum) ? VV_ADAPT_LIGHT : VV_ADAPT_DARK;
        float dt = clamp(frameTime, 0.0, 0.5);
        adaptedLogLum = prevLogLum + (targetLogLum - prevLogLum) * (1.0 - exp(-dt * VV_ADAPT_RATE * rate));
    }

    float rawAvgLum = exp2(adaptedLogLum);
    float clampedAvgLum = clamp(rawAvgLum, VV_EXPOSURE_MIN_LUM, VV_EXPOSURE_MAX_LUM);
    vvExposure = vec4(clampedAvgLum, rawAvgLum, 1.0, adaptedLogLum);
}
