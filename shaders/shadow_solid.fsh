#version 330 compatibility
#define VV_DIM_OVERWORLD   // root = fallback for modded dimensions; tools/gen/gen_dimension_stubs.py swaps it

// Solid terrain shadow pass: no alpha test, no texture fetch, full hardware Early-Z / depth-only speed
void main() {
}
