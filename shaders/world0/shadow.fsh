#version 330 compatibility
#define VV_DIM_OVERWORLD

uniform sampler2D gtexture;

in vec2 vTexCoord;

void main() {
    vec4 tex = texture(gtexture, vTexCoord);
    if (tex.a < 0.1) {
        discard;
    }
}
