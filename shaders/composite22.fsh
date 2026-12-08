#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Bedrock order before TAAU / upscaling: 1. ApplyLocalExposure -> 2. BloomBlend (eid 18272, render res)
// The result is the HDR "final colour" that Bedrock's TAAU reads (s_InputFinalColor) and that
// ColorPostProcessing (final.fsh) grades & tonemaps. Moved out of final.fsh so TAA can resolve it.

#include "/lib/iris/buffers.glsl"
#include "/lib/config.glsl"
#include "/lib/bedrock/exposure.glsl"
#include "/lib/bedrock/bilateral_grid.glsl"
#include "/lib/bedrock/bloom.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex11;
uniform sampler3D vvBgFilteredSampler;
uniform sampler2D vvLeLogLumSampler;
uniform float viewWidth;
uniform float viewHeight;

in vec2 vTexCoord;

/* RENDERTARGETS: 14 */
layout(location = 0) out vec4 outHdr;

void main() {
#ifdef VV_BILINEAR_UPSCALE
    // One sample per low-res pixel, as if the scene had been rendered at VV_RESOLUTION
    vec3 hdr = max(texelFetch(colortex0, ivec2(vTexCoord * vec2(viewWidth, viewHeight)), 0).rgb, vec3(0.0));
#else
    vec3 hdr = max(texture(colortex0, vTexCoord).rgb, vec3(0.0));
#endif

#if VV_LOCAL_EXPOSURE == 1
    {
        // 1:1 bedrock_shaders/LocalExposure/ApplyLocalExposure/Fragment_4ead9ca516.glsl
        // (colortex0 is not pre-exposed, so Bedrock's "- log2(preExposure)" terms vanish)
        float logLum = log2(clamp(dot(hdr, vec3(0.2126, 0.7152, 0.0722)), VV_BG_LUM_MIN, VV_BG_LUM_MAX));
        float blurLog = texture(vvLeLogLumSampler, vTexCoord).r;   // s_DownsampledLogLuminance
        vec2 bg = texture(vvBgFilteredSampler,
                          vec3(vTexCoord, (logLum - VV_BG_LOG_MIN) / (VV_BG_LOG_MAX - VV_BG_LOG_MIN))).xy;
        float localLog = (bg.x < 0.001)
            ? blurLog
            : mix(VV_BG_LOG_MIN + (bg.y / bg.x) * (VV_BG_LOG_MAX - VV_BG_LOG_MIN), blurLog, VV_LE_BLEND);
        float avgLum = (vvExposure.z > 0.5) ? vvExposure.y : 0.18;   // s_AverageLuminance (adapted)
        float avgLog = log2(clamp(avgLum, VV_BG_LUM_MIN, VV_BG_LUM_MAX));
        float targetLog = (avgLog + VV_LE_CONTRAST * (localLog - avgLog)) + VV_LE_DETAIL * (logLum - localLog);
        hdr *= exp2(targetLog - logLum);
    }
#endif

#if VV_BLOOM_ENABLED == 1
    vec3 bloom = bloomDfUpsample(colortex11, vTexCoord, vec2(viewWidth, viewHeight), 0.5);
    hdr += bloom * VV_BLOOM_INTENSITY;
#endif

    outHdr = vec4(hdr, 1.0);
}
