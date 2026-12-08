// Vital Visuals — Bedrock LuminanceHistogram global histogram (s_CurFrameLuminanceHistogram)
// 256 weighted bins (uint, 8.8 fixed point weights). Filled by composite9.csh (BuildHistogram),
// reduced and cleared by composite9_a.csh (CalculateAverage + CleanUp).
#ifndef VV_LUMINANCE_HISTOGRAM_GLSL
#define VV_LUMINANCE_HISTOGRAM_GLSL

const int VV_HIST_BINS = 256;

layout(std430, binding = 3) buffer VitalLuminanceHistogram {
    uint vvHistogram[VV_HIST_BINS];
};

#endif
