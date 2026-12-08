#version 330 compatibility
#define VV_DIM_OVERWORLD
#include "/lib/iris/taa_jitter.glsl"

out vec4 vColor;

void main() {
    gl_Position = ftransform();
    vvTaaJitter(gl_Position);
    vColor = gl_Color;
}
