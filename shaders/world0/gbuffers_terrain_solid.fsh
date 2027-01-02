#version 330 compatibility
#define VV_DIM_OVERWORLD
// Solid terrain has no alpha test: omitting discard enables GPU Early-Z rejection
#define VV_NO_ALPHA_TEST
// Standalone emission for blocks without labPBR data (lib/iris/emissive_fallback.glsl)
#define VV_EMISSIVE_FALLBACK
#include "/lib/iris/gbuffer_opaque.fsh"
