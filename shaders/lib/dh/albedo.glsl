// Vital Visuals — Distant Horizons LOD albedo (sRGB)
//
// DH's vertex colour is the block's average colour incl. biome tint; it matches the vanilla chunks at the
// render-distance border (checked side by side). The untinted DH 3 block texture (Iris dh_sampleTexture) is not
// used: texture x vertex colour applies the texture colour twice (far too dark), the texture alone lacks the biome
// tint (grey grass / leaves), and the tile average needed for a brightness-only detail term is not reachable
// (Iris refuses iris_TexId in pack code). Texture detail is sub-pixel at DH distances (> 256 blocks) anyway.

#ifndef VV_DH_ALBEDO_GLSL
#define VV_DH_ALBEDO_GLSL

vec3 vvDhAlbedo(vec4 vertexColor) {
    return vertexColor.rgb;
}

#endif
