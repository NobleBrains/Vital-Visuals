#version 430 compatibility
#define VV_DIM_OVERWORLD

// Water screen-space reflections at half resolution (see lib/bedrock/water_composite.glsl)
#define VV_SSR_PASS
#include "/lib/bedrock/water_composite.glsl"
