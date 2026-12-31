#version 330 compatibility
#define VV_DIM_OVERWORLD
// Standalone emission for blocks without labPBR data (lib/iris/emissive_fallback.glsl)
#define VV_EMISSIVE_FALLBACK
#include "/lib/iris/gbuffer_opaque.fsh"
