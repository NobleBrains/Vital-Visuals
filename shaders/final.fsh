#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

#include "/lib/iris/buffers.glsl"
#include "/lib/iris/settings.glsl"
#include "/lib/config.glsl"
#include "/lib/iris/color.glsl"
#include "/lib/bedrock/exposure.glsl"
#include "/lib/bedrock/biome_medium.glsl"
#include "/lib/bedrock/bilateral_grid.glsl"
#include "/lib/bedrock/bloom.glsl"
#include "/lib/bedrock/color_post_processing.glsl"
#include "/lib/bedrock/volumetrics.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex4;
uniform sampler2D colortex10;
uniform sampler2D colortex11;
uniform sampler2D colortex14;
uniform sampler2D colortex15;
uniform sampler2D depthtex0;
uniform sampler3D vvVolScatterSampler;
uniform mat4 gbufferProjectionInverse;
uniform float near;
uniform float far;
uniform float viewWidth;
uniform float viewHeight;

in vec2 vTexCoord;
flat in mat3 vColorTempMatScaled;
flat in vec4 vGradeParams;

layout(location = 0) out vec4 fragColor;

float linearizeDepth(float d) {
    return (2.0 * near) / max(far + near - d * (far - near), 1e-5);
}

void main() {
#if VV_DEBUG_VIEW == 1
    fragColor = vec4(texture(colortex1, vTexCoord).rgb, 1.0);
    return;
#elif VV_DEBUG_VIEW == 2
    fragColor = vec4(texture(colortex2, vTexCoord).rgb, 1.0);
    return;
#elif VV_DEBUG_VIEW == 3
    fragColor = vec4(texture(colortex4, vTexCoord).rgb, 1.0);
    return;
#elif VV_DEBUG_VIEW == 4
    float d = linearizeDepth(texture(depthtex0, vTexCoord).r);
    fragColor = vec4(vec3(clamp(d, 0.0, 1.0)), 1.0);
    return;
#elif VV_DEBUG_VIEW == 5
    // Pass 1: Direct Directional Lighting only (matches Bedrock eid 16710)
    fragColor = vec4(clamp(texture(colortex0, vTexCoord).rgb, vec3(0.0), vec3(1.0)), 1.0);
    return;
#elif VV_DEBUG_VIEW == 6 || VV_DEBUG_VIEW == 7
    // Pass 2 / 3: Pre-Bloom linear HDR pre-exposed identically to Bedrock SurfaceRadianceUpscalePass (0.18 / avgLum)
    float dbgScale = 0.18 / max(getBedrockAvgLuminance(), 0.01);
    vec3 hdrLin = clamp(texture(colortex0, vTexCoord).rgb * dbgScale, vec3(0.0), vec3(1.0));
    fragColor = vec4(hdrLin, 1.0);
    return;
#elif VV_DEBUG_VIEW == 8
    // Pass 4a: Bloom Level 6 Downsample 1/64 (matches Bedrock eid 18014 / 45957, 33x21)
    float dbgScale = 0.18 / max(getBedrockAvgLuminance(), 0.01);
    vec2 maxUv = (floor(vec2(viewWidth, viewHeight) * 0.015625) - vec2(0.5)) / vec2(viewWidth, viewHeight);
    vec3 b6 = clamp(texture(colortex10, min(vTexCoord * 0.015625, maxUv)).rgb * dbgScale, vec3(0.0), vec3(1.0));
    fragColor = vec4(b6, 1.0);
    return;
#elif VV_DEBUG_VIEW == 9
    // Pass 4b: Bloom Additive Upsample 1/2 (matches Bedrock eid 18201 / 46144, 1080x675)
    float dbgScale = 0.18 / max(getBedrockAvgLuminance(), 0.01);
    vec2 maxUv = (floor(vec2(viewWidth, viewHeight) * 0.5) - vec2(0.5)) / vec2(viewWidth, viewHeight);
    vec3 b1 = clamp(texture(colortex11, min(vTexCoord * 0.5, maxUv)).rgb * dbgScale, vec3(0.0), vec3(1.0));
    fragColor = vec4(b1, 1.0);
    return;
#elif VV_DEBUG_VIEW == 10
    // Pass 5: Isolated 3D Froxel VolumeScattering In-Scatter at pixel depth
    float dRaw = texture(depthtex0, vTexCoord).r;
    float vDist = VV_VOL_FAR;
    if (dRaw < 0.999999) {
        vec4 vp = gbufferProjectionInverse * vec4(vTexCoord * 2.0 - 1.0, dRaw * 2.0 - 1.0, 1.0);
        vDist = -vp.z / vp.w;   // froxel slices are planar view depth
    }
    vec4 vol = sampleBedrockVolumetrics(vvVolScatterSampler, vTexCoord, vDist);
    fragColor = vec4(clamp(vol.rgb * 0.5, vec3(0.0), vec3(1.0)), 1.0);
    return;
#endif

    // Bedrock order: ApplyLocalExposure + BloomBlend (composite22, colortex14) -> TAAU (composite23, colortex15)
    //   -> ColorPostProcessing (here)
#ifdef VV_BILINEAR_UPSCALE
    // Bedrock ColorPostProcess: bilinear fetch of the low-res colour texture
    vec2 upUv = min(vTexCoord * bloomSrcSpan(vec2(viewWidth, viewHeight), VV_RENDER_SCALE),
                    bloomMaxUv(vec2(viewWidth, viewHeight), VV_RENDER_SCALE));
    vec3 hdr = vvSanitizeHdr(texture(colortex14, upUv).rgb);
#elif VV_TAA == 1
    vec3 hdr = vvSanitizeHdr(texelFetch(colortex15, ivec2(gl_FragCoord.xy), 0).rgb);
#else
    // Without TAA composite23 is disabled (shaders.properties): composite22's HDR result directly
    vec3 hdr = vvSanitizeHdr(texelFetch(colortex14, ivec2(gl_FragCoord.xy), 0).rgb);
#endif

    vec3 outColor = bedrockColorPostProcessPrecomputed(
        hdr, vColorTempMatScaled, vGradeParams.x, 0.18 * VV_EXPOSURE_KEY_VALUE,
        vGradeParams.y, vGradeParams.z, vGradeParams.w
    );
    float d0 = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
    float d1 = fract(52.9829189 * fract(dot(gl_FragCoord.xy + vec2(17.0, 31.0), vec2(0.06711056, 0.00583715))));
    outColor = clamp(outColor + (d0 - d1) * (0.5 / 255.0), 0.0, 1.0);
    fragColor = vec4(outColor, 1.0);
}
