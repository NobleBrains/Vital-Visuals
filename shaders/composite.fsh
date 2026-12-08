#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Water screen-space reflections at half resolution (see lib/bedrock/water_composite.glsl)
#define VV_SSR_PASS
#include "/lib/bedrock/water_composite.glsl"
