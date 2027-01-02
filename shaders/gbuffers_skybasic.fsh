#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — Sky Basic Pass
// Culls the vanilla sky dome in .vsh (colortex0 already cleared to black) while keeping night stars.

in vec4 vColor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outScene;

void main() {
    outScene = vColor;
}
