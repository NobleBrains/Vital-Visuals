#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

uniform sampler2D gtexture;

in vec2 vTexCoord;

void main() {
    vec4 tex = texture(gtexture, vTexCoord);
    if (tex.a < 0.1) {
        discard;
    }
}
