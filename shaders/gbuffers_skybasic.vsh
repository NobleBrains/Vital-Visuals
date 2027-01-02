#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it
#include "/lib/iris/taa_jitter.glsl"

uniform int renderStage;
uniform float rainStrength;

out vec4 vColor;

void main() {
    // colortex0 is already cleared to (0,0,0,1): skip rasterizing the fullscreen sky/sunset dome
    if (renderStage != MC_RENDER_STAGE_STARS && renderStage != MC_RENDER_STAGE_VOID) {
        gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
        vColor = vec4(0.0);
        return;
    }
    gl_Position = ftransform();
    vvTaaJitter(gl_Position);
    if (renderStage == MC_RENDER_STAGE_STARS) {
        vColor = vec4(pow(max(gl_Color.rgb, vec3(0.0)), vec3(2.2)) * (1.0 - rainStrength) * 0.35, gl_Color.a);
    } else {
        vColor = vec4(0.0, 0.0, 0.0, 1.0);
    }
}
