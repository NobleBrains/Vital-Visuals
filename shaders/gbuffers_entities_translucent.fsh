#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Name tags and translucent entity texels -> colortex0 + front layer colortex5/6 (see lib/iris/gbuffer_entity.fsh)
#define VV_ENTITY_TRANSLUCENT
#include "/lib/iris/gbuffer_entity.fsh"
