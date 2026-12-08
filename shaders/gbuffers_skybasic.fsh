#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Vital Visuals — Sky Basic Pass
// Discards the vanilla sky dome (replaced by exact Bedrock Rayleigh+Mie in deferred.fsh)
// while keeping night stars intact in colortex0 so deferred.fsh composites them onto the sky.

uniform int renderStage;
uniform float rainStrength;

in vec4 vColor;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 outScene;

void main() {
    if (renderStage == MC_RENDER_STAGE_STARS) {
        vec3 starLin = pow(max(vColor.rgb, vec3(0.0)), vec3(2.2)) * (1.0 - rainStrength) * 0.35;
        outScene = vec4(starLin, vColor.a);
        return;
    }
    // Overwrite vanilla sky dome with black so deferred.fsh can cleanly add Sun/Moon/Stars onto Bedrock sky
    outScene = vec4(0.0, 0.0, 0.0, 1.0);
}
