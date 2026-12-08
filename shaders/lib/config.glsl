// Vital Visuals — User-Facing Iris Shader Options & Profiles

#ifndef VV_CONFIG_GLSL
#define VV_CONFIG_GLSL

// Water Screen-Space Reflections (disable in FAST profile for max Steam Deck / iGPU FPS)
#define VV_SSR_ENABLED 1 // [0 1]
#define VV_SSR_STEPS 48 // [16 24 32 48 64 96]
#define VV_SSR_BIN_STEPS 8 // [4 5 8]

// Post-processing toggles
// Bedrock "Upscaling mode" (options.upscalingMode): 0 = Native (off), 1 = Bilinear, 2 = TAA
//   Bilinear: the image is sampled on a VV_RESOLUTION grid (like rendering at that resolution) and
//             stretched back with bilinear filtering, as Bedrock ColorPostProcess does (s_ColorTexture).
//   TAA:      port of Bedrock TAAU at native resolution (sub-pixel jitter + history resolve).
#define VV_UPSCALING_MODE 0 // [0 1 2]
// Bedrock "Resolution" (options.upscalingPercentage), used by Bilinear mode
#define VV_RESOLUTION 75 // [25 50 75 100]
#if VV_UPSCALING_MODE == 2
    #define VV_TAA 1
#else
    #define VV_TAA 0
#endif
#if VV_UPSCALING_MODE == 1 && VV_RESOLUTION < 100
    #define VV_BILINEAR_UPSCALE
    const float VV_RENDER_SCALE = float(VV_RESOLUTION) / 100.0;
#endif
#define VV_LOCAL_EXPOSURE 1 // [0 1]
// Performance (Steam Deck / Fast profiles): entities / block entities beyond this many blocks cast no sun shadow
// (128 = all inside the shadow range)
#define VV_SHADOW_ENTITY_DIST 128 // [16 24 32 48 64 128]
#define VV_BLOOM_ENABLED 1 // [0 1]

// When enabled in Iris Shader Options, unfinished / not-yet-ported passes
// render with an unmistakable magenta/black checkerboard so you can tell
// immediately what is intentional vs. still pending.
//#define VV_DEBUG_UNFINISHED

vec3 vvDebugUnfinishedColor(vec2 screenUV) {
    vec2 cell = floor(screenUV * vec2(32.0, 18.0));
    float chk = mod(cell.x + cell.y, 2.0);
    return mix(vec3(0.05, 0.0, 0.05), vec3(1.0, 0.0, 0.85), chk);
}

#endif
