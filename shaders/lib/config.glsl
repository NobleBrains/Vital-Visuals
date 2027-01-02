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
// Strength of the local exposure in % (100 = Bedrock, profile BEDROCK). It lifts dark image regions toward the average
// brightness, which makes Bedrock VV read close to fullbright; the STANDARD profile uses 0 (shaded walls and dark
// blocks stay dark, about the contrast of other Java shader packs).
#define VV_LOCAL_EXPOSURE_STRENGTH 0 // [0 25 50 75 100]
// Performance (Steam Deck / Fast profiles): entities / block entities beyond this many blocks cast no sun shadow
// (128 = all inside the shadow range)
#define VV_SHADOW_ENTITY_DIST 128 // [16 24 32 48 64 128]
#define VV_BLOOM_ENABLED 1 // [0 1]
// Clouds mirrored in water where the screen-space reflection finds nothing (Standard look; off in 1:1 Bedrock)
#define VV_CLOUD_REFLECTIONS 1 // [0 1]
// Volumetric light grid (god rays, fog): 0 = 128 x 72 x 64 froxels (Bedrock), 1 = 256 x 144 x 64 (finer ray edges)
#define VV_VOL_RES 1 // [0 1]

// ---- Look options. Every default is the Bedrock Vibrant Visuals value (bedrock_config / RenderDoc captures). ----
// Light & shadows
// Shadow style (bedrock_config shadows/global.json "shadow_style"): 0 = blocky_shadows (Bedrock default, position
// snapped to the texel grid + 1 depth tap), 1 = soft_shadows (no snapping, bilinear PCF, DirectionalLightingPass
// lines 261-300 with the pcf_width of shadow_configuration.pc.json)
#define VV_SHADOW_STYLE 0 // [0 1]
// Shadow pixels per block for blocky shadows (shadows/global.json "texel_size", Bedrock 16)
#define VV_SHADOW_PIXELS 16 // [16 32 64 128]
// Sky light (indirect sky contribution) and ambient light (lighting/global.json ambient.illuminance), % of Bedrock
#define VV_SKY_LIGHT 100 // [25 50 75 100 125 150 200]
#define VV_AMBIENT_LIGHT 100 // [0 50 100 200 300 500]
// Coloured block light (Bedrock PC presets: "block_lights": "off" -> one warm colour for all lights, default 0):
// hue from the light sources' textures, brightness stays the vanilla light map. Strength in %.
#define VV_COLORED_LIGHT 0 // [0 1]
#define VV_COLORED_LIGHT_STRENGTH 100 // [25 50 75 100]
// Atmosphere: sky blue = Rayleigh strength of atmospherics.json, % of Bedrock
#define VV_SKY_BLUE 100 // [25 50 75 100 125 150]
// Water: ripple strength of the water surface normal (%), caustics tile size in blocks (water.json caustics.scale
// = 1 / size, Bedrock 0.5 -> 2 blocks) and speed (% of frame_length 0.09 s)
#define VV_WATER_RIPPLES 100 // [0 25 50 100 150 200]
#define VV_CAUSTICS_SIZE 2 // [1 2 3 4]
#define VV_CAUSTICS_SPEED 100 // [50 75 100 150 200]
// Colour: tonemapper (color_grading.json tone_mapping.operator; ColorPostProcess cases):
// 5 = generic (Bedrock default), 1 = reinhard, 2 = reinhard_luminance, 3 = hable, 4 = aces
#define VV_TONEMAP 5 // [5 1 2 3 4]
// Contrast / saturation, % of the Bedrock (per-biome) colour grading values
#define VV_CONTRAST 100 // [50 70 80 90 100 110 120 130 150]
#define VV_SATURATION 100 // [0 50 75 90 100 110 125 150]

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
