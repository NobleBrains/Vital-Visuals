#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

uniform sampler2D gtexture;

in vec2 vTexCoord;

void main() {
    if (texture(gtexture, vTexCoord).a < 0.1) {
        discard;
    }
}
