#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it
#include "/lib/iris/taa_jitter.glsl"

out vec2 vTexCoord;
out vec4 vColor;
out vec3 vViewPos;

uniform int renderStage;

void main() {
    vec4 vertex = gl_Vertex;
    // Java 26.3 builds the sun as a quad at (+-1, 0, +-1) (SkyRenderer.buildCelestialQuad; translate/scale come from
    // the model-view matrix) with UVs from the celestial texture atlas. Shrink Java's slightly oversized sun
    // (~15 %) to Bedrock's angular size on the geometry: scaling the UVs around 0.5 assumed a 0..1 texture and
    // shifted / cropped the sun once the UVs became atlas coordinates.
    if (renderStage == MC_RENDER_STAGE_SUN) {
        vertex.xz /= 1.18;
    }
    vec4 viewPos = gl_ModelViewMatrix * vertex;
    gl_Position = gl_ProjectionMatrix * viewPos;
    vvTaaJitter(gl_Position);
    vTexCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vColor = gl_Color;
    vViewPos = viewPos.xyz;
}
