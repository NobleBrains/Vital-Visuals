#version 430 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — Lightning bolt fragment shader
//   Iris draws the bolt after deferred (translucent phase), so it writes its radiance straight into colortex0
//   blended additively like vanilla; bloom adds the glow. Leaves colortex4 untouched so water behind bolts keeps shading.

#include "/lib/iris/settings.glsl"

in vec4 vColor;
flat in float vBoltRad;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outScene;

void main() {
#if VV_DEBUG_VIEW == 5
    discard;
#endif
    if (vColor.a < 1.0 / 255.0) discard;
    // Additive like vanilla (src alpha, one): each layer adds vertex colour x alpha; where the nested layers overlap
    // the bolt gets brighter -> bright core, soft translucent edges
    outScene = vec4(vColor.rgb * (vBoltRad * 0.8), vColor.a);
}
