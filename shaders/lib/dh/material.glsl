// Vital Visuals — Distant Horizons LOD material per DH material class (dhMaterialId, Iris DH_BLOCK_* macros)
//
// DH has no block IDs, only coarse classes. Values are typical block averages of the VV-MERS-labPBR data
// (tools/gen/gen_voxy_materials.py output: most stone/dirt/wood 2..7/15 smoothness, leaves subsurface 2/3,
// metal blocks 2/3 metal, glowing blocks emission ~0.12 albedo-weighted, glowstone 0.12, sea lantern 0.13).

#ifndef VV_DH_MATERIAL_GLSL
#define VV_DH_MATERIAL_GLSL

#ifndef DH_BLOCK_LEAVES
#define DH_BLOCK_UNKNOWN 0
#define DH_BLOCK_LEAVES 1
#define DH_BLOCK_STONE 2
#define DH_BLOCK_WOOD 3
#define DH_BLOCK_METAL 4
#define DH_BLOCK_DIRT 5
#define DH_BLOCK_LAVA 6
#define DH_BLOCK_DEEPSLATE 7
#define DH_BLOCK_SNOW 8
#define DH_BLOCK_SAND 9
#define DH_BLOCK_TERRACOTTA 10
#define DH_BLOCK_NETHER_STONE 11
#define DH_BLOCK_WATER 12
#define DH_BLOCK_GRASS 13
#define DH_BLOCK_AIR 14
#define DH_BLOCK_ILLUMINATED 15
#endif

BedrockMers vvDhMaterial(int id) {
    BedrockMers m;
    m.metalness = 0.0;
    m.emissive = 0.0;
    m.roughness = 1.0 - 4.0 / 15.0;
    m.subsurface = 0.0;
    if (id == DH_BLOCK_LEAVES) {
        m.roughness = 1.0 - 5.0 / 15.0;
        m.subsurface = 2.0 / 3.0;
    } else if (id == DH_BLOCK_GRASS) {
        m.subsurface = 1.0 / 3.0;
    } else if (id == DH_BLOCK_METAL) {
        m.roughness = 1.0 - 8.0 / 15.0;
        m.metalness = 2.0 / 3.0;
    } else if (id == DH_BLOCK_WOOD) {
        m.roughness = 1.0 - 3.0 / 15.0;
    } else if (id == DH_BLOCK_SNOW) {
        m.roughness = 1.0 - 6.0 / 15.0;
    } else if (id == DH_BLOCK_ILLUMINATED) {
        m.roughness = 1.0 - 6.0 / 15.0;
        m.emissive = 0.12;
    } else if (id == DH_BLOCK_LAVA) {
        m.roughness = 1.0 - 4.0 / 15.0;
        m.emissive = 0.14;
    }
    return m;
}

#endif
