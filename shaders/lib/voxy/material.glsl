// Vital Visuals — per-block LOD material from the Iris block ID (tools/gen/gen_voxy_materials.py)
//
// id = 20000 + ((emissive * 16 + smoothness) * 4 + metalness) * 4 + subsurface: block averages of the
// VV-MERS-labPBR specular data (Voxy cannot sample the specular atlas). Emission is albedo-weighted, so
// albedo * emissive gives the same mean radiance as vanilla's per-texel emission. Other IDs: labPBR defaults.

#ifndef VV_VOXY_MATERIAL_GLSL
#define VV_VOXY_MATERIAL_GLSL

BedrockMers vvVoxyMaterial(uint customId) {
    BedrockMers m;
    m.metalness = 0.0;
    m.emissive = 0.0;
    m.roughness = 1.0;
    m.subsurface = 0.0;
    if (customId >= 20000u && customId < 36384u) {
        uint i = customId - 20000u;
        m.subsurface = float(i & 3u) / 3.0;
        m.metalness  = float((i >> 2u) & 3u) / 3.0;
        m.roughness  = clamp(1.0 - float((i >> 4u) & 15u) / 15.0, 0.05, 1.0);
        float e = float(i >> 8u) / 63.0;
        m.emissive   = e * e;
    }
    return m;
}

#endif
