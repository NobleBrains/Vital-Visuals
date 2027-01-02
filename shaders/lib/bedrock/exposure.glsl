// Vital Visuals — 1:1 Port of Bedrock LuminanceHistogram Auto-Exposure
//
// Spec:
//   - bedrock_shaders/LuminanceHistogram/BuildHistogram/Compute_aebfbb2f7e.glsl
//   - bedrock_shaders/LuminanceHistogram/CalculateAverage/Compute_a25211088b.glsl
//   - bedrock_config/renderer/average_luminance.json
//       min_log_luminance = -3.0, log_luminance_range = 20.0,
//       low_percent = 80.0, high_percent = 100.0,
//       adaptive_time_coefficient = 1.0, light_adaptation = 1.0, dark_adaptation = 1.0
//   - bedrock_config/renderer/tone_mapping.json
//       min_luminance = -3.0 (0.125), max_luminance = 4.0 (16.0),
//       exposure_compensation = 0.0 (keyValue = 1.0)

// MinLogLuminance = -3.0 in every dimension (RenderDoc calib2_t00 eid 17861, average_luminance.json)
const float VV_HIST_MIN_LOG2      = -3.0;
const float VV_HIST_LOG2_RANGE    = 20.0;
const float VV_HIST_MIN_LUMA      = 0.00095;
const float VV_HIST_CENTER_WEIGHT = 25.0;
const float VV_HIST_LOW_QUANTILE  = 0.80;
const float VV_HIST_HIGH_QUANTILE = 1.00;
// Verified from RenderDoc ColorPostProcessing/FSH#0 (LuminanceMinMaxAndWhitePointAndMinWhitePoint = [0.015625, 2.0, ...])
const float VV_EXPOSURE_MIN_LUM   = 0.015625; // exp2(-6.0)
const float VV_EXPOSURE_MAX_LUM   = 2.0;      // exp2(1.0)
const float VV_EXPOSURE_KEY_VALUE = 1.0;      // exp2(0.0)

#ifdef VV_EXPOSURE_WRITE
#define VV_EXPOSURE_QUAL
#else
#define VV_EXPOSURE_QUAL readonly
#endif
layout(std430, binding = 0) VV_EXPOSURE_QUAL buffer VitalExposureBuffer {
    // x: clamped adapted avgLum [0.125, 16.0] (for ColorPostProcessing & Bloom)
    // y: unclamped adapted avgLum (for Local Exposure anchor)
    // z: 1.0 once initialized
    // w: adapted log2 luminance
    vec4 vvExposure;
};

float getBedrockAvgLuminance() {
    return (vvExposure.z > 0.5) ? clamp(vvExposure.x, VV_EXPOSURE_MIN_LUM, VV_EXPOSURE_MAX_LUM) : 0.18;
}
