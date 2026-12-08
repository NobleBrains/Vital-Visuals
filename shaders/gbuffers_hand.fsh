#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it
#define VV_OPAQUE_FORWARD_SCENE
#include "/lib/iris/gbuffer_opaque.fsh"
