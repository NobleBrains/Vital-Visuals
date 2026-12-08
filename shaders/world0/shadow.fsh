#version 330 compatibility
#define VV_DIM_OVERWORLD

uniform sampler2D gtexture;

in vec2 vTexCoord;

void main() {
    if (texture(gtexture, vTexCoord).a < 0.1) {
        discard;
    }
}
